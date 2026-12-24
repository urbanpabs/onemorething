"""Diagrams from a short outline: editable PowerPoint shapes or an SVG image.

A light version of archify for locked-down work machines: standard library
only, five standard templates, the same brand colors as the decks.

Outline grammar (one item per line, `#` lines are comments):

    type: layered | flow | swimlane | roadmap | quadrant
    title: Optional title

    layered    layer: Name | box; box; box           (top layer first)
    flow       step: Name | optional note
               link: From -> To | optional label     (default: steps in order)
    swimlane   lane: Name | box; box; box
               link: From -> To | optional label     (default: left to right in a lane)
    roadmap    phase: Name | item; item
               gate: Name                            (sits after the phase above it)
    quadrant   axes: x low -> x high | y low -> y high
               quadrant: Name | item; item          (top-left, top-right,
                                                     bottom-left, bottom-right)

The layout works in a 1200 x 675 box (16:9). to_svg() draws it as an image,
and deck.py draws the same primitives as native shapes people can edit.
"""

from __future__ import annotations

from dataclasses import dataclass, field

BOX_W, BOX_H = 1200, 675
TYPES = ("layered", "flow", "swimlane", "roadmap", "quadrant")

NEUTRAL = {"accent": "2F6FDE", "ink": "1F2937", "body": "4B5563", "rule": "D9D9D9",
           "band": "F3F4F6", "accent_wash": "E8EEFB", "paper": "FFFFFF", "font": "Arial"}


@dataclass
class Diagram:
    kind: str = ""
    title: str = ""
    rows: list[tuple[str, list[str]]] = field(default_factory=list)  # name, items
    links: list[tuple[str, str, str]] = field(default_factory=list)   # from, to, label
    gates: list[tuple[int, str]] = field(default_factory=list)        # after row index
    axes: tuple[str, str, str, str] = ("", "", "", "")


def parse(text: str) -> Diagram:
    d = Diagram()
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or ":" not in line:
            continue
        key, _, rest = line.partition(":")
        key, rest = key.strip().lower(), rest.strip()
        name, _, tail = rest.partition("|")
        name, tail = name.strip(), tail.strip()
        items = [i.strip() for i in tail.split(";") if i.strip()]
        if key == "type":
            d.kind = rest.lower()
        elif key == "title":
            d.title = rest
        elif key in ("layer", "lane", "phase", "quadrant"):
            d.rows.append((name, items))
        elif key == "step":
            d.rows.append((name, [tail] if tail else []))
        elif key == "gate":
            d.gates.append((len(d.rows) - 1, rest))
        elif key == "link":
            a, _, b = name.partition("->")
            d.links.append((a.strip(), b.strip(), tail))
        elif key == "axes":
            x, _, y = rest.partition("|")
            x0, _, x1 = x.partition("->")
            y0, _, y1 = y.partition("->")
            d.axes = (x0.strip(), x1.strip(), y0.strip(), y1.strip())
    if d.kind not in TYPES:
        raise ValueError(f"type must be one of {', '.join(TYPES)}, not '{d.kind}'.")
    if not d.rows:
        raise ValueError("The diagram outline has nothing to draw.")
    return d


# ------------------------------------------------------------------ layout
# Primitives: ("box", x, y, w, h, text, fill, stroke, color, size, bold)
#             ("diamond", x, y, w, h, text, fill, stroke, color, size, bold)
#             ("text", x, y, w, h, text, color, size, bold, align)
#             ("line", x1, y1, x2, y2, color, arrow, label)

def layout(d: Diagram, brand: dict | None = None) -> list[tuple]:
    b = {**NEUTRAL, **(brand or {})}
    out: list[tuple] = []
    top = 40
    if d.title:
        out.append(("text", 40, 24, BOX_W - 80, 44, d.title, b["ink"], 30, True, "l"))
        top = 92
    area = (40, top, BOX_W - 80, BOX_H - top - 30)
    {"layered": _layered, "flow": _flow, "swimlane": _swimlane,
     "roadmap": _roadmap, "quadrant": _quadrant}[d.kind](d, b, area, out)
    return out


def _centers(out: list[tuple]) -> dict[str, tuple[float, float, float, float]]:
    return {p[5]: (p[1], p[2], p[3], p[4]) for p in out if p[0] in ("box", "diamond")}


def _connect(out, a, bx, color, label=""):
    ax, ay, aw, ah = a
    bx_, by, bw, bh = bx
    # Lanes far apart: go around the boxes in between by entering from the side.
    if abs(by - ay) > 2.2 * max(ah, bh) and abs(bx_ - ax) < aw / 2:
        x1, y1 = ax, ay + ah / 2
        x2, y2 = bx_, by + bh / 2
        mid = min(ax, bx_) - 14
        out.append(("line", x1, y1, mid, y1, color, False, ""))
        out.append(("line", mid, y1, mid, y2, color, False, ""))
        out.append(("line", mid, y2, x2, y2, color, True, label))
        return
    if abs((ay + ah / 2) - (by + bh / 2)) < 4 or bx_ >= ax + aw:   # left to right
        x1, y1 = ax + aw, ay + ah / 2
        x2, y2 = bx_, by + bh / 2
    elif bx_ + bw <= ax:                                           # right to left
        x1, y1 = ax, ay + ah / 2
        x2, y2 = bx_ + bw, by + bh / 2
    elif by >= ay + ah:                                            # down, left of center
        x1, y1 = ax + aw * 0.3, ay + ah
        x2, y2 = bx_ + bw * 0.3, by
    else:                                                          # up, right of center
        x1, y1 = ax + aw * 0.7, ay
        x2, y2 = bx_ + bw * 0.7, by + bh
    out.append(("line", x1, y1, x2, y2, color, True, label))


def _links(d, b, out, default_pairs):
    boxes = _centers(out)
    pairs = d.links or default_pairs
    for a, c, label in pairs:
        if a in boxes and c in boxes:
            _connect(out, boxes[a], boxes[c], b["body"], label)


def _layered(d, b, area, out):
    x, y, w, h = area
    n = len(d.rows)
    gap = 14
    lh = (h - gap * (n - 1)) / n
    label_w = 190
    for i, (name, items) in enumerate(d.rows):
        ly = y + i * (lh + gap)
        out.append(("box", x, ly, w, lh, "", b["band"], b["rule"], b["ink"], 14, False))
        out.append(("text", x + 16, ly, label_w - 24, lh, name, b["ink"], 20, True, "l"))
        if items:
            iw = (w - label_w - 16 - 12 * (len(items) - 1)) / len(items)
            for j, it in enumerate(items):
                out.append(("box", x + label_w + j * (iw + 12), ly + 12, iw, lh - 24, it,
                            b["paper"], b["accent"], b["ink"], 18, False))


def _flow(d, b, area, out):
    x, y, w, h = area
    n = len(d.rows)
    gap = 48
    bw = min(260, (w - gap * (n - 1)) / n)
    total = n * bw + gap * (n - 1)
    x0 = x + (w - total) / 2
    bh = 130
    by = y + 30
    for i, (name, note) in enumerate(d.rows):
        bx = x0 + i * (bw + gap)
        out.append(("box", bx, by, bw, bh, name, b["accent_wash"], b["accent"], b["ink"], 21,
                    True))
        if note:
            out.append(("text", bx - 6, by + bh + 12, bw + 12, 90, note[0], b["body"], 17, False,
                        "c"))
    _links(d, b, out, [(d.rows[i][0], d.rows[i + 1][0], "") for i in range(n - 1)])


def _swimlane(d, b, area, out):
    x, y, w, h = area
    n = len(d.rows)
    lh = h / n
    label_w = 170
    cols = max(len(items) for _, items in d.rows) or 1
    cw = (w - label_w - 20) / cols
    default = []
    for i, (name, items) in enumerate(d.rows):
        ly = y + i * lh
        out.append(("box", x, ly, w, lh, "", b["band"] if i % 2 == 0 else b["paper"], b["rule"],
                    b["ink"], 14, False))
        out.append(("text", x + 14, ly, label_w - 20, lh, name, b["ink"], 19, True, "l"))
        for j, it in enumerate(items):
            bx = x + label_w + j * cw + 10
            out.append(("box", bx, ly + lh * 0.22, cw - 30, lh * 0.56, it, b["paper"],
                        b["accent"], b["ink"], 17, False))
            if j:
                default.append((items[j - 1], it, ""))
    _links(d, b, out, default)


def _roadmap(d, b, area, out):
    x, y, w, h = area
    n = len(d.rows)
    gate_w = 96 if d.gates else 0
    gap = 10
    pw = (w - gate_w * len(d.gates) - gap * (n - 1)) / n
    cx = x
    after = {i: name for i, name in d.gates}
    for i, (name, items) in enumerate(d.rows):
        out.append(("box", cx, y, pw, 64, name, b["accent"], b["accent"], b["paper"], 21, True))
        for j, it in enumerate(items):
            out.append(("box", cx, y + 82 + j * 76, pw, 62, it, b["paper"], b["rule"], b["ink"],
                        17, False))
        cx += pw + gap
        if i in after:
            out.append(("diamond", cx, y - 4, gate_w - gap, 64, after[i], b["ink"], b["ink"],
                        b["paper"], 12, True))
            out.append(("line", cx + (gate_w - gap) / 2, y + 60, cx + (gate_w - gap) / 2,
                        y + h, b["rule"], False, ""))
            cx += gate_w


def _quadrant(d, b, area, out):
    x, y, w, h = area
    pad = 44
    qx, qy, qw, qh = x + pad, y, (w - pad) / 2, (h - pad) / 2
    for i, (name, items) in enumerate(d.rows[:4]):
        bx = qx + (i % 2) * qw
        by = qy + (i // 2) * qh
        fill = b["accent_wash"] if i == 1 else b["band"]
        out.append(("box", bx + 4, by + 4, qw - 8, qh - 8, "", fill, b["rule"], b["ink"], 14,
                    False))
        out.append(("text", bx + 20, by + 14, qw - 40, 36, name, b["ink"], 22, True, "l"))
        body = "\n".join(f"·  {it}" for it in items)
        out.append(("text", bx + 20, by + 56, qw - 40, qh - 76, body, b["body"], 18, False,
                    "l"))
    x0, x1, y0, y1 = d.axes
    out.append(("line", qx, y + h - pad + 14, x + w, y + h - pad + 14, b["body"], True, ""))
    out.append(("line", x + 20, y + h - pad, x + 20, y, b["body"], True, ""))
    if x0 or x1:
        out.append(("text", qx, y + h - 26, qw, 24, x0, b["body"], 12, False, "l"))
        out.append(("text", qx + qw, y + h - 26, qw, 24, x1, b["body"], 12, False, "r"))
    if y0 or y1:
        out.append(("text", x - 30, y + h - pad - 30, 60, 24, y0, b["body"], 11, False, "c"))
        out.append(("text", x - 30, y - 4, 60, 24, y1, b["body"], 11, False, "c"))


def bounds(prims: list[tuple], pad: float = 16) -> tuple[float, float, float, float]:
    """The box around everything drawn, so a picture can be cropped and scaled to fit."""
    xs, ys = [], []
    for p in prims:
        if p[0] == "line":
            xs += [p[1], p[3]]
            ys += [p[2], p[4]]
        else:
            xs += [p[1], p[1] + p[3]]
            ys += [p[2], p[2] + p[4]]
    x0, y0 = max(min(xs) - pad, -40), max(min(ys) - pad, 0)
    return x0, y0, max(xs) + pad - x0, max(ys) + pad - y0


# --------------------------------------------------------------------- svg

def _esc(t: str) -> str:
    return (t.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
             .replace('"', "&quot;"))


def _wrap(text: str, width: float, size: float) -> list[str]:
    per = max(int(width / (size * 0.55)), 6)
    lines: list[str] = []
    for para in text.split("\n"):
        cur = ""
        for word in para.split():
            if cur and len(cur) + 1 + len(word) > per:
                lines.append(cur)
                cur = word
            else:
                cur = f"{cur} {word}".strip()
        lines.append(cur)
    return lines


def _svg_text(x, y, w, h, text, color, size, bold, align, font) -> str:
    lines = _wrap(text, w - 12, size)
    lh = size * 1.25
    top = y + (h - lh * len(lines)) / 2 + size * 0.95
    anchor, tx = {"l": ("start", x + 6), "r": ("end", x + w - 6)}.get(align, ("middle", x + w / 2))
    spans = "".join(f'<tspan x="{tx:.1f}" y="{top + i * lh:.1f}">{_esc(t)}</tspan>'
                    for i, t in enumerate(lines))
    weight = ' font-weight="bold"' if bold else ""
    return (f'<text font-family="{font}, Helvetica, sans-serif" font-size="{size}"{weight} '
            f'fill="#{color}" text-anchor="{anchor}">{spans}</text>')


def to_svg(d: Diagram, brand: dict | None = None) -> str:
    b = {**NEUTRAL, **(brand or {})}
    prims = layout(d, b)
    x0, y0, vw, vh = bounds(prims, pad=24)
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{x0:.0f} {y0:.0f} {vw:.0f} '
             f'{vh:.0f}" width="{vw:.0f}" height="{vh:.0f}">',
             '<defs><marker id="arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" '
             'markerHeight="7" orient="auto-start-reverse"><path d="M 0 0 L 10 5 L 0 10 z" '
             f'fill="#{b["body"]}"/></marker></defs>',
             f'<rect x="{x0:.0f}" y="{y0:.0f}" width="{vw:.0f}" height="{vh:.0f}" '
             f'fill="#{b["paper"]}"/>']
    for p in prims:
        if p[0] == "box":
            _, x, y, w, h, text, fill, stroke, color, size, bold = p
            parts.append(f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="6" '
                         f'fill="#{fill}" stroke="#{stroke}" stroke-width="1.5"/>')
            if text:
                parts.append(_svg_text(x, y, w, h, text, color, size, bold, "c", b["font"]))
        elif p[0] == "diamond":
            _, x, y, w, h, text, fill, stroke, color, size, bold = p
            pts = f"{x + w / 2:.1f},{y:.1f} {x + w:.1f},{y + h / 2:.1f} {x + w / 2:.1f},{y + h:.1f} {x:.1f},{y + h / 2:.1f}"
            parts.append(f'<polygon points="{pts}" fill="#{fill}" stroke="#{stroke}"/>')
            parts.append(_svg_text(x, y, w, h, text, color, size, bold, "c", b["font"]))
        elif p[0] == "text":
            _, x, y, w, h, text, color, size, bold, align = p
            parts.append(_svg_text(x, y, w, h, text, color, size, bold, align, b["font"]))
        elif p[0] == "line":
            _, x1, y1, x2, y2, color, arrow, label = p
            mk = ' marker-end="url(#arrow)"' if arrow else ""
            parts.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" '
                         f'stroke="#{color}" stroke-width="2"{mk}/>')
            if label:
                parts.append(_svg_text((x1 + x2) / 2 - 80, (y1 + y2) / 2 - 26, 160, 22, label,
                                       b["body"], 11, False, "c", b["font"]))
    parts.append("</svg>")
    return "\n".join(parts)
