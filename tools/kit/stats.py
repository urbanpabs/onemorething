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
