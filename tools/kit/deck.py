"""Render a deck spec into a .pptx, using only the standard library.

A product owner has to present this work, so the package would be half a tool
if it stopped at Markdown. There is no python-pptx dependency on purpose: this
has to run in a locked-down runner without a package install conversation.

The spec is Markdown, so the same file is readable by a person, writable by
any model, and reviewable in a pull request before anybody opens PowerPoint.

Spec grammar, one slide per `---` separator:

    # Deck title              title slide (first block only)
    : subtitle text           subtitle on the title slide

    ## Slide heading          a content slide
    : deck-level kicker       small line above the heading
    Plain paragraph text.
    - a bullet
    - another bullet
    @ 27.08% | of incidents caused by change      a stat tile
    > A callout band across the bottom.
    [[ left column | right column ]]              two columns of bullets

    ! diagram: path/to/outline.md                 a diagram, as editable shapes

Colors, fonts, footer and an optional company template come from a brand.json
(see fiserv/brand.json), so a team brands it once. Graduated from
urbanpabs/po-agent-repo into the product owner kit.
"""

from __future__ import annotations

import re
import zipfile
from dataclasses import dataclass, field
from datetime import date
from pathlib import Path
from typing import Any

EMU_W, EMU_H = 12192000, 6858000
L = 685800                      # left margin
W = EMU_W - 2 * L
R = L + W

DEFAULTS = {          # neutral; a company's colors go in its own brand.json
    "accent": "2F6FDE",
    "ink": "1F2937",
    "body": "4B5563",
    "rule": "D9D9D9",
    "band": "F3F4F6",
    "accent_wash": "E8EEFB",
    "paper": "FFFFFF",
    "font": "Arial",
    "footer": "",
}


def _esc(text: str) -> str:
    return (text.replace("&", "&amp;").replace("<", "&lt;")
                .replace(">", "&gt;").replace('"', "&quot;"))


# --------------------------------------------------------------------- spec


@dataclass
class Block:
    kind: str                       # text | bullet | stat | callout | columns
    text: str = ""
    extra: str = ""
    items: list[str] = field(default_factory=list)
    right: list[str] = field(default_factory=list)


@dataclass
class Slide:
    heading: str = ""
    kicker: str = ""
    is_title: bool = False
    blocks: list[Block] = field(default_factory=list)
    notes: str = ""


def parse_spec(text: str) -> list[Slide]:
    slides: list[Slide] = []
    for chunk in re.split(r"^\s*---\s*$", text, flags=re.M):
        if not chunk.strip():
            continue
        slide = Slide()
        notes: list[str] = []
        in_notes = False
        for raw in chunk.splitlines():
            line = raw.rstrip()
            if not line.strip():
                continue
            if line.strip().lower() in ("notes:", "## notes", "### notes"):
                in_notes = True
                continue
            if in_notes:
                notes.append(line.strip().lstrip("- ").strip())
                continue
            if line.startswith("# "):
                slide.heading, slide.is_title = line[2:].strip(), True
            elif line.startswith("## "):
                slide.heading = line[3:].strip()
            elif line.startswith(": "):
                slide.kicker = line[2:].strip()
            elif line.startswith("@ "):
                value, _, label = line[2:].partition("|")
                slide.blocks.append(Block("stat", value.strip(), label.strip()))
            elif line.startswith("> "):
                lead, _, rest = line[2:].partition("|")
                if rest:
                    slide.blocks.append(Block("callout", rest.strip(), lead.strip()))
                else:
                    slide.blocks.append(Block("callout", lead.strip()))
            elif line.startswith("! diagram:"):
                slide.blocks.append(Block("diagram", line.split(":", 1)[1].strip()))
            elif line.startswith("[[") and line.endswith("]]"):
                left, _, right = line[2:-2].partition("|")
                slide.blocks.append(Block(
                    "columns",
                    items=[p.strip() for p in left.split(";") if p.strip()],
                    right=[p.strip() for p in right.split(";") if p.strip()]))
            elif line.startswith(("- ", "* ")) or re.match(r"^\d+[.)] ", line):
                item = re.sub(r"^(?:[-*]|\d+[.)]) ", "", line).strip()
                if slide.blocks and slide.blocks[-1].kind == "bullet":
                    slide.blocks[-1].items.append(item)
                else:
                    slide.blocks.append(Block("bullet", items=[item]))
            else:
                slide.blocks.append(Block("text", line.strip()))
        slide.notes = "\n".join(notes)
        if slide.heading or slide.blocks:
            slides.append(slide)
    return slides


# ------------------------------------------------------------------ drawing


class _Canvas:
    def __init__(self, style: dict[str, str], templated: bool = False,
                 base_dir: Path | None = None):
        self.s = {**DEFAULTS, **style}
        self.base_dir = base_dir or Path(".")
        self.templated = templated
        self.L = int(self.s.get("margin") or (530352 if templated else L))
        self.W = EMU_W - 2 * self.L
        self.parts: list[str] = []
        self.n = 1

    def _run(self, text: str, sz: int, color: str, bold: int = 0) -> str:
        return (f'<a:r><a:rPr lang="en-US" sz="{sz}" b="{bold}" dirty="0">'
                f'<a:solidFill><a:srgbClr val="{color}"/></a:solidFill>'
                f'<a:latin typeface="{self.s["font"]}"/></a:rPr>'
                f'<a:t>{_esc(text)}</a:t></a:r>')

    def _para(self, runs: str, algn: str = "l", after: int = 0, line: int = 100000) -> str:
        return (f'<a:p><a:pPr algn="{algn}"><a:lnSpc><a:spcPct val="{line}"/></a:lnSpc>'
                f'<a:spcAft><a:spcPts val="{after}"/></a:spcAft></a:pPr>{runs}</a:p>')

    def shape(self, x: int, y: int, cx: int, cy: int, paras: str = "",
              fill: str | None = None, anchor: str = "t",
              lins: int = 0, tins: int = 0) -> None:
        self.n += 1
        f = (f'<a:solidFill><a:srgbClr val="{fill}"/></a:solidFill>'
             if fill else "<a:noFill/>")
        self.parts.append(
            f'<p:sp><p:nvSpPr><p:cNvPr id="{self.n}" name="Shape {self.n}"/>'
            f'<p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr>'
            f'<a:xfrm><a:off x="{x}" y="{y}"/><a:ext cx="{cx}" cy="{cy}"/></a:xfrm>'
            f'<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>{f}'
            f'<a:ln><a:noFill/></a:ln></p:spPr><p:txBody>'
            f'<a:bodyPr wrap="square" anchor="{anchor}" lIns="{lins}" rIns="{lins}" '
            f'tIns="{tins}" bIns="{tins}"/><a:lstStyle/>'
            f'{paras or self._para("")}</p:txBody></p:sp>')

    @staticmethod
    def _wrapped(text: str, width_emu: int, sz: int) -> int:
        """Estimate how many rendered lines a string takes, so boxes fit."""
        per_line = max(int(width_emu / 914400 * 144 / (sz / 100)), 12)
        return max(1, -(-len(text) // per_line))

    @staticmethod
    def _lh(sz: int) -> int:
        """One line of text at this size, in EMU (1.2 line spacing)."""
        return int(sz / 100 * 12700 * 1.2)

    def _stack(self, items: list[str], width: int, sz: int, gap_pts: int = 10) -> int:
        lines = sum(self._wrapped(i, width, sz) for i in items)
        return lines * self._lh(sz) + len(items) * gap_pts * 12700 + 60000

    def geom(self, x: int, y: int, cx: int, cy: int, prst: str, fill: str, line: str,
             paras: str = "") -> None:
        self.n += 1
        self.parts.append(
            f'<p:sp><p:nvSpPr><p:cNvPr id="{self.n}" name="Shape {self.n}"/><p:cNvSpPr/><p:nvPr/>'
            f'</p:nvSpPr><p:spPr><a:xfrm><a:off x="{x}" y="{y}"/><a:ext cx="{cx}" cy="{cy}"/>'
            f'</a:xfrm><a:prstGeom prst="{prst}"><a:avLst>'
            + ('<a:gd name="adj" fmla="val 8000"/>' if prst == "roundRect" else "")
            + f'</a:avLst></a:prstGeom><a:solidFill><a:srgbClr val="{fill}"/></a:solidFill>'
            f'<a:ln w="15875"><a:solidFill><a:srgbClr val="{line}"/></a:solidFill></a:ln>'
            f'</p:spPr><p:txBody><a:bodyPr wrap="square" anchor="ctr" lIns="45720" rIns="45720" '
            f'tIns="22860" bIns="22860"><a:normAutofit/></a:bodyPr><a:lstStyle/>'
            f'{paras or self._para("")}</p:txBody></p:sp>')

    def connector(self, x1: int, y1: int, x2: int, y2: int, color: str, arrow: bool) -> None:
        self.n += 1
        flip = (' flipH="1"' if x2 < x1 else "") + (' flipV="1"' if y2 < y1 else "")
        tail = '<a:tailEnd type="triangle"/>' if arrow else ""
        self.parts.append(
            f'<p:cxnSp><p:nvCxnSpPr><p:cNvPr id="{self.n}" name="Connector {self.n}"/>'
            f'<p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm{flip}>'
            f'<a:off x="{min(x1, x2)}" y="{min(y1, y2)}"/>'
            f'<a:ext cx="{abs(x2 - x1)}" cy="{abs(y2 - y1)}"/></a:xfrm>'
            f'<a:prstGeom prst="straightConnector1"><a:avLst/></a:prstGeom>'
            f'<a:ln w="19050"><a:solidFill><a:srgbClr val="{color}"/></a:solidFill>{tail}</a:ln>'
            f'</p:spPr></p:cxnSp>')

    def diagram(self, prims: list[tuple], x: int, y: int, w: int, h: int) -> None:
        """Draw diagram primitives (from diagram.layout) as native, editable shapes."""
        from .diagram import bounds
        bx0, by0, bw, bh = bounds(prims)
        k = min(w / bw, h / bh)
        ox, oy = x + (w - bw * k) / 2 - bx0 * k, y + (h - bh * k) / 2 - by0 * k
        X = lambda v: int(ox + v * k)  # noqa: E731
        Y = lambda v: int(oy + v * k)  # noqa: E731
        S = lambda v: int(v * k)       # noqa: E731
        pt = lambda size: max(int(size * k / 12700 * 100), 700)  # noqa: E731
        for p in prims:
            if p[0] in ("box", "diamond"):
                _, bx, by, bw, bh, text, fill, stroke, color, size, bold = p
                paras = self._para(self._run(text, pt(size), color, int(bold)), algn="ctr") \
                    if text else ""
                self.geom(X(bx), Y(by), S(bw), S(bh),
                          "roundRect" if p[0] == "box" else "diamond", fill, stroke, paras)
            elif p[0] == "text":
                _, tx, ty, tw, th, text, color, size, bold, align = p
                paras = "".join(self._para(self._run(t, pt(size), color, int(bold)),
                                           algn={"l": "l", "r": "r"}.get(align, "ctr"))
                                for t in text.split("\n"))
                self.shape(X(tx), Y(ty), S(tw), S(th), paras, anchor="ctr")
            elif p[0] == "line":
                _, x1, y1, x2, y2, color, arrow, label = p
                self.connector(X(x1), Y(y1), X(x2), Y(y2), color, arrow)
                if label:
                    self.shape(X((x1 + x2) / 2 - 80), Y((y1 + y2) / 2 - 26), S(160), S(22),
                               self._para(self._run(label, pt(11), color), algn="ctr"),
                               anchor="ctr")

    def rule(self, x: int, y: int, cx: int, cy: int, color: str) -> None:
        self.shape(x, y, cx, cy, fill=color)

    def render(self, slide: Slide, number: int, total: int) -> str:
        s = self.s
        self.parts, self.n = [], 1
        if slide.is_title:
            self._title_slide(slide)
        else:
            self._content_slide(slide)
        if s.get("footer") and not slide.is_title and not self.templated:
            self.shape(self.L, EMU_H - 520000, self.W, 260000,
                       self._para(self._run(f"{number}   {s['footer']}", 1000, "9B9B9B")),
                       anchor="ctr")
        body = "".join(self.parts)
        return (
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
            'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
            'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
            '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/>'
            '<p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/>'
            '<a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/>'
            f'</a:xfrm></p:grpSpPr>{body}</p:spTree></p:cSld>'
            '<p:clrMapOvr><a:overrideClrMapping bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" '
            'accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" '
            'accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>'
            '</p:clrMapOvr></p:sld>')

    # ------------------------------------------------------------- layouts
    def _title_slide(self, slide: Slide) -> None:
        s = self.s
        L, W = self.L, self.W
        if not self.templated:
            self.shape(0, 0, EMU_W, EMU_H, fill=s["paper"])
        lines = self._wrapped(slide.heading, W, 4400)
        self.rule(L, 2200000, 1100000, 70000, s["accent"])
        self.shape(L, 2420000, W, lines * self._lh(4400) + 80000,
                   self._para(self._run(slide.heading, 4400, s["ink"], 1), line=98000))
        sub = slide.kicker or next(
            (b.text for b in slide.blocks if b.kind == "text"), "")
        if sub:
            self.shape(L, 2420000 + lines * self._lh(4400) + 200000, W, 900000,
                       self._para(self._run(sub, 2000, s["body"]), line=112000))
        if s.get("footer") and not self.templated:
            self.shape(L, EMU_H - 520000, W, 260000,
                       self._para(self._run(s["footer"], 1000, "9B9B9B")), anchor="ctr")

    def _content_slide(self, slide: Slide) -> None:
        s = self.s
        L, W = self.L, self.W
        if not self.templated:
            self.shape(0, 0, EMU_W, EMU_H, fill=s["paper"])
        y = 380000 if self.templated else 440000
        if slide.kicker:
            self.shape(L, y, W, 300000,
                       self._para(self._run(slide.kicker.upper(), 1200, s["accent"], 1)))
            y += 320000
        hlines = self._wrapped(slide.heading, W, 2800)
        hh = hlines * self._lh(2800) + 60000
        self.shape(L, y, W, hh,
                   self._para(self._run(slide.heading, 2800, s["ink"], 1), line=100000))
        y += hh + 80000
        self.rule(L, y, 900000, 60000, s["accent"])
        y += 340000

        stats = [b for b in slide.blocks if b.kind == "stat"]
        if stats:
            gap, count = 228600, len(stats)
            cw = (W - (count - 1) * gap) // count
            th = 1500000
            for i, b in enumerate(stats):
                x = L + i * (cw + gap)
                self.shape(x, y, cw, th, fill=s["band"])
                self.shape(x + 200000, y, cw - 400000, th,
                           self._para(self._run(b.text, 4400, s["ink"], 1), after=200)
                           + self._para(self._run(b.extra, 1500, s["body"]), line=105000),
                           anchor="ctr")
            y += th + 300000

        for b in slide.blocks:
            if b.kind == "text":
                h = self._wrapped(b.text, W, 1800) * self._lh(1800) + 120000
                self.shape(L, y, W, h,
                           self._para(self._run(b.text, 1800, s["body"]), line=112000))
                y += h + 80000
            elif b.kind == "bullet":
                ps = ""
                for item in b.items:
                    lead, _, rest = item.partition(" | ")
                    runs = self._run("\u2022  ", 1800, s["accent"], 1)
                    runs += (self._run(lead + "  ", 1800, s["ink"], 1) + self._run(rest, 1800, s["body"])
                             if rest else self._run(lead, 1800, s["body"]))
                    ps += self._para(runs, after=1000, line=110000)
                height = self._stack(b.items, W - 300000, 1800)
                self.shape(L, y, W, height, ps)
                y += height + 100000
            elif b.kind == "columns":
                gap = 457200
                cw = (W - gap) // 2
                tallest = 0
                for col, items in ((0, b.items), (1, b.right)):
                    if not items:
                        continue
                    # The first entry is the column header, not a bullet.
                    ps = self._para(self._run(items[0], 1800, s["ink"], 1),
                                    after=1000, line=108000)
                    ps += "".join(
                        self._para(self._run("\u2022  " + it, 1600, s["body"]),
                                   after=800, line=110000) for it in items[1:])
                    height = self._stack(items, cw - 300000, 1700) + 100000
                    tallest = max(tallest, height)
                    self.shape(L + col * (cw + gap), y, cw, height, ps)
                y += tallest + 100000

        for b in slide.blocks:
            if b.kind == "diagram":
                from . import diagram as dg
                path = Path(b.text)
                if not path.is_absolute():
                    path = self.base_dir / path
                if not path.exists():
                    raise FileNotFoundError(
                        f"Diagram outline not found: {b.text} (paths are relative to the deck "
                        "outline's folder).")
                d = dg.parse(path.read_text(encoding="utf-8"))
                d.title = ""          # the slide heading already says it
                bottom = EMU_H - (1300000 if any(c.kind == "callout" for c in slide.blocks)
                                  else 620000)
                self.diagram(dg.layout(d, s), L, y, W, bottom - y)
                y = bottom

        callouts = [b for b in slide.blocks if b.kind == "callout"]
        for b in callouts:
            cy = max(800000, self._wrapped(
                (b.extra + " " + b.text).strip(), W - 600000, 1600) * self._lh(1600) + 360000)
            top = min(y + 80000, EMU_H - 700000 - cy)
            self.shape(L, top, W, cy, fill=s["accent_wash"])
            self.rule(L, top, 76200, cy, s["accent"])
            runs = (self._run(b.extra + "  ", 1600, s["accent"], 1) if b.extra else "")
            runs += self._run(b.text, 1600, s["body"])
            self.shape(L + 280000, top, W - 560000, cy,
                       self._para(runs, line=110000), anchor="ctr")
            y = top + cy + 120000


# ----------------------------------------------------------------- package

_CT = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>
<Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/>
<Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/>
<Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>
<Override PartName="/ppt/notesMasters/notesMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.notesMaster+xml"/>
{slides}</Types>"""

_ROOT_RELS = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>
</Relationships>"""

_THEME = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="po-agent">
<a:themeElements><a:clrScheme name="po"><a:dk1><a:srgbClr val="000000"/></a:dk1>
<a:lt1><a:srgbClr val="FFFFFF"/></a:lt1><a:dk2><a:srgbClr val="44546A"/></a:dk2>
<a:lt2><a:srgbClr val="E7E6E6"/></a:lt2><a:accent1><a:srgbClr val="{accent}"/></a:accent1>
<a:accent2><a:srgbClr val="{ink}"/></a:accent2><a:accent3><a:srgbClr val="A5A5A5"/></a:accent3>
<a:accent4><a:srgbClr val="FFC000"/></a:accent4><a:accent5><a:srgbClr val="5B9BD5"/></a:accent5>
<a:accent6><a:srgbClr val="70AD47"/></a:accent6><a:hlink><a:srgbClr val="0563C1"/></a:hlink>
<a:folHlink><a:srgbClr val="954F72"/></a:folHlink></a:clrScheme>
<a:fontScheme name="po"><a:majorFont><a:latin typeface="{font}"/><a:ea typeface=""/>
<a:cs typeface=""/></a:majorFont><a:minorFont><a:latin typeface="{font}"/>
<a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme>
<a:fmtScheme name="po"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill>
<a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/>
</a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w="6350"><a:solidFill>
<a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="12700"><a:solidFill>
<a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="19050"><a:solidFill>
<a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst>
<a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle>
<a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle>
</a:effectStyleLst><a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill>
<a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill>
<a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme>
</a:themeElements></a:theme>"""

_MASTER = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:sldMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
<p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val="FFFFFF"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>
<p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>
</p:spTree></p:cSld><p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>
<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst></p:sldMaster>"""

_MASTER_RELS = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>
</Relationships>"""

_LAYOUT = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:sldLayout xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" type="blank" preserve="1">
<p:cSld name="Blank"><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>
</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>"""

_LAYOUT_RELS = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/>
</Relationships>"""

_NOTES_MASTER = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:notesMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>
<p:sp><p:nvSpPr><p:cNvPr id="2" name="Notes Placeholder 1"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr>
<p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm>
<a:off x="685800" y="2057400"/><a:ext cx="5486400" cy="7315200"/></a:xfrm>
<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/>
<a:p><a:endParaRPr lang="en-US"/></a:p></p:txBody></p:sp>
</p:spTree></p:cSld><p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>
</p:notesMaster>"""

_NOTES_MASTER_RELS = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>
</Relationships>"""


def _notes_slide(text: str) -> str:
    paras = "".join(
        '<a:p><a:r><a:rPr lang="en-US" sz="1200" dirty="0"/>'
        f"<a:t>{_esc(line)}</a:t></a:r></a:p>"
        for line in text.splitlines() if line.strip())
    return (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<p:notes xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
        '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/>'
        '<p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/>'
        '<a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm>'
        '</p:grpSpPr><p:sp><p:nvSpPr><p:cNvPr id="2" name="Notes Placeholder 1"/>'
        '<p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr>'
        '<p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr><p:spPr/>'
        f'<p:txBody><a:bodyPr/><a:lstStyle/>{paras or "<a:p/>"}</p:txBody></p:sp>'
        '</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:notes>')


_NOTES_RELS = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesMaster" Target="../notesMasters/notesMaster1.xml"/>
<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="../slides/slide{n}.xml"/>
</Relationships>"""

_SLIDE_RELS = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
</Relationships>"""


def build(spec_text: str, out_path: str | Path, style: dict[str, Any] | None = None,
          template: str | Path | None = None, layout: str | None = None,
          base_dir: str | Path | None = None) -> Path:
    """Render a spec. With `template`, slides are injected into a corporate
    .pptx so the master, layouts, fonts, logo and footer are the real ones."""
    if template:
        return _build_on_template(spec_text, out_path, style or {}, template, layout, base_dir)
    slides = parse_spec(spec_text)
    if not slides:
        raise ValueError("The deck spec produced no slides.")
    canvas = _Canvas(_clean(style), base_dir=Path(base_dir) if base_dir else None)

    sld_ids, sld_rels, ct_rows = [], [], []
    for i in range(len(slides)):
        n = i + 1
        sld_ids.append(f'<p:sldId id="{255 + n}" r:id="rId{n + 1}"/>')
        sld_rels.append(
            f'<Relationship Id="rId{n + 1}" Type="http://schemas.openxmlformats.org'
            f'/officeDocument/2006/relationships/slide" Target="slides/slide{n}.xml"/>')
        ct_rows.append(
            f'<Override PartName="/ppt/slides/slide{n}.xml" ContentType='
            '"application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>')
        if slides[i].notes:
            ct_rows.append(
                f'<Override PartName="/ppt/notesSlides/notesSlide{n}.xml" ContentType='
                '"application/vnd.openxmlformats-officedocument.presentationml'
                '.notesSlide+xml"/>')

    presentation = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
        '<p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>'
        f'<p:sldIdLst>{"".join(sld_ids)}</p:sldIdLst>'
        f'<p:notesMasterIdLst><p:notesMasterId r:id="rId{len(slides) + 3}"/>'
        '</p:notesMasterIdLst>'
        f'<p:sldSz cx="{EMU_W}" cy="{EMU_H}"/><p:notesSz cx="{EMU_H}" cy="{EMU_W}"/>'
        '</p:presentation>')

    pres_rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument'
        '/2006/relationships/slideMaster" Target="slideMasters/slideMaster1.xml"/>'
        + "".join(sld_rels) +
        f'<Relationship Id="rId{len(slides) + 2}" Type="http://schemas.openxmlformats.org'
        '/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>'
        f'<Relationship Id="rId{len(slides) + 3}" Type="http://schemas.openxmlformats.org'
        '/officeDocument/2006/relationships/notesMaster" '
        'Target="notesMasters/notesMaster1.xml"/>'
        '</Relationships>')

    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", _CT.format(slides="".join(ct_rows)))
        z.writestr("_rels/.rels", _ROOT_RELS)
        z.writestr("ppt/presentation.xml", presentation)
        z.writestr("ppt/_rels/presentation.xml.rels", pres_rels)
        z.writestr("ppt/theme/theme1.xml", _THEME.format(**canvas.s))
        z.writestr("ppt/slideMasters/slideMaster1.xml", _MASTER)
        z.writestr("ppt/slideMasters/_rels/slideMaster1.xml.rels", _MASTER_RELS)
        z.writestr("ppt/slideLayouts/slideLayout1.xml", _LAYOUT)
        z.writestr("ppt/slideLayouts/_rels/slideLayout1.xml.rels", _LAYOUT_RELS)
        z.writestr("ppt/notesMasters/notesMaster1.xml", _NOTES_MASTER)
        z.writestr("ppt/notesMasters/_rels/notesMaster1.xml.rels", _NOTES_MASTER_RELS)
        for i, slide in enumerate(slides, 1):
            z.writestr(f"ppt/slides/slide{i}.xml",
                       canvas.render(slide, i, len(slides)))
            rels = _SLIDE_RELS
            if slide.notes:
                rels = rels.replace(
                    "</Relationships>",
                    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org'
                    '/officeDocument/2006/relationships/notesSlide" '
                    f'Target="../notesSlides/notesSlide{i}.xml"/></Relationships>')
                z.writestr(f"ppt/notesSlides/notesSlide{i}.xml", _notes_slide(slide.notes))
                z.writestr(f"ppt/notesSlides/_rels/notesSlide{i}.xml.rels",
                           _NOTES_RELS.format(n=i))
            z.writestr(f"ppt/slides/_rels/slide{i}.xml.rels", rels)
    return out


def _build_on_template(spec_text: str, out_path: str | Path, style: dict[str, Any],
                       template: str | Path, layout: str | None,
                       base_dir: str | Path | None = None) -> Path:
    """Keep everything in the template except its slides, then add ours.

    The brand lives in the slide master and layouts, so a slide that points at
    the right layout inherits the background, the logo and the footer without
    us drawing any of it.
    """
    import re as _re

    slides = parse_spec(spec_text)
    if not slides:
        raise ValueError("The deck spec produced no slides.")

    src = Path(template)
    with zipfile.ZipFile(src) as z:
        parts = {name: z.read(name) for name in z.namelist()}

    # Which layout do the new slides sit on? Default to the one the template's
    # own first slide used, which is the one somebody already chose by hand.
    layout_target = layout
    if not layout_target:
        rels = [n for n in parts if _re.fullmatch(r"ppt/slides/_rels/slide\d+\.xml\.rels", n)]
        for name in sorted(rels):
            found = _re.search(rb'Target="\.\./(slideLayouts/slideLayout\d+\.xml)"',
                               parts[name])
            if found:
                layout_target = found.group(1).decode()
                break
    if not layout_target:
        raise ValueError(f"No slide layout found in {src}. Pass layout= explicitly.")
    if f"ppt/{layout_target}" not in parts:
        raise ValueError(f"{layout_target} is not in {src}.")

    keep = {n: b for n, b in parts.items()
            if not n.startswith(("ppt/slides/", "ppt/notesSlides/"))}

    canvas = _Canvas(_clean(style), templated=True,
                     base_dir=Path(base_dir) if base_dir else None)

    # presentation.xml: swap the slide id list, keep everything else
    pres = keep["ppt/presentation.xml"].decode("utf-8")
    base = 900                                   # relationship ids we add
    ids = "".join(f'<p:sldId id="{600 + i}" r:id="rId{base + i}"/>'
                  for i in range(1, len(slides) + 1))
    pres = _re.sub(r"<p:sldIdLst>.*?</p:sldIdLst>", f"<p:sldIdLst>{ids}</p:sldIdLst>",
                   pres, flags=_re.S)
    if "<p:sldIdLst>" not in pres:
        pres = pres.replace("<p:sldMasterIdLst>",
                            f"<p:sldIdLst>{ids}</p:sldIdLst><p:sldMasterIdLst>", 1)
    keep["ppt/presentation.xml"] = pres.encode("utf-8")

    # presentation rels: drop old slide rels, add ours
    prels = keep["ppt/_rels/presentation.xml.rels"].decode("utf-8")
    prels = _re.sub(r'<Relationship[^>]*?/slide"[^>]*?/>', "", prels)
    prels = _re.sub(r'<Relationship[^>]*Target="slides/slide\d+\.xml"[^>]*/>', "", prels)
    added = "".join(
        f'<Relationship Id="rId{base + i}" Type="http://schemas.openxmlformats.org'
        f'/officeDocument/2006/relationships/slide" Target="slides/slide{i}.xml"/>'
        for i in range(1, len(slides) + 1))
    prels = prels.replace("</Relationships>", added + "</Relationships>")
    keep["ppt/_rels/presentation.xml.rels"] = prels.encode("utf-8")

    # content types: drop old slide overrides, add ours
    ct = keep["[Content_Types].xml"].decode("utf-8")
    ct = _re.sub(r'<Override PartName="/ppt/(slides|notesSlides)/[^"]*"[^>]*/>', "", ct)
    rows = []
    has_notes_master = any(n.startswith("ppt/notesMasters/") for n in keep)
    for i, sl in enumerate(slides, 1):
        rows.append(f'<Override PartName="/ppt/slides/slide{i}.xml" ContentType='
                    '"application/vnd.openxmlformats-officedocument.presentationml'
                    '.slide+xml"/>')
        if sl.notes and has_notes_master:
            rows.append(f'<Override PartName="/ppt/notesSlides/notesSlide{i}.xml" '
                        'ContentType="application/vnd.openxmlformats-officedocument'
                        '.presentationml.notesSlide+xml"/>')
    ct = ct.replace("</Types>", "".join(rows) + "</Types>")
    keep["[Content_Types].xml"] = ct.encode("utf-8")

    notes_master = next((n for n in keep if _re.fullmatch(
        r"ppt/notesMasters/notesMaster\d+\.xml", n)), None)

    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for name, blob in keep.items():
            z.writestr(name, blob)
        for i, sl in enumerate(slides, 1):
            z.writestr(f"ppt/slides/slide{i}.xml", canvas.render(sl, i, len(slides)))
            rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                    '<Relationships xmlns="http://schemas.openxmlformats.org'
                    '/package/2006/relationships">'
                    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org'
                    '/officeDocument/2006/relationships/slideLayout" '
                    f'Target="../{layout_target}"/>')
            if sl.notes and notes_master:
                rels += ('<Relationship Id="rId2" Type="http://schemas.openxmlformats.org'
                         '/officeDocument/2006/relationships/notesSlide" '
                         f'Target="../notesSlides/notesSlide{i}.xml"/>')
                z.writestr(f"ppt/notesSlides/notesSlide{i}.xml", _notes_slide(sl.notes))
                z.writestr(
                    f"ppt/notesSlides/_rels/notesSlide{i}.xml.rels",
                    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                    '<Relationships xmlns="http://schemas.openxmlformats.org'
                    '/package/2006/relationships">'
                    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org'
                    '/officeDocument/2006/relationships/notesMaster" '
                    f'Target="../{notes_master.split("ppt/")[1]}"/>'
                    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org'
                    '/officeDocument/2006/relationships/slide" '
                    f'Target="../slides/slide{i}.xml"/></Relationships>')
            rels += "</Relationships>"
            z.writestr(f"ppt/slides/_rels/slide{i}.xml.rels", rels)
    return out




def _clean(style: dict[str, Any] | None) -> dict[str, str]:
    """Brand settings as strings; keys that aren't drawing settings are ignored."""
    skip = {"template", "layout", "name", "notes"}
    return {k: str(v) for k, v in (style or {}).items()
            if v is not None and k not in skip and not k.startswith("_")}


def build_diagram_deck(d, out_path: str | Path, style: dict[str, Any] | None = None) -> Path:
    """A one-slide deck holding just the diagram, as shapes to copy into any deck."""
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        (Path(tmp) / "d.md").write_text(_outline_of(d), encoding="utf-8")
        spec = f"## {d.title or 'Diagram'}\n! diagram: d.md\n"
        return build(spec, out_path, style=style, base_dir=tmp)


def _outline_of(d) -> str:
    """Write a parsed diagram back out as an outline (title moves to the slide)."""
    key = {"layered": "layer", "swimlane": "lane", "roadmap": "phase",
           "quadrant": "quadrant", "flow": "step"}[d.kind]
    lines = [f"type: {d.kind}"]
    gates = dict(d.gates)
    for i, (name, items) in enumerate(d.rows):
        lines.append(f"{key}: {name}" + (f" | {'; '.join(items)}" if items else ""))
        if i in gates:
            lines.append(f"gate: {gates[i]}")
    for a, b, label in d.links:
        lines.append(f"link: {a} -> {b}" + (f" | {label}" if label else ""))
    if any(d.axes):
        lines.append(f"axes: {d.axes[0]} -> {d.axes[1]} | {d.axes[2]} -> {d.axes[3]}")
    return "\n".join(lines)


def lint(spec_text: str) -> list[str]:
    """The deck skill's rules, checked before anyone opens PowerPoint."""
    warnings = []
    for n, sl in enumerate(parse_spec(spec_text), 1):
        where = f"Slide {n} ({sl.heading[:40]})"
        if not sl.is_title and len(sl.heading.split()) > 12:
            warnings.append(f"{where}: the heading is {len(sl.heading.split())} words; keep it "
                            "to one line, about 12 words.")
        bullets = [i for b in sl.blocks if b.kind == "bullet" for i in b.items]
        if len(bullets) > 5:
            warnings.append(f"{where}: {len(bullets)} bullets; five at most, the rest in notes.")
        for i in bullets:
            if len(i.replace("|", " ").split()) > 12:
                warnings.append(f"{where}: a bullet runs {len(i.split())} words: '{i[:40]}...'.")
        stats = [b for b in sl.blocks if b.kind == "stat"]
        if len(stats) > 4:
            warnings.append(f"{where}: {len(stats)} stat tiles; four at most fit.")
        if sum(1 for b in sl.blocks if b.kind == "callout") > 1:
            warnings.append(f"{where}: more than one callout.")
        if not sl.is_title and not sl.notes:
            warnings.append(f"{where}: no speaker notes.")
    return warnings
