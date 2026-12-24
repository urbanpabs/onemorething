"""Stat cards and charts for static pages: inline SVG and CSS, standard library only.

A stat card is a figure with a delta chip and a trend. The chip knows whether up is good: a
release frequency going up is green, a lead time going up is red, a neutral measure stays gray.
The trend is a line that fades to its baseline under a haloed end dot, or one rounded bar per
period with the latest in full color (bars read counts better than a line). A target adds a
meter toward a goal or a limit. A group splits stats with hairlines instead of nesting cards.

    stat_group([stat_card("Lead time", "6.1 h", delta=-0.31, delta_label="vs last week",
                          good="down", trend=[9.0, 7.2, 6.1])])

A chart is a line, area or bar plot with a headline number, a direct label at the end, and the
real data table under a toggle, so nothing rests on the picture alone.

Accessibility: the delta always has an arrow and a hidden "Up" or "Down", so its meaning never
rests on color. Every picture is hidden from screen readers and replaced by one sentence with the
first and last values. A target is a real <meter>.

Motion: lines draw in once (640 ms), the end dot fades in after, bars rise with a short stagger.
Reduced motion shows the end state. Figures never count up.

Colors default to a dark page: pass a palette to fit another one.
"""

from __future__ import annotations

import html

PALETTE = {
    "text": "#e8e4dc", "muted": "#b9b3a8", "hair": "#3a3b3f", "track": "#34353a",
    "line": "#f5a742", "good": "#7bc85a", "bad": "#e0685a", "neutral": "#8a867e",
}

CSS = """
.sg{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));background:#222326}
.sg>.sc{border-left:1px solid #3a3b3f;padding:4px 22px 6px}
.sg>.sc:first-child{border-left:0;padding-left:0}
@media(max-width:720px){.sg>.sc{border-left:0;border-top:1px solid #3a3b3f;padding:14px 0}.sg>.sc:first-child{border-top:0}}
.sc{display:flex;flex-direction:column;gap:8px;min-width:0}
.sc.card{background:#2b2c30;border:2px solid #44464b;padding:16px}
.sc-l{font-size:13px;text-transform:uppercase;letter-spacing:1px;color:#b9b3a8}
.sc-v{display:flex;align-items:baseline;gap:10px;flex-wrap:wrap}
.sc-n{font-size:34px;font-weight:700;line-height:1;font-variant-numeric:tabular-nums}
.sc.lg .sc-n{font-size:48px}
.sc-u{font-size:16px;color:#b9b3a8;font-weight:600}
.chip{display:inline-flex;align-items:center;gap:4px;font-size:13px;font-weight:700;padding:2px 8px;border-radius:999px;font-variant-numeric:tabular-nums;white-space:nowrap}
.chip .cl{font-weight:400;color:#b9b3a8}
.sc-h{font-size:14px;color:#b9b3a8;margin:0}
.sc-w{font-size:14px;font-weight:600;margin:0}
.sr{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap}
.spark{display:block;width:100%;height:auto;max-height:64px;overflow:visible}
.spark .ln{stroke-dasharray:1000;stroke-dashoffset:1000;animation:scDraw .64s ease-out forwards}
.spark .ar{opacity:0;animation:scFade .64s ease-out forwards}
.spark .dot{opacity:0;animation:scFade .2s ease-out .64s forwards}
.spark .bar{transform-box:fill-box;transform-origin:bottom;transform:scaleY(0);animation:scRise .42s ease-out forwards}
.meter{display:flex;flex-direction:column;gap:5px}
.meter meter{position:absolute;opacity:0;pointer-events:none}
.mt{position:relative;height:8px;border-radius:999px;background:#34353a;overflow:visible}
.mf{position:absolute;left:0;top:0;bottom:0;border-radius:999px;animation:scGrow .64s ease-out}
.mk{position:absolute;top:-3px;bottom:-3px;width:2px;background:#e8e4dc}
.ml{display:flex;justify-content:space-between;font-size:13px;color:#b9b3a8;font-variant-numeric:tabular-nums}
.chart{display:flex;flex-direction:column;gap:10px}
.chart svg{display:block;width:100%;overflow:visible}
.chart .ln{stroke-dasharray:3000;stroke-dashoffset:3000;animation:scDraw .7s ease-out forwards}
.chart .ar{opacity:0;animation:scFade .7s ease-out forwards}
.chart .bar{transform-box:fill-box;transform-origin:bottom;transform:scaleY(0);animation:scRise .42s ease-out forwards}
.chart .bar:hover{opacity:1}
.chart details{font-size:14px;color:#b9b3a8}.chart summary{cursor:pointer}
.chart table{border-collapse:collapse;margin-top:6px}.chart td,.chart th{padding:3px 12px 3px 0;text-align:left;border-bottom:1px solid #3a3b3f}
@keyframes scDraw{to{stroke-dashoffset:0}}@keyframes scFade{to{opacity:1}}
@keyframes scRise{to{transform:scaleY(1)}}@keyframes scGrow{from{clip-path:inset(0 100% 0 0)}to{clip-path:inset(0 0 0 0)}}
@media(prefers-reduced-motion:reduce){.spark .ln,.chart .ln{animation:none;stroke-dashoffset:0}
.spark .ar,.spark .dot,.chart .ar{animation:none;opacity:1}.spark .bar,.chart .bar{animation:none;transform:none}.mf{animation:none}}
"""

_UID = [0]


def _uid(prefix: str) -> str:
    _UID[0] += 1
    return f"{prefix}{_UID[0]}"


def _num(x: float) -> str:
    """A short plain figure for a sentence or a label: 1,234 or 6.1."""
    if x is None:
        return "none"
    if abs(x - round(x)) < 1e-9:
        return f"{int(round(x)):,}"
    return f"{x:,.1f}"


def _clean(values) -> list:
    return [float(v) for v in (values or []) if isinstance(v, (int, float))]


def tone(delta: float | None, good: str = "up", pal: dict | None = None) -> str:
    """Green, red or gray for a signed change, by which direction is good."""
    pal = pal or PALETTE
    if delta is None or good == "neutral" or abs(delta) < 1e-9:
        return pal["neutral"]
    return pal["good"] if (delta > 0) == (good == "up") else pal["bad"]


def delta_chip(delta: float, good: str = "up", label: str = "", fmt: str = "percent", pal: dict | None = None) -> str:
    """A signed change with an arrow and a hidden Up or Down: never color alone."""
    e = html.escape
    color = tone(delta, good, pal)
    arrow, word = ("\u25b2", "Up") if delta > 0 else ("\u25bc", "Down") if delta < 0 else ("\u25c6", "No change")
    if fmt == "percent":
        text = f"{abs(delta) * 100:.0f}%" if abs(delta) < 10 else "over 999%"
    elif fmt == "hours":
        h = abs(delta)
        text = f"{round(h * 60)} min" if h < 1 else f"{h:.1f} h" if h < 48 else f"{h / 24:.1f} days"
    else:
        text = _num(abs(delta))
    extra = f' <span class="cl">{e(label)}</span>' if label else ""
    return (f'<span class="chip" style="color:{color};background:{color}22">'
            f'<span aria-hidden="true">{arrow}</span><span class="sr">{word}</span>{e(text)}{extra}</span>')


def sparkline(values, color: str | None = None, area: bool = True, pal: dict | None = None,
              width: int = 200, height: int = 44) -> str:
    """A line that fades to its baseline, with a haloed dot on the last point. Oldest first."""
    pal = pal or PALETTE
    color = color or pal["line"]
    v = _clean(values)
    if len(v) < 2:
        return ""
    lo, hi = min(v), max(v)
    span = (hi - lo) or 1.0
    pad = 5
    pts = [(pad + i * (width - 2 * pad) / (len(v) - 1), pad + (hi - y) / span * (height - 2 * pad)) for i, y in enumerate(v)]
    path = " ".join(f"{'M' if i == 0 else 'L'}{x:.1f},{y:.1f}" for i, (x, y) in enumerate(pts))
    gid = _uid("g")
    fill = ""
    if area:
        fill = (f'<defs><linearGradient id="{gid}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{color}" stop-opacity=".32"/>'
                f'<stop offset="1" stop-color="{color}" stop-opacity="0"/></linearGradient></defs>'
                f'<path class="ar" d="{path} L{pts[-1][0]:.1f},{height} L{pts[0][0]:.1f},{height} Z" fill="url(#{gid})"/>')
    x, y = pts[-1]
    return (f'<svg class="spark" viewBox="0 0 {width} {height}" aria-hidden="true" focusable="false">{fill}'
            f'<path class="ln" d="{path}" fill="none" stroke="{color}" stroke-width="1.75" stroke-linejoin="round" '
            f'stroke-linecap="round" vector-effect="non-scaling-stroke" pathLength="1000"/>'
            f'<g class="dot"><circle cx="{x:.1f}" cy="{y:.1f}" r="6" fill="{color}" opacity=".25"/>'
            f'<circle cx="{x:.1f}" cy="{y:.1f}" r="3" fill="{color}"/></g></svg>')


def spark_bars(values, color: str | None = None, pal: dict | None = None, width: int = 200, height: int = 44) -> str:
    """One rounded bar per period; the latest in full color, the rest quiet."""
    pal = pal or PALETTE
    color = color or pal["line"]
    v = [float(x) if isinstance(x, (int, float)) else 0.0 for x in (values or [])]
    if not v:
        return ""
    hi = max(v) or 1.0
    gap = 3
    bw = max(2.0, (width - gap * (len(v) - 1)) / len(v))
    out = []
    for i, y in enumerate(v):
        h = max(2.0, y / hi * (height - 2)) if y > 0 else 2.0
        last = i == len(v) - 1
        out.append(f'<rect class="bar" x="{i * (bw + gap):.1f}" y="{height - h:.1f}" width="{bw:.1f}" height="{h:.1f}" '
                   f'rx="{min(4, bw / 2):.1f}" fill="{color}" opacity="{1 if last else (0.38 if y > 0 else 0.18)}" '
                   f'style="animation-delay:{i * 40}ms"/>')
    return (f'<svg class="spark" viewBox="0 0 {width} {height}" aria-hidden="true" focusable="false">'
            + "".join(out) + "</svg>")


def _trend_sentence(label: str, values, unit: str = "") -> str:
    v = _clean(values)
    if len(v) < 2:
        return ""
    u = f" {unit}" if unit else ""
    return f"{label}: {_num(v[0])}{u} at the start of the trend, {_num(v[-1])}{u} now."


def meter(value: float, target: float, good: str = "up", label: str = "", shown: str = "", target_shown: str = "",
          pal: dict | None = None) -> str:
    """Progress toward a goal or a limit. Past it, the target becomes a tick and the fill turns green or red."""
    e = html.escape
    pal = pal or PALETTE
    if not target:
        return ""
    share = value / target
    over = share > 1
    if over:
        color = pal["good"] if good == "up" else pal["bad"]
        fill, tick = 100.0, 100 / share
    else:
        color = pal["line"] if good != "down" or share < 0.9 else pal["bad"]
        fill, tick = share * 100, None
    words = f"{round(share * 100)}% of {target_shown or _num(target)}" + (f" {label}" if label else "")
    tick_html = f'<span class="mk" style="left:calc({tick:.1f}% - 1px)"></span>' if tick is not None else ""
    return (f'<div class="meter"><meter min="0" max="{target}" value="{min(value, target)}" aria-label="{e(words)}"></meter>'
            f'<div class="mt" aria-hidden="true"><span class="mf" style="width:{fill:.1f}%;background:{color}"></span>{tick_html}</div>'
            f'<div class="ml" aria-hidden="true"><span>{e(shown or _num(value))}</span><span>{e(label + ": " if label else "")}{e(target_shown or _num(target))}</span></div></div>')


def stat_card(label: str, value: str, unit: str = "", delta: float | None = None, delta_label: str = "",
              good: str = "up", trend=None, trend_style: str = "line", trend_unit: str = "", hint: str = "",
              why: str = "", target: dict | None = None, size: str = "default", variant: str = "plain",
              delta_format: str = "percent", pal: dict | None = None) -> str:
    """One figure. value is already formatted; trend is oldest first; target is
    {"value": number now, "target": goal or limit, "label": ..., "shown": ..., "target_shown": ...}."""
    e = html.escape
    pal = pal or PALETTE
    chip = delta_chip(delta, good, delta_label, delta_format, pal=pal) if delta is not None else ""
    pic = ""
    if trend:
        pic = spark_bars(trend, pal=pal) if trend_style == "bars" else sparkline(trend, color=pal["line"], pal=pal)
        pic += f'<span class="sr">{e(_trend_sentence(label, trend, trend_unit))}</span>' if pic else ""
    goal = meter(target["value"], target["target"], good, target.get("label", ""), target.get("shown", ""),
                 target.get("target_shown", ""), pal) if target and target.get("target") else ""
    classes = "sc" + (" card" if variant == "card" else "") + (" lg" if size == "lg" else "")
    return (f'<div class="{classes}"><span class="sc-l">{e(label)}</span>'
            f'<div class="sc-v"><span class="sc-n">{e(str(value))}</span>'
            + (f'<span class="sc-u">{e(unit)}</span>' if unit else "") + chip + "</div>"
            + pic + goal
            + (f'<p class="sc-h">{e(hint)}</p>' if hint else "")
            + (f'<p class="sc-w" style="color:{pal["good"]}">{e(why)}</p>' if why else "") + "</div>")


def stat_group(cards: list) -> str:
    """Stats side by side, split by hairlines."""
    return '<div class="sg">' + "".join(cards) + "</div>"


def _monotone(pts) -> str:
    """A smooth path through the points that never overshoots them (Fritsch-Carlson)."""
    n = len(pts)
    if n < 3:
        return " ".join(f"{'M' if i == 0 else 'L'}{x:.1f},{y:.1f}" for i, (x, y) in enumerate(pts))
    dx = [pts[i + 1][0] - pts[i][0] for i in range(n - 1)]
    sl = [(pts[i + 1][1] - pts[i][1]) / dx[i] if dx[i] else 0.0 for i in range(n - 1)]
    m = [sl[0]] + [0.0 if sl[i - 1] * sl[i] <= 0 else (sl[i - 1] + sl[i]) / 2 for i in range(1, n - 1)] + [sl[-1]]
    for i in range(n - 1):
        if sl[i] == 0:
            m[i] = m[i + 1] = 0.0
            continue
        a, b = m[i] / sl[i], m[i + 1] / sl[i]
        s = a * a + b * b
        if s > 9:
            t = 3 / s ** 0.5
            m[i], m[i + 1] = t * a * sl[i], t * b * sl[i]
    d = f"M{pts[0][0]:.1f},{pts[0][1]:.1f}"
    for i in range(n - 1):
        (x0, y0), (x1, y1) = pts[i], pts[i + 1]
        h = dx[i] / 3
        d += f" C{x0 + h:.1f},{y0 + m[i] * h:.1f} {x1 - h:.1f},{y1 - m[i + 1] * h:.1f} {x1:.1f},{y1:.1f}"
    return d


def chart(labels: list, values: list, kind: str = "area", title: str = "", headline: str = "",
          delta: float | None = None, delta_label: str = "", good: str = "up", unit: str = "",
          height: int = 200, width: int = 460, pal: dict | None = None) -> str:
    """A line, area or bar chart with a headline, a direct end label, and its data as a table."""
    e = html.escape
    pal = pal or PALETTE
    color = pal["line"]
    v = [float(x) if isinstance(x, (int, float)) else 0.0 for x in values]
    if not v:
        return '<p class="sc-h">No data yet.</p>'
    W, H, left, bottom, top = width, height, 40, 22, 12
    hi = max(v) or 1.0
    lo = 0.0
    # round tick steps (1, 2 or 5 times a power of ten), so the axis reads 0, 400, 800
    raw = hi / 3
    mag = 10 ** len(str(int(raw))) / 10 if raw >= 1 else 1
    stepv = next(m * mag for m in (1, 2, 5, 10) if m * mag >= raw)
    hi = stepv * 3 if stepv * 3 >= max(v) else stepv * 4
    ticks = [stepv * k for k in range(int(round(hi / stepv)) + 1)]
    plot_w, plot_h = W - left - 40, H - bottom - top

    def ypos(y):
        return top + (hi - y) / ((hi - lo) or 1) * plot_h

    grid = "".join(f'<line x1="{left}" x2="{left + plot_w}" y1="{ypos(t):.1f}" y2="{ypos(t):.1f}" stroke="{pal["hair"]}" stroke-width="1"/>'
                   f'<text x="{left - 8}" y="{ypos(t) + 4:.1f}" text-anchor="end" font-size="11" fill="{pal["muted"]}">{e(_num(t))}</text>'
                   for t in ticks)
    step = max(1, len(labels) // 7)
    marks = ""
    if kind == "bars":
        gap = 6
        bw = (plot_w - gap * (len(v) - 1)) / len(v)
        xs = [left + i * (bw + gap) + bw / 2 for i in range(len(v))]
        for i, y in enumerate(v):
            h = max(2.0, (y - lo) / ((hi - lo) or 1) * plot_h)
            marks += (f'<rect class="bar" x="{left + i * (bw + gap):.1f}" y="{top + plot_h - h:.1f}" width="{bw:.1f}" height="{h:.1f}" '
                      f'rx="{min(4, bw / 2):.1f}" fill="{color}" opacity="{1 if i == len(v) - 1 else 0.62}" style="animation-delay:{i * 30}ms">'
                      f'<title>{e(str(labels[i]))}: {e(_num(y))}{(" " + e(unit)) if unit else ""}</title></rect>')
    else:
        xs = [left + (i * plot_w / (len(v) - 1) if len(v) > 1 else plot_w / 2) for i in range(len(v))]
        pts = [(x, ypos(y)) for x, y in zip(xs, v)]
        path = _monotone(pts)
        if kind == "area":
            gid = _uid("c")
            marks += (f'<defs><linearGradient id="{gid}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{color}" stop-opacity=".35"/>'
                      f'<stop offset="1" stop-color="{color}" stop-opacity="0"/></linearGradient></defs>'
                      f'<path class="ar" d="{path} L{pts[-1][0]:.1f},{top + plot_h} L{pts[0][0]:.1f},{top + plot_h} Z" fill="url(#{gid})"/>')
        marks += (f'<path class="ln" d="{path}" fill="none" stroke="{color}" stroke-width="1.75" stroke-linecap="round" '
                  f'stroke-linejoin="round" pathLength="3000"/>')
        x, y = pts[-1]
        marks += (f'<circle cx="{x:.1f}" cy="{y:.1f}" r="6" fill="{color}" opacity=".25"/><circle cx="{x:.1f}" cy="{y:.1f}" r="3" fill="{color}"/>'
                  f'<text x="{x + 9:.1f}" y="{y + 4:.1f}" font-size="12" font-weight="700" fill="{pal["text"]}">{e(_num(v[-1]))}</text>')
        marks += "".join(f'<circle cx="{px:.1f}" cy="{ypos(py):.1f}" r="9" fill="transparent"><title>{e(str(lab))}: {e(_num(py))}'
                         f'{(" " + e(unit)) if unit else ""}</title></circle>' for px, py, lab in zip(xs, v, labels))
    axis = "".join(f'<text x="{xs[i]:.1f}" y="{H - 4}" text-anchor="middle" font-size="11" fill="{pal["muted"]}">{e(str(labels[i]))}</text>'
                   for i in range(len(labels)) if i % step == 0 or i == len(labels) - 1)
    sentence = (f"{title or 'Chart'}: from {_num(v[0])} on {labels[0]} to {_num(v[-1])} on {labels[-1]}, "
                f"highest {_num(max(v))}.")
    head = ""
    if headline:
        head = (f'<div class="sc-v"><span class="sc-n">{e(headline)}</span>' + (f'<span class="sc-u">{e(unit)}</span>' if unit else "")
                + (delta_chip(delta, good, delta_label, pal=pal) if delta is not None else "") + "</div>")
    rows = "".join(f"<tr><td>{e(str(lab))}</td><td>{e(_num(y))}</td></tr>" for lab, y in zip(labels, v))
    return (f'<figure class="chart" style="margin:0">{head}'
            f'<svg viewBox="0 0 {W} {H}" role="img" aria-label="{e(sentence)}" height="{H}">{grid}{marks}{axis}</svg>'
            f'<details><summary>Show the data</summary><table><tr><th>Day</th><th>{e(unit or "Value")}</th></tr>{rows}</table></details></figure>')


# ------------------------------------------------------------------ spend: stacks, splits, flows

SERIES = ["#5B8FD8", "#E0A24A", "#3FA58A", "#C9609A", "#E07A4A", "#9A7AD0"]   # blue, amber, teal, magenta, orange, violet

SPEND_CSS = """
.legend{display:flex;flex-wrap:wrap;gap:6px 18px;font-size:14px;color:#b9b3a8;margin:0;padding:0;list-style:none}
.legend li{display:flex;align-items:center;gap:6px}.legend i{width:10px;height:10px;border-radius:50%;display:inline-block}
.legend b{color:#e8e4dc;font-weight:700;font-variant-numeric:tabular-nums}
.split{display:flex;gap:3px;height:34px;align-items:stretch}.split span{border-radius:6px;min-width:3px}
.split .rest{background:repeating-linear-gradient(135deg,#2b2c30 0 6px,#34353a 6px 9px);border-radius:6px}
.mtable{width:100%;border-collapse:collapse;font-variant-numeric:tabular-nums}
.mtable th{font-size:13px;color:#b9b3a8;text-align:left;font-weight:600;padding:8px 10px;border-bottom:1px solid #3a3b3f}
.mtable td{padding:10px;border-bottom:1px solid #303135;font-size:15px}.mtable td.n,.mtable th.n{text-align:right}
.mtable .bar{display:inline-block;width:80px;height:6px;background:#34353a;border-radius:99px;vertical-align:middle;margin-right:10px;overflow:hidden}
.mtable .bar span{display:block;height:100%;border-radius:99px}
.sankey text{font-size:13px;fill:#e8e4dc}.sankey .q{fill:#b9b3a8}.sankey path{opacity:.42}.sankey path:hover{opacity:.75}
"""


def legend(items, pal: dict | None = None) -> str:
    """[(name, color, value text or "")] as one row of dots."""
    e = html.escape
    return '<ul class="legend">' + "".join(
        f'<li><i style="background:{c}"></i>{e(n)}' + (f' <b>{e(v)}</b>' if v else "") + "</li>" for n, c, v in items) + "</ul>"


def stacked_bars(labels: list, series: list, title: str = "", unit: str = "", budget: float | None = None,
                 budget_label: str = "", money: bool = False, height: int = 300, width: int = 1200,
                 pal: dict | None = None) -> str:
    """Bars of several parts, one a period, the parts in order from the base. series: [{name, color, values}].
    budget: a dashed line with its label. Each bar has its total as a tooltip, and the data is a table."""
    e = html.escape
    pal = pal or PALETTE
    n = len(labels)
    if not n or not series:
        return '<p class="sc-h">No data yet.</p>'
    tots = [sum((s["values"][i] or 0) for s in series) for i in range(n)]
    hi = max(tots + ([budget] if budget else []) + [1e-9])
    raw = hi / 3
    mag = 10 ** (len(str(int(raw))) - 1) if raw >= 1 else (0.1 if raw >= 0.1 else 0.01)
    stepv = next(m * mag for m in (1, 2, 2.5, 5, 10) if m * mag >= raw)
    top_v = stepv * 3 if stepv * 3 >= hi else stepv * 4
    W, H, left, bottom, top = width, height, 48, 22, 10
    pw, ph = W - left - 8, H - bottom - top
    fmt = (lambda v: "$0" if v == 0 else "$" + (f"{v:,.2f}" if v < 10 else f"{v:,.0f}")) if money else (lambda v: compact(v))
    yof = lambda v: top + (top_v - v) / top_v * ph
    grid = "".join(f'<line x1="{left}" x2="{left + pw}" y1="{yof(t):.1f}" y2="{yof(t):.1f}" stroke="{pal["hair"]}" stroke-dasharray="2 4"/>'
                   f'<text x="{left - 8}" y="{yof(t) + 4:.1f}" text-anchor="end" font-size="11" fill="{pal["muted"]}">{e(fmt(t))}</text>'
                   for t in [stepv * k for k in range(int(round(top_v / stepv)) + 1)])
    gap = max(4, pw / n * 0.28)
    bw = (pw - gap * (n - 1)) / n
    bars = ""
    for i in range(n):
        x, base = left + i * (bw + gap), 0.0
        parts = ""
        for s in series:
            v = s["values"][i] or 0
            if v <= 0:
                continue
            y0, y1 = yof(base + v), yof(base)
            parts += f'<rect x="{x:.1f}" y="{y0:.1f}" width="{bw:.1f}" height="{max(1.5, y1 - y0 - 1.5):.1f}" rx="{min(4, bw / 2):.1f}" fill="{s["color"]}"/>'
            base += v
        bars += (f'<g class="bar" style="animation-delay:{i * 30}ms"><title>{e(str(labels[i]))}: {e(fmt(tots[i]))}{(" " + e(unit)) if unit else ""}</title>'
                 + (parts or f'<rect x="{x:.1f}" y="{top + ph - 2:.1f}" width="{bw:.1f}" height="2" rx="1" fill="{pal["hair"]}"/>') + "</g>")
    line = ""
    if budget:
        y = yof(budget)
        line = (f'<line x1="{left}" x2="{left + pw}" y1="{y:.1f}" y2="{y:.1f}" stroke="{pal["text"]}" stroke-dasharray="6 5" opacity=".7"/>'
                f'<rect x="{left + 6}" y="{y - 11:.1f}" width="{len(budget_label) * 6.6 + 18:.0f}" height="22" rx="11" fill="#17181a" stroke="{pal["hair"]}"/>'
                f'<text x="{left + 15}" y="{y + 4:.1f}" font-size="12" fill="{pal["text"]}">{e(budget_label)}</text>')
    step = max(1, n // 8)
    axis = "".join(f'<text x="{left + i * (bw + gap) + bw / 2:.1f}" y="{H - 4}" text-anchor="middle" font-size="11" fill="{pal["muted"]}">{e(str(labels[i]))}</text>'
                   for i in range(n) if i % step == 0 or i == n - 1)
    head = "".join(f"<th>{e(s['name'])}</th>" for s in series)
    rows = "".join(f"<tr><td>{e(str(labels[i]))}</td>" + "".join(f"<td>{e(fmt(s['values'][i] or 0))}</td>" for s in series) + f"<td>{e(fmt(tots[i]))}</td></tr>" for i in range(n))
    peak = max(range(n), key=lambda i: tots[i])
    sentence = f"{title or 'Bars'}: {labels[0]} to {labels[-1]}, highest {fmt(tots[peak])} on {labels[peak]}."
    return (f'<figure class="chart" style="margin:0"><svg viewBox="0 0 {W} {H}" role="img" aria-label="{e(sentence)}">{grid}{line}{bars}{axis}</svg>'
            f'<details><summary>Show the data</summary><table><tr><th>Day</th>{head}<th>Total</th></tr>{rows}</table></details></figure>')


def compact(v: float) -> str:
    """1,234 as 1.2K, 5,100,000 as 5.1M."""
    a = abs(v)
    if a >= 1e9:
        return f"{v / 1e9:.1f}B"
    if a >= 1e6:
        return f"{v / 1e6:.1f}M"
    if a >= 1e3:
        return f"{v / 1e3:.1f}K"
    return _num(v)


def split_bar(parts: list, total: float | None = None, says: str = "") -> str:
    """One bar cut into its parts, [(name, color, value)], with the rest of a total hatched."""
    e = html.escape
    whole = total or sum(v for _, _, v in parts) or 1
    cells = "".join(f'<span title="{e(n)}: {e(compact(v))}" style="flex:{v / whole:.4f} 1 0;background:{c}"></span>' for n, c, v in parts if v > 0)
    rest = whole - sum(v for _, _, v in parts)
    if total and rest > 0:
        cells += f'<span class="rest" style="flex:{rest / whole:.4f} 1 0"></span>'
    return f'<div class="split" role="img" aria-label="{e(says)}">{cells}</div>'


def model_table(rows: list, pal: dict | None = None) -> str:
    """rows: {name, color, usd, share, change (or None for new), runs}. Spend going up is red."""
    e = html.escape
    body = ""
    for r in rows:
        ch = r.get("change")
        chip = ('<span class="chip" style="color:#8CC8F0;background:#8CC8F022">New</span>' if ch is None
                else delta_chip(ch, "down", "", pal=pal))
        body += (f'<tr><td><i style="display:inline-block;width:10px;height:10px;border-radius:50%;background:{r["color"]};margin-right:10px"></i>{e(r["name"])}</td>'
                 f'<td class="n"><b>${r["usd"]:,.2f}</b></td><td class="n"><span class="bar"><span style="width:{r["share"] * 100:.0f}%;background:{r["color"]}"></span></span>{r["share"] * 100:.1f}%</td>'
                 f'<td class="n">{chip}</td><td class="n">{r["runs"]:,}</td></tr>')
    return ('<div class="scroll"><table class="mtable"><tr><th>Model</th><th class="n">Spend</th><th class="n">Share</th>'
            f'<th class="n">Change</th><th class="n">Runs</th></tr>{body}</table></div>')


def sankey(columns: list, links: list, colors: dict, width: int = 720, height: int = 300, pal: dict | None = None) -> str:
    """Flows through 2 or 3 columns of nodes. columns: [(title, [node names])]; links: [(from, to, value)].
    A node is as tall as the flow through it; each band takes the color of where it starts."""
    e = html.escape
    pal = pal or PALETTE
    size = {}
    for a, b, v in links:
        size.setdefault(a, [0, 0]); size.setdefault(b, [0, 0])
        size[a][1] += v; size[b][0] += v
    node_v = {k: max(i, o) for k, (i, o) in size.items()}
    gap, nw, top, left_pad, right_pad = 12, 10, 28, 130, 150
    cols = len(columns)
    xs = [left_pad + k * (width - left_pad - right_pad - nw) / max(1, cols - 1) for k in range(cols)]
    scale = min((height - top - gap * (len(c[1]) - 1)) / max(1, sum(node_v.get(n, 0) for n in c[1])) for c in columns)
    pos = {}
    for k, (_, names) in enumerate(columns):
        y = top
        for n in names:
            h = max(6.0, node_v.get(n, 0) * scale)
            pos[n] = [xs[k], y, h, y, y]   # x, y, height, next out y, next in y
            y += h + gap
    bands = ""
    for a, b, v in sorted(links, key=lambda l: (pos[l[0]][1], pos[l[1]][1])):
        h = v * scale
        xa, ya = pos[a][0] + nw, pos[a][3]
        xb, yb = pos[b][0], pos[b][4]
        pos[a][3] += h; pos[b][4] += h
        mx = (xa + xb) / 2
        bands += (f'<path d="M{xa:.1f},{ya:.1f} C{mx:.1f},{ya:.1f} {mx:.1f},{yb:.1f} {xb:.1f},{yb:.1f} L{xb:.1f},{yb + h:.1f} '
                  f'C{mx:.1f},{yb + h:.1f} {mx:.1f},{ya + h:.1f} {xa:.1f},{ya + h:.1f} Z" fill="{colors.get(a, pal["line"])}"><title>{e(a)} to {e(b)}: {v:,}</title></path>')
    nodes, heads = "", ""
    for k, (title, names) in enumerate(columns):
        anchor = "end" if k == 0 else "start"
        tx = (lambda x: x - 10) if k == 0 else (lambda x: x + nw + 10)
        heads += f'<text class="q" x="{xs[k] + nw / 2:.1f}" y="12" text-anchor="middle" font-size="12" letter-spacing="1">{e(title.upper())}</text>'
        for n in names:
            x, y, h = pos[n][0], pos[n][1], pos[n][2]
            nodes += (f'<rect x="{x:.1f}" y="{y:.1f}" width="{nw}" height="{max(2, h):.1f}" rx="3" fill="{colors.get(n, pal["line"])}"/>'
                      f'<text x="{tx(x):.1f}" y="{y + max(2, h) / 2 + 4:.1f}" text-anchor="{anchor}"><tspan font-weight="700">{e(n)}</tspan>'
                      f'<tspan class="q" dx="6">{node_v.get(n, 0):,}</tspan></text>')
    says = "Flows: " + "; ".join(f"{a} to {b}, {v:,}" for a, b, v in links[:12])
    height = max([height] + [p[1] + p[2] + 8 for p in pos.values()])   # small nodes keep a size of their own
    return f'<svg class="sankey" viewBox="0 0 {width} {height:.0f}" role="img" aria-label="{e(says)}">{heads}{bands}{nodes}</svg>'


# ------------------------------------------------------------------ uptime: a strip of days

STATUS = {"ok": ("#4CAF6A", "Operational"), "degraded": ("#E0A24A", "Degraded"), "down": ("#E0685A", "Outage"), "none": ("#34353a", "No runs")}

UPTIME_CSS = """
.strip{display:flex;gap:3px;align-items:stretch;height:40px}.strip span{flex:1 1 0;border-radius:3px;min-width:2px}
.strip.sm{height:26px;gap:2px}
.uprow{display:grid;grid-template-columns:minmax(120px,200px) 1fr 80px;gap:16px;align-items:center;padding:12px 0;border-top:1px solid #303135}
.uprow b{font-variant-numeric:tabular-nums;text-align:right}
.incident{display:grid;grid-template-columns:110px 70px 1fr;gap:14px;align-items:baseline;padding:7px 0;font-size:15px}
@media(max-width:720px){.uprow{grid-template-columns:1fr 70px}.uprow .strip{grid-column:1 / -1;order:3}.incident{grid-template-columns:100px 1fr}.incident .muted{display:none}}
"""


def status_chip(status: str) -> str:
    c, word = STATUS.get(status, STATUS["none"])
    return f'<span class="chip" style="color:{c};background:{c}22"><span aria-hidden="true">\u25cf</span>{html.escape(word)}</span>'


def strip(days: list, small: bool = False) -> str:
    """One bar a day, oldest first: [{label, status, note}]. Each bar says its day and state as a tooltip."""
    e = html.escape
    bars = "".join(f'<span style="background:{STATUS.get(d["status"], STATUS["none"])[0]}" title="{e(d["label"])}: {e(STATUS.get(d["status"], STATUS["none"])[1])}'
                   + (f' ({e(d["note"])})' if d.get("note") else "") + '"></span>' for d in days)
    bad = [d for d in days if d["status"] in ("degraded", "down")]
    says = f"{len(days)} days, " + (", ".join(f'{d["label"]} {STATUS[d["status"]][1].lower()}' for d in bad[-6:]) if bad else "all operational or quiet")
    return f'<div class="strip{" sm" if small else ""}" role="img" aria-label="{e(says)}">{bars}</div>'
