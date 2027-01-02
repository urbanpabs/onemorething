#!/usr/bin/env python3
"""Draw the card from the harness's dumps (issue #42, slice 2), and compose posting images.

The harness writes what each card state draws (tests/render.lua: every region's rectangle from
the same anchor layout and font widths the tests check, its text, font, color and texture) when
OMT_RENDER names a folder. This draws those dumps as PNGs at 2x with the game's fonts, and
composes 1200x675 posting images (Reddit, the CurseForge gallery) from the posting states.
tools/posting_images.sh runs both steps; see AGENTS.md.

Usage:
  python3 tools/render_card.py render DUMPS OUT          # every dump -> OUT/sweep, OUT/states
  python3 tools/render_card.py post DUMPS OUT [--changelog CHANGELOG.md]
  python3 tools/render_card.py all DUMPS OUT [--changelog CHANGELOG.md]

Fonts, the game's interface art and the file-id list are downloaded into a cache outside the
repo (OMT_RENDER_CACHE, default ~/.cache/onemorething-render), never into the repo or the addon:
  - fonts: the exact files tests/fontwidths.lua was measured from (its header names each source
    and sha256; a file that doesn't match is refused)
  - art: github.com/Gethe/wow-ui-textures, branch "forever" (PNG exports of the client's art),
    pinned below; icon file ids map to names through github.com/wowdev/wow-listfile
  - art that can't be found draws as a neutral rounded square with the profession's initial
Needs Pillow and fontTools (pip install pillow fonttools).
"""
import hashlib
import json
import os
import re
import subprocess
import sys
import urllib.request
from concurrent.futures import ProcessPoolExecutor

from fontTools.ttLib import TTFont
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont, ImageOps

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.environ.get("OMT_RENDER_CACHE") or os.path.join(os.path.expanduser("~"), ".cache", "onemorething-render")
SCALE = 2
TEXTURES_REPO = "Gethe/wow-ui-textures"
TEXTURES_SHA = "04522546e468ac33a7685d5ee5a5f47a9404da76"   # branch "forever"
LISTFILE_URL = ("https://raw.githubusercontent.com/wowdev/wow-listfile/"
                "a5e057e9e056c0d9dc55b8ac2f29953f8f30b4f4/parts/interface.csv")

# The game's font objects: default color and shadow (FontStyles; tests/fontmeasure.lua has sizes)
GOLD, WHITE, GRAY = (1.0, 0.82, 0.0), (1.0, 1.0, 1.0), (0.5, 0.5, 0.5)
TEMPLATE_COLOR = {
    "GameFontNormal": GOLD, "GameFontNormalSmall": GOLD, "GameFontNormalLarge": GOLD, "GameFontNormalHuge": GOLD,
    "GameFontHighlight": WHITE, "GameFontHighlightSmall": WHITE, "GameFontHighlightLarge": WHITE,
    "GameFontDisable": GRAY, "GameFontDisableSmall": GRAY, "GameFontGreen": (0.1, 1.0, 0.1), "GameFontRed": (1.0, 0.1, 0.1),
    "GameTooltipText": WHITE, "NumberFontNormal": WHITE, "NumberFontNormalSmall": WHITE, "ChatFontNormal": WHITE,
}
OUTLINED = {"NumberFontNormal", "NumberFontNormalSmall"}

PROF_ICONS = {"trade_alchemy": "Alchemy", "trade_blacksmithing": "Blacksmithing", "trade_engraving": "Enchanting",
              "trade_engineering": "Engineering", "inv_misc_armorkit_17": "Leatherworking", "trade_tailoring": "Tailoring",
              "inv_misc_food_15": "Cooking", "spell_holy_sealofsacrifice": "First Aid"}


def fetch(url, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".part"
    with urllib.request.urlopen(url, timeout=60) as r:
        data = r.read()
    # a file kept in Git LFS: raw.githubusercontent.com serves its pointer, the media host the file
    if data.startswith(b"version https://git-lfs") and url.startswith("https://raw.githubusercontent.com/"):
        with urllib.request.urlopen(url.replace("https://raw.githubusercontent.com/", "https://media.githubusercontent.com/media/", 1), timeout=60) as r:
            data = r.read()
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, path)


# ---------------------------------------------------------------------------
# Fonts: the files tests/fontwidths.lua was measured from
# ---------------------------------------------------------------------------
class Font:
    def __init__(self, path):
        tt = TTFont(path)
        self.path = path
        self.upem = tt["head"].unitsPerEm
        cmap = tt.getBestCmap()
        hmtx = tt["hmtx"]
        self.adv = {cp: hmtx[g][0] for cp, g in cmap.items()}
        self.notdef = hmtx[".notdef"][0]
        hhea = tt["hhea"]
        self.ascent = hhea.ascent / (hhea.ascent - hhea.descent)
        self.pil = {}

    def width(self, text, size):
        return sum(self.adv.get(ord(ch), self.notdef) for ch in text) * size / self.upem

    def at(self, px):
        px = max(1, int(round(px)))
        if px not in self.pil:
            self.pil[px] = ImageFont.truetype(self.path, px)
        return self.pil[px]


def font_sources():
    """{game file name: (url, sha256)} from tests/fontwidths.lua's header"""
    text = open(os.path.join(REPO, "tests", "fontwidths.lua"), encoding="utf-8").read()
    out = {}
    for m in re.finditer(r'\["([^"]+)"\] = \{\s*--[^\n]*\n\s*-- source: (\S+)( \(Git LFS\))?\s*\n\s*-- sha256: ([0-9a-f]{64})', text):
        name, url, sha = m.group(1), m.group(2), m.group(4)
        g = re.match(r"https://github\.com/([^/]+/[^/]+)/blob/([0-9a-f]+)/(.+)$", url)
        if g:
            url = "https://raw.githubusercontent.com/%s/%s/%s" % (g.group(1), g.group(2), g.group(3))
        out[name] = (url, sha)
    if not out:
        sys.exit("render_card: no font sources in tests/fontwidths.lua")
    return out


_fonts = {}


def font(name):
    if name not in _fonts:
        url, sha = font_sources()[name]
        path = os.path.join(CACHE, "fonts", sha[:16] + "-" + name)
        if not os.path.exists(path):
            fetch(url, path)
        got = hashlib.sha256(open(path, "rb").read()).hexdigest()
        if got != sha:
            os.remove(path)
            sys.exit("render_card: %s from %s isn't the font the tests measure (sha256 %s)" % (name, url, got))
        _fonts[name] = Font(path)
    return _fonts[name]


# ---------------------------------------------------------------------------
# Art: the game's textures by path or file id, from the cache
# ---------------------------------------------------------------------------
_index = None
_listfile = None
_images = {}
_warned = set()


def texture_index():
    """{lowercase path without extension: path in the textures repo}"""
    global _index
    if _index is None:
        idx = os.path.join(CACHE, "textures-%s.txt" % TEXTURES_SHA[:12])
        if not os.path.exists(idx):
            clone = os.path.join(CACHE, "wow-ui-textures")
            try:
                if not os.path.exists(clone):
                    subprocess.run(["git", "clone", "-q", "--filter=blob:none", "--no-checkout", "-b", "forever",
                                    "https://github.com/%s.git" % TEXTURES_REPO, clone], check=True)
                names = subprocess.run(["git", "-C", clone, "ls-tree", "-r", "--name-only", TEXTURES_SHA],
                                       check=True, capture_output=True, text=True).stdout
                os.makedirs(CACHE, exist_ok=True)
                with open(idx, "w") as f:
                    f.write(names)
            except (subprocess.CalledProcessError, OSError) as err:
                warn("no texture list (%s): art draws as placeholders" % err)
                _index = {}
                return _index
        _index = {}
        for line in open(idx):
            p = line.strip()
            if p.lower().endswith(".png"):
                _index[p[:-4].lower()] = p
    return _index


def listfile():
    """{file id: interface path} for icons given as numbers"""
    global _listfile
    if _listfile is None:
        path = os.path.join(CACHE, "listfile-interface.csv")
        _listfile = {}
        try:
            if not os.path.exists(path):
                fetch(LISTFILE_URL, path)
            for line in open(path, encoding="utf-8", errors="replace"):
                fid, _, name = line.strip().partition(";")
                if name.lower().endswith(".blp") and fid.isdigit():
                    _listfile[int(fid)] = name[:-4]
        except OSError as err:
            warn("no file id list (%s)" % err)
    return _listfile


def warn(msg):
    if msg not in _warned:
        _warned.add(msg)
        print("render_card: " + msg, file=sys.stderr)


def placeholder(label):
    """A neutral rounded square with an initial (art we couldn't find)"""
    key = "placeholder:" + label
    if key not in _images:
        n = 64
        im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        d.rounded_rectangle((1, 1, n - 2, n - 2), radius=10, fill=(58, 62, 72, 255), outline=(120, 126, 140, 255), width=3)
        initial = (label.strip() or "?")[0].upper()
        f = font("FRIZQT__.TTF").at(34)
        d.text((n / 2, n / 2 + 2), initial, font=f, fill=(225, 228, 235, 255), anchor="mm")
        _images[key] = im
    return _images[key]


def load_texture(tex):
    """The image for a texture path or file id, or None"""
    if tex is None:
        return None
    key = str(tex)
    if key in _images:
        return _images[key]
    im = None
    if isinstance(tex, (int, float)) or key.isdigit():
        name = listfile().get(int(tex))
        if name:
            im = load_texture(name)
        else:
            warn("unknown icon file id %s: placeholder" % key)
            im = placeholder("?")
    elif key.startswith("placeholder:"):
        im = placeholder(key.split(":", 1)[1])
    else:
        path = key.replace("\\", "/")
        if path.lower().startswith("interface/addons/onemorething/"):
            local = os.path.join(REPO, path[len("interface/addons/onemorething/"):])
            for ext in ("", ".tga", ".png", ".blp"):
                if os.path.exists(local + ext):
                    try:
                        im = Image.open(local + ext).convert("RGBA")
                    except OSError:
                        im = None
                    break
        else:
            rel = re.sub(r"^interface/", "", path, flags=re.I).lower()
            found = texture_index().get(rel)
            if found:
                cached = os.path.join(CACHE, "art", TEXTURES_SHA[:12], found)
                if not os.path.exists(cached):
                    try:
                        fetch("https://raw.githubusercontent.com/%s/%s/%s" % (TEXTURES_REPO, TEXTURES_SHA, found), cached)
                    except OSError as err:
                        warn("couldn't fetch %s (%s)" % (found, err))
                if os.path.exists(cached):
                    im = Image.open(cached).convert("RGBA")
        if im is None:
            base = os.path.basename(path).lower()
            prof = PROF_ICONS.get(base)
            warn("no art for %s: placeholder" % key)
            im = placeholder(prof or os.path.basename(path).split("_")[-1] or "?")
    _images[key] = im
    return im


def art(r):
    """A texture's art. One the test world made up (a number or name that isn't the game's) but
    labeled with a profession draws that profession's icon; else a placeholder with its initial."""
    tex = r.get("tex")
    label = r.get("label")
    if label and not str(tex).lower().startswith("interface"):
        if isinstance(tex, (int, float)) and int(tex) in listfile():
            return tex
        for path, prof in PROF_ICONS.items():
            if prof == label:
                return "Interface\\Icons\\" + path
        return "placeholder:" + label
    return tex


def crop(im, coord):
    """Texture coordinates: (left, right, top, bottom) or 8 corner values"""
    if not coord:
        return im
    w, h = im.size
    if len(coord) == 4:
        l, r, t, b = coord
    else:
        xs, ys = coord[0::2], coord[1::2]
        l, r, t, b = min(xs), max(xs), min(ys), max(ys)
    return im.crop((int(round(l * w)), int(round(t * h)), max(int(round(r * w)), int(round(l * w)) + 1),
                    max(int(round(b * h)), int(round(t * h)) + 1)))


def fade(im, alpha):
    if alpha >= 0.999:
        return im
    r, g, b, a = im.split()
    return Image.merge("RGBA", (r, g, b, a.point(lambda v: int(v * alpha))))


def tint(im, color):
    r, g, b = [int(255 * c) for c in color[:3]]
    if (r, g, b) == (255, 255, 255):
        return im
    solid = Image.new("RGBA", im.size, (r, g, b, 255))
    out = ImageChops.multiply(im, solid)
    out.putalpha(im.getchannel("A"))
    return out


# ---------------------------------------------------------------------------
# Text: the game's markup (|cAARRGGBB ... |r, |T...|t, ||, |n), measured like tests/fontmeasure.lua
# ---------------------------------------------------------------------------
def parse(text, size, base):
    """Items: ('ch', char, color) / ('icon', spec, color, width) / ('nl',)"""
    items, color, i, s = [], base, 0, text or ""
    while i < len(s):
        ch = s[i]
        if ch == "|" and i + 1 < len(s):
            nxt = s[i + 1]
            if nxt == "c" and re.match(r"[0-9a-fA-F]{8}", s[i + 2:i + 10]):
                hx = s[i + 4:i + 10]
                color = (int(hx[0:2], 16) / 255, int(hx[2:4], 16) / 255, int(hx[4:6], 16) / 255)
                i += 10
                continue
            if nxt == "r":
                color, i = base, i + 2
                continue
            if nxt == "|":
                items.append(("ch", "|", color))
                i += 2
                continue
            if nxt == "n":
                items.append(("nl",))
                i += 2
                continue
            if nxt in "TA":
                close = s.find("|" + ("t" if nxt == "T" else "a"), i + 2)
                close = len(s) if close < 0 else close
                spec = s[i + 2:close]
                parts = spec.split(":")
                h = float(parts[1]) if len(parts) > 1 and parts[1] else 0
                w = float(parts[2]) if len(parts) > 2 and parts[2] else 0
                if h == 0:
                    h = size
                if w == 0:
                    w = h
                items.append(("icon", spec, color, w, h))
                i = close + 2
                continue
            if nxt == "H":
                close = s.find("|h", i + 2)
                i = len(s) if close < 0 else close + 2
                continue
            if nxt == "h":
                i += 2
                continue
        if ch == "\n":
            items.append(("nl",))
        else:
            items.append(("ch", ch, color))
        i += 1
    return items


def item_width(it, fnt, size):
    if it[0] == "ch":
        return fnt.width(it[1], size)
    if it[0] == "icon":
        return it[3]
    return 0


def wrap(items, fnt, size, width):
    """Lines (lists of items), breaking at spaces like tests/fontmeasure.lua (a long word stays whole)"""
    paragraphs, cur = [], []
    for it in items:
        if it[0] == "nl":
            paragraphs.append(cur)
            cur = []
        else:
            cur.append(it)
    paragraphs.append(cur)
    lines = []
    for para in paragraphs:
        if not width:
            lines.append(para)
            continue
        # words: runs of non-spaces, each with the spaces after it
        words, w, gap = [], [], []
        for it in para:
            if it[0] == "ch" and it[1] == " ":
                gap.append(it)
            else:
                if gap:
                    words.append((w, gap))
                    w, gap = [], []
                w.append(it)
        if w or not words:
            words.append((w, gap))
        line, used, prev_gap = [], 0, []
        for word, sp in words:
            ww = sum(item_width(x, fnt, size) for x in word)
            gw = sum(item_width(x, fnt, size) for x in prev_gap)
            if used > 0 and used + gw + ww > width + 0.01:
                lines.append(line)
                line, used = list(word), ww
            else:
                if used > 0:
                    line.extend(prev_gap)
                    used += gw
                line.extend(word)
                used += ww
            prev_gap = sp
        lines.append(line)
    return lines


def line_width(line, fnt, size):
    return sum(item_width(x, fnt, size) for x in line)


def draw_line(canvas, line, x, top, fnt, size, alpha=1.0, shadow=True, outline=False):
    """One line of items at (x, top) in canvas pixels' 1x units"""
    px = size * SCALE
    pil = fnt.at(px)
    base_y = (top + size * fnt.ascent) * SCALE
    d = ImageDraw.Draw(canvas)
    run, run_color, run_x = "", None, x

    def flush():
        nonlocal run, run_x
        if run:
            fill = tuple(int(255 * c) for c in run_color) + (int(255 * alpha),)
            if outline:
                for ox, oy in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)):
                    d.text((run_x * SCALE + ox * SCALE * 0.6, base_y + oy * SCALE * 0.6), run, font=pil,
                           fill=(0, 0, 0, int(230 * alpha)), anchor="ls")
            elif shadow:
                d.text((run_x * SCALE + SCALE, base_y + SCALE), run, font=pil, fill=(0, 0, 0, int(200 * alpha)), anchor="ls")
            d.text((run_x * SCALE, base_y), run, font=pil, fill=fill, anchor="ls")
        run = ""

    cx = x
    for it in line:
        if it[0] == "ch":
            if run and it[2] != run_color:
                flush()
            if not run:
                run_color, run_x = it[2], cx
            run += it[1]
            cx += fnt.width(it[1], size)
        elif it[0] == "icon":
            flush()
            spec = it[1].split(":")
            im = load_texture(spec[0])
            if im is not None:
                if len(spec) >= 11:
                    try:
                        tw, th = float(spec[5]), float(spec[6])
                        l, r, t, b = float(spec[7]) / tw, float(spec[8]) / tw, float(spec[9]) / th, float(spec[10]) / th
                        im = crop(im, (l, r, t, b))
                    except (ValueError, ZeroDivisionError):
                        pass
                w, h = it[3], it[4]
                ty = top + (size - h) / 2
                paste(canvas, fade(im, alpha), cx, ty, w, h)
            cx += it[3]
    flush()


def paste(canvas, im, x, y, w, h):
    W, H = int(round(w * SCALE)), int(round(h * SCALE))
    if W <= 0 or H <= 0:
        return
    im = im.resize((W, H), Image.LANCZOS)
    canvas.alpha_composite(im, (int(round(x * SCALE)), int(round(y * SCALE))))


def skin_tint(im, r, rc):
    """The skin's textures (issue #223): a flat tint (SetVertexColor) or a vertical gradient
    (SetGradient: min at the bottom, max at the top), color and alpha both multiplied"""
    flat, grad = r.get("vertex"), r.get("gradient")
    if not flat and not grad:
        return im
    W, H = max(1, int(round(rc["w"] * SCALE))), max(1, int(round(rc["h"] * SCALE)))
    im = im.resize((W, H), Image.LANCZOS)
    if flat:
        top = bottom = flat
    else:
        top, bottom = grad["max"], grad["min"]
    layer = Image.new("RGBA", (W, H))
    px = layer.load()
    for yy in range(H):
        f = yy / max(1, H - 1)
        c = [top[i] + (bottom[i] - top[i]) * f for i in range(4)]
        col = tuple(int(255 * max(0, min(1, v))) for v in c)
        for xx in range(W):
            px[xx, yy] = col
    return ImageChops.multiply(im, layer)


def add_paste(canvas, im, x, y, w, h):
    """ADD blend: the texture's color, weighted by its alpha, added to what's under it"""
    W, H = int(round(w * SCALE)), int(round(h * SCALE))
    if W <= 0 or H <= 0:
        return
    im = im.resize((W, H), Image.LANCZOS)
    X, Y = int(round(x * SCALE)), int(round(y * SCALE))
    box = (X, Y, X + W, Y + H)
    under = canvas.crop(box)
    a = im.getchannel("A")
    rgb = ImageChops.multiply(im.convert("RGB"), Image.merge("RGB", (a, a, a)))
    lit = ImageChops.add(under.convert("RGB"), rgb)
    out = Image.merge("RGBA", lit.split() + (ImageChops.lighter(under.getchannel("A"), a),))
    canvas.paste(out, box)


def fill(canvas, x, y, w, h, color, alpha=1.0):
    r, g, b = [int(255 * c) for c in color[:3]]
    a = (color[3] if len(color) > 3 else 1) * alpha
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(layer).rectangle((round(x * SCALE), round(y * SCALE), round((x + w) * SCALE) - 1,
                                     round((y + h) * SCALE) - 1), fill=(r, g, b, int(255 * a)))
    canvas.alpha_composite(layer)


# ---------------------------------------------------------------------------
# Frames: backdrops, buttons, tooltips
# ---------------------------------------------------------------------------
def tiled(im, w, h):
    out = Image.new("RGBA", (w, h))
    for yy in range(0, h, im.size[1]):
        for xx in range(0, w, im.size[0]):
            out.paste(im, (xx, yy))
    return out


def edge_backdrop(canvas, x, y, w, h, bg_file, edge_file, edge, inset, tile, bg_color, border_color):
    """A legacy backdrop: a tiled background inside the insets, and the 8-cell edge file around it"""
    S = SCALE
    bg = load_texture(bg_file)
    if bg is not None:
        iw, ih = int(round((w - 2 * inset) * S)), int(round((h - 2 * inset) * S))
        if bg_file.lower().endswith("white8x8") or bg.size[0] <= 8:
            fill(canvas, x + inset, y + inset, w - 2 * inset, h - 2 * inset, bg_color or (0, 0, 0, 1))
        else:
            t = bg.resize((int(tile * S), int(tile * S)), Image.LANCZOS)
            t = tint(t, bg_color or (1, 1, 1))
            area = tiled(t, iw, ih)
            if bg_color and len(bg_color) > 3:
                area = fade(area, bg_color[3])
            canvas.alpha_composite(area, (int(round((x + inset) * S)), int(round((y + inset) * S))))
    ed = load_texture(edge_file)
    if ed is None:
        return
    cw = ed.size[0] // 8
    cells = [ed.crop((i * cw, 0, (i + 1) * cw, ed.size[1])) for i in range(8)]
    if border_color:
        cells = [tint(c, border_color) for c in cells]
    E = int(round(edge * S))
    cells = [c.resize((E, E), Image.LANCZOS) for c in cells]
    left, right, top, bottom, tl, tr, bl, br = cells
    top = top.transpose(Image.ROTATE_270)
    bottom = bottom.transpose(Image.ROTATE_270)
    X, Y, Wp, Hp = int(round(x * S)), int(round(y * S)), int(round(w * S)), int(round(h * S))
    if Hp - 2 * E > 0:
        canvas.alpha_composite(tiled(left, E, Hp - 2 * E), (X, Y + E))
        canvas.alpha_composite(tiled(right, E, Hp - 2 * E), (X + Wp - E, Y + E))
    if Wp - 2 * E > 0:
        canvas.alpha_composite(tiled(top, Wp - 2 * E, E), (X + E, Y))
        canvas.alpha_composite(tiled(bottom, Wp - 2 * E, E), (X + E, Y + Hp - E))
    canvas.alpha_composite(tl, (X, Y))
    canvas.alpha_composite(tr, (X + Wp - E, Y))
    canvas.alpha_composite(bl, (X, Y + Hp - E))
    canvas.alpha_composite(br, (X + Wp - E, Y + Hp - E))


def card_backdrop(canvas, d, ox, oy):
    bd = d["backdrop"]
    if (bd.get("edgeFile") or "").lower().endswith("white8x8"):
        # the slim modern panel: a solid color, and a line of edgeSize around it
        e, w, h = bd.get("edgeSize") or 1, d["w"], d["h"]
        fill(canvas, ox, oy, w, h, bd.get("color") or (0, 0, 0, 0.9))
        border = bd.get("border") or (0.4, 0.4, 0.4, 1)
        for x, y, ww, hh in ((0, 0, w, e), (0, h - e, w, e), (0, e, e, h - 2 * e), (w - e, e, e, h - 2 * e)):
            fill(canvas, ox + x, oy + y, ww, hh, border)
        return
    inset = (bd.get("insets") or {}).get("left", 4)
    edge_backdrop(canvas, ox, oy, d["w"], d["h"], bd["bgFile"], bd["edgeFile"], bd.get("edgeSize") or 16, inset,
                  bd.get("tileSize") or 32, bd.get("color"), bd.get("border"))


def panel_button(canvas, r, ox, oy, text, alpha):
    """UIPanelButtonTemplate: the red button in three slices, and its gold label"""
    im = load_texture("Interface\\Buttons\\UI-Panel-Button-Up")
    x, y, w, h = ox + r["x"], oy + r["y"], r["w"], r["h"]
    if im is not None:
        im = crop(im, (0, 0.625, 0, 0.6875))
        iw, ih = im.size
        cap = int(iw * 0.15)
        lw = min(12, w / 2)
        paste(canvas, fade(im.crop((0, 0, cap, ih)), alpha), x, y, lw, h)
        paste(canvas, fade(im.crop((cap, 0, iw - cap, ih)), alpha), x + lw, y, w - 2 * lw, h)
        paste(canvas, fade(im.crop((iw - cap, 0, iw, ih)), alpha), x + w - lw, y, lw, h)
    if text:
        fnt = font("FRIZQT__.TTF")
        items = parse(text, 12, GOLD)
        lw_ = line_width(items, fnt, 12)
        draw_line(canvas, items, x + (w - lw_) / 2, y + (h - 12) / 2, fnt, 12, alpha)


def draw_text(canvas, r, ox, oy, problems):
    fnt = font(r["font"])
    size = r["size"]
    base = tuple(r["color"][:3]) if r.get("color") else TEMPLATE_COLOR.get(r.get("template"), GOLD)
    items = parse(r["text"], size, base)
    lines = wrap(items, fnt, size, r.get("wrapWidth"))
    if r.get("maxLines"):
        lines = lines[:r["maxLines"]]
    # the renderer must agree with the harness's measure (tests/fontmeasure.lua)
    widest = max([line_width(l, fnt, size) for l in lines] + [0])
    if len(lines) != r["lines"]:
        problems.append("%r: %d lines here, %d in the harness" % (r["text"], len(lines), r["lines"]))
    if not r.get("wrapWidth") and abs(widest - r["width"]) > 0.5:
        problems.append("%r: %.1f wide here, %.1f in the harness" % (r["text"], widest, r["width"]))
    rc = r["rect"]
    height = len(lines) * size
    top = rc["y"] + (rc["h"] - height) / 2 if rc["h"] > height else rc["y"]
    for k, line in enumerate(lines):
        lw = line_width(line, fnt, size)
        x = rc["x"]
        if r.get("boundW"):
            if r["justify"] == "RIGHT":
                x = rc["x"] + rc["w"] - lw
            elif r["justify"] == "CENTER":
                x = rc["x"] + (rc["w"] - lw) / 2
        draw_line(canvas, line, ox + x, oy + top + k * size, fnt, size, r.get("alpha", 1),
                  outline=r.get("template") in OUTLINED)


TIP_PAD, TIP_GAP, TIP_WRAP = 10, 2, 262


def tooltip_layout(tip):
    """Lines placed like the game's tooltip: the first line in GameTooltipHeaderText (14), the rest
    in GameTooltipText (12), 2 apart; wrapped lines wrap at the tooltip's width (at least 262)"""
    fnt = font("FRIZQT__.TTF")
    lines = []
    for i, l in enumerate(tip["lines"]):
        size = 14 if i == 0 else 12
        color = tuple(l["color"]) if l.get("color") else WHITE
        # the game's own lines (no color of ours) wrap like its item text does
        lines.append((parse(l["text"], size, color), size, l.get("wrap") or (i > 0 and not l.get("color"))))
    fixed = [line_width(it, fnt, size) for it, size, wr in lines if not wr]
    width = max(fixed + [0])
    wrap_at = max(width, TIP_WRAP)
    laid = []
    for it, size, wr in lines:
        for part in (wrap(it, fnt, size, wrap_at) if wr else [it]):
            laid.append((part, size))
    width = max([line_width(p, fnt, s) for p, s in laid] + [width])
    height = sum(s for _, s in laid) + TIP_GAP * (len(laid) - 1)
    pad = tip.get("pad") or TIP_PAD   # (the row menu says where its words start, issue #205)
    return laid, width + 2 * pad, height + 2 * TIP_PAD, pad


def tooltip_rects(d):
    """Where each tooltip goes in the card's space: ANCHOR_RIGHT puts its bottom left at the row's
    top right; the "what it makes" tooltip sits beside the first, tops aligned, 2 apart"""
    out, prev = [], None
    hover = d.get("hover") or {"x": d["w"], "y": 0, "w": 0, "h": 0}
    for tip in d.get("tooltips") or []:
        laid, w, h, pad = tooltip_layout(tip)
        if tip.get("anchor") == "BESIDE" and prev:
            x, y = prev[0] + prev[2] + 2, prev[1]
        else:
            x, y = hover["x"] + hover["w"], hover["y"] - h
        prev = (x, y, w, h)
        out.append((tip, laid, x, y, w, h, pad))
    return out


def draw_tooltip(canvas, laid, x, y, w, h, pad=TIP_PAD):
    edge_backdrop(canvas, x, y, w, h, "Interface\\Tooltips\\UI-Tooltip-Background", "Interface\\Tooltips\\UI-Tooltip-Border",
                  16, 4, 16, (0.09, 0.09, 0.19, 0.92), (1, 1, 1, 1))
    fnt = font("FRIZQT__.TTF")
    ty = y + TIP_PAD
    for part, size in laid:
        draw_line(canvas, part, x + pad, ty, fnt, size)
        ty += size + TIP_GAP


def render(d):
    """One dump to an image (RGBA, transparent around the card); returns (image, problems)"""
    problems = []
    tips = tooltip_rects(d)
    margin = 8
    minx, miny = min([0] + [t[2] for t in tips]), min([0] + [t[3] for t in tips])
    maxx, maxy = max([d["w"]] + [t[2] + t[4] for t in tips]), max([d["h"]] + [t[3] + t[5] for t in tips])
    # (the skin's glow reaches past the window's edge, issue #223)
    for r in d["regions"]:
        if r.get("blend") == "ADD":
            rc = r["rect"]
            minx, miny = min(minx, rc["x"]), min(miny, rc["y"])
            maxx, maxy = max(maxx, rc["x"] + rc["w"]), max(maxy, rc["y"] + rc["h"])
    ox, oy = margin - minx, margin - miny
    canvas = Image.new("RGBA", (int((maxx - minx + 2 * margin) * SCALE), int((maxy - miny + 2 * margin) * SCALE)), (0, 0, 0, 0))
    card_backdrop(canvas, d, ox, oy)
    for r in d["regions"]:
        rc = r["rect"]
        a = r.get("alpha", 1)
        if r["kind"] == "texture":
            if r.get("color"):
                fill(canvas, ox + rc["x"], oy + rc["y"], rc["w"], rc["h"], r["color"], a)
            else:
                im = load_texture(art(r))
                if im is not None:
                    im = skin_tint(crop(im, r.get("coord")), r, rc)
                    if r.get("blend") == "ADD":
                        add_paste(canvas, fade(im, a), ox + rc["x"], oy + rc["y"], rc["w"], rc["h"])
                    else:
                        paste(canvas, fade(im, a), ox + rc["x"], oy + rc["y"], rc["w"], rc["h"])
        elif r["kind"] == "text":
            draw_text(canvas, r, ox, oy, problems)
        elif r["kind"] == "button":
            if r.get("hover"):
                hl = load_texture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
                if hl is not None:
                    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
                    paste(layer, fade(hl, 0.35), ox + rc["x"], oy + rc["y"], rc["w"], rc["h"])
                    canvas.alpha_composite(layer)
            t = r.get("template")
            if t == "UIPanelButtonTemplate":
                panel_button(canvas, rc, ox, oy, r.get("text"), a)
            elif t == "UIPanelCloseButton":
                im = load_texture("Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
                if im is not None:
                    paste(canvas, fade(im, a), ox + rc["x"], oy + rc["y"], rc["w"], rc["h"])
            elif r.get("normal"):
                im = load_texture(r["normal"])
                if im is not None:
                    if r.get("dim"):
                        im = ImageOps.grayscale(im.convert("RGB")).convert("RGBA")
                        im.putalpha(load_texture(r["normal"]).getchannel("A"))
                        im = fade(im, 0.35)
                    paste(canvas, fade(im, a), ox + rc["x"], oy + rc["y"], rc["w"], rc["h"])
    for tip, laid, x, y, w, h, pad in tips:
        draw_tooltip(canvas, laid, ox + x, oy + y, w, h, pad)
    return canvas, problems


def render_file(args):
    src, dst = args
    d = json.load(open(src, encoding="utf-8"))
    im, problems = render(d)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    bg = Image.new("RGBA", im.size, (24, 26, 32, 255))
    bg.alpha_composite(im)
    bg.convert("RGB").save(dst, optimize=True)
    return dst, ["%s: %s" % (os.path.basename(src), p) for p in problems]


def prefetch():
    """Load what every worker needs once (downloads happen here, not in parallel)"""
    for name in font_sources():
        font(name)
    texture_index()
    listfile()


def render_all(dumps, out):
    prefetch()
    jobs = []
    for f in sorted(os.listdir(dumps)):
        if f.endswith(".json"):
            sub = "sweep" if f.startswith("sweep-") else "states"
            jobs.append((os.path.join(dumps, f), os.path.join(out, sub, f[:-5] + ".png")))
    # art first, in this process, so workers only read the cache
    for src, _ in jobs:
        d = json.load(open(src, encoding="utf-8"))
        for r in d["regions"]:
            if r.get("tex") is not None:
                load_texture(art(r))
            if r.get("normal") is not None:
                load_texture(r["normal"])
            if r["kind"] == "text":
                for m in re.finditer(r"\|T([^:|]+)", r["text"]):
                    load_texture(m.group(1))
    problems = []
    with ProcessPoolExecutor() as pool:
        for _, p in pool.map(render_file, jobs, chunksize=8):
            problems.extend(p)
    print("render_card: %d card states drawn in %s" % (len(jobs), out))
    return problems


# ---------------------------------------------------------------------------
# Posting images: 1200x675, a dark backdrop, the card at a readable size, one caption line
# ---------------------------------------------------------------------------
POST_W, POST_H = 1200, 675


def backdrop():
    im = Image.new("RGB", (POST_W, POST_H))
    top, bottom = (22, 25, 33), (10, 11, 15)
    d = ImageDraw.Draw(im)
    for yy in range(POST_H):
        t = yy / (POST_H - 1)
        d.line((0, yy, POST_W, yy), fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    glow = Image.new("L", (POST_W, POST_H), 0)
    ImageDraw.Draw(glow).ellipse((POST_W * 0.15, POST_H * 0.05, POST_W * 0.85, POST_H * 0.95), fill=40)
    glow = glow.filter(ImageFilter.GaussianBlur(120))
    im = Image.composite(Image.new("RGB", im.size, (48, 44, 30)), im, glow)
    return im.convert("RGBA")


def shadowed(canvas, im, x, y):
    sh = Image.new("RGBA", (im.size[0] + 60, im.size[1] + 60), (0, 0, 0, 0))
    sh.paste((0, 0, 0, 150), (30, 36, 30 + im.size[0], 36 + im.size[1]), im.getchannel("A"))
    sh = sh.filter(ImageFilter.GaussianBlur(14))
    canvas.alpha_composite(sh, (int(x) - 30, int(y) - 30))
    canvas.alpha_composite(im, (int(x), int(y)))


def text_px(canvas, text, x, y, px, color, anchor="la"):
    f = font("FRIZQT__.TTF").at(px)
    d = ImageDraw.Draw(canvas)
    d.text((x + 2, y + 2), text, font=f, fill=(0, 0, 0, 180), anchor=anchor)
    d.text((x, y), text, font=f, fill=color, anchor=anchor)


def caption_lines(text, px, width):
    f = font("FRIZQT__.TTF").at(px)
    words, lines, cur = text.split(), [], ""
    for w in words:
        test = (cur + " " + w).strip()
        if f.getlength(test) > width and cur:
            lines.append(cur)
            cur = w
        else:
            cur = test
    lines.append(cur)
    return lines


def compose(name, images, caption, labels=None):
    """Card images (2x renders) side by side on the backdrop, the caption below"""
    if "—" in caption:
        sys.exit("render_card: no em dashes in captions (%s)" % name)
    canvas = backdrop()
    text_px(canvas, "One More Thing", 40, 28, 26, (255, 209, 0, 255))
    text_px(canvas, "World of Warcraft: Forever addon", POST_W - 40, 33, 18, (170, 176, 190, 255), anchor="ra")
    lines = caption_lines(caption, 28, POST_W - 100)
    cap_h = 38 * len(lines)
    top, bottom = 78, POST_H - 30 - cap_h - 14
    gap = 40
    label_h = 30 if labels else 0
    avail_w = POST_W - 80 - gap * (len(images) - 1)
    avail_h = bottom - top - label_h
    total_w = sum(im.size[0] for im in images)
    tallest = max(im.size[1] for im in images)
    s = min(1.0, avail_w / total_w, avail_h / tallest)
    scaled = [im.resize((int(im.size[0] * s), int(im.size[1] * s)), Image.LANCZOS) for im in images]
    used = sum(im.size[0] for im in scaled) + gap * (len(scaled) - 1)
    x = (POST_W - used) / 2
    for k, im in enumerate(scaled):
        y = top + label_h + (avail_h - im.size[1]) / 2
        if labels:
            text_px(canvas, labels[k], x + im.size[0] / 2, y - 26, 20, (200, 205, 215, 255), anchor="ma")
        shadowed(canvas, im, x, y)
        x += im.size[0] + gap
    for k, line in enumerate(lines):
        text_px(canvas, line, POST_W / 2, POST_H - 30 - cap_h + k * 38, 28, (235, 236, 240, 255), anchor="ma")
    return canvas.convert("RGB"), s


def stack(images, gap=24):
    w = max(im.size[0] for im in images)
    h = sum(im.size[1] for im in images) + gap * (len(images) - 1)
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    y = 0
    for im in images:
        out.alpha_composite(im, (0, y))
        y += im.size[1] + gap
    return out


def unreleased(changelog):
    if not changelog or not os.path.exists(changelog):
        return []
    text = open(changelog, encoding="utf-8").read()
    m = re.search(r"^## Unreleased\s*\n(.*?)(?=^## |\Z)", text, re.S | re.M)
    lines = [l[2:].strip() for l in (m.group(1).splitlines() if m else []) if l.startswith("- ")]
    if not lines:
        # just released: Unreleased is empty, so picture the newest release instead
        m = re.search(r"^## v[^\n]*\n(.*?)(?=^## |\Z)", text, re.S | re.M)
        lines = [l[2:].strip() for l in (m.group(1).splitlines() if m else []) if l.startswith("- ")]
    return lines


def post_all(dumps, out, changelog=None):
    prefetch()
    states = {}
    for f in sorted(os.listdir(dumps)):
        if f.endswith(".json") and not f.startswith("sweep-"):
            d = json.load(open(os.path.join(dumps, f), encoding="utf-8"))
            states.setdefault(d["key"], {})[d["name"]] = (f[:-5], d)
    os.makedirs(out, exist_ok=True)
    written, problems = [], []
    new_lines = unreleased(changelog)

    def card(d):
        im, p = render(d)
        problems.extend("%s: %s" % (d["name"], x) for x in p)
        return im

    whats_new = 0
    for key, shots in states.items():
        names = sorted(shots)
        first_file, first = shots[key] if key in shots else shots[names[0]]
        if first.get("whatsNew"):
            # only when this release's changelog talks about it (one or two images)
            if not any(any(m in line for m in first.get("match") or []) for line in new_lines) or whats_new >= 2:
                continue
            whats_new += 1
        if first.get("compare"):
            full = card(shots[key][1])
            compact = stack([card(shots[key + "-compact"][1]), card(shots[key + "-compact-open"][1])])
            im, s = compose(key, [full, compact], first["caption"], ["Full", "Compact: the bar, and a list opened"])
        else:
            im, s = compose(key, [card(first)], first["caption"])
        path = os.path.join(out, first_file + ".png")
        im.save(path, optimize=True)
        written.append((path, s))
    for path, s in written:
        print("render_card: %s (card at %.2fx the game's size)" % (path, s * SCALE))
    if new_lines and whats_new == 0:
        print("render_card: no posting state matches this release's changelog; add one in tests/render.lua")
    return problems


def main(argv):
    if len(argv) < 3 or argv[0] not in ("render", "post", "all"):
        sys.exit(__doc__)
    mode, dumps, out = argv[0], argv[1], argv[2]
    changelog = None
    if "--changelog" in argv:
        changelog = argv[argv.index("--changelog") + 1]
    problems = []
    if mode in ("render", "all"):
        problems += render_all(dumps, out)
    if mode in ("post", "all"):
        problems += post_all(dumps, out, changelog)
    if problems:
        print("render_card: the drawing disagrees with the harness's layout:\n  " + "\n  ".join(problems[:40]), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main(sys.argv[1:])
