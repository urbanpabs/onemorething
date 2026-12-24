"""Watching the agents work: a log tail, a guardrail log, the trace of one change, and the factory as a
state machine. Data from the run log and GitHub (as factory.py loads it); pages as static HTML with a
little plain JavaScript for the filters. Standard library only.

Run-log lines these read, besides the ones factory.py names:
    {"at": ..., "job": "news", "ok": true, "level": "warn", "did": "wago.tools blocked; checked the mirror"}
    {"at": ..., "job": "hourly", "kind": "guardrail", "action": "blocked", "rule": "hold label",
     "stage": "input", "ref": "#91", "what": "skipped #91: it has the hold label", "why": "..."}
action is blocked, modified or flagged. stage is input, output, merge or release. Never write a
secret or a private fact into what: name the kind of thing ("a card number"), not the thing.
"""

from __future__ import annotations

import html
import json
from datetime import datetime, timezone

from . import stats

LEVELS = ["debug", "info", "warn", "error"]
LEVEL_INK = {"debug": "#8a867e", "info": "#b9b3a8", "warn": "#E0A24A", "error": "#E0685A"}
ACTION_INK = {"blocked": "#E0685A", "modified": "#5B8FD8", "flagged": "#E0A24A"}


def _t(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00")) if s else None


def _ago(t: datetime, now: datetime) -> str:
    m = max(0, (now - t).total_seconds() / 60)
    return f"{round(m)} min ago" if m < 60 else f"{round(m / 60)} h ago" if m < 48 * 60 else f"{round(m / 1440)} days ago"


# ------------------------------------------------------------------------------------ log tail

def level_of(o: dict) -> str:
    """error: a run that failed or a P1; warn: a run with level warn, an incident, a toil question or a
    guardrail that blocked; debug: an hourly run that found nothing; else info."""
    if o.get("level") in LEVELS:
        return o["level"]
    if o.get("ok") is False or (o.get("kind") == "incident" and str(o.get("level", "")).upper() == "P1"):
        return "error"
    if o.get("kind") in ("incident", "toil") or (o.get("kind") == "guardrail" and o.get("action") == "blocked"):
        return "warn"
    if str(o.get("did", "")).strip().lower() in ("nothing new", "nothing to do"):
        return "debug"
    return "info"


def message_of(o: dict) -> tuple[str, str]:
    """The words of a line, and its extra fields as key=value."""
    k = o.get("kind")
    words = {"toil": o.get("q"), "incident": o.get("title"), "experiment": o.get("saw") or o.get("change"),
             "caught": o.get("rule"), "guardrail": o.get("what") or o.get("rule")}.get(k) or o.get("did") or k or ""
    extra = []
    for key in ("minutes", "ref", "action", "stage", "level", "state", "model"):
        if key in o and key != "level" or (key == "level" and k == "incident"):
            if key in o:
                extra.append(f"{key}={o[key]}")
    t = o.get("tokens")
    if isinstance(t, dict):
        extra.append(f"tokens={sum(v for v in t.values() if isinstance(v, (int, float))):,}")
    return str(words), " ".join(extra)


def log_tail(log: list, n: int = 200) -> dict:
    lines = sorted((o for o in log if o.get("at")), key=lambda o: o["at"])[-n:]
    rows = [dict(at=o["at"], level=level_of(o), source=(o.get("job", "?") + (":" + o["kind"] if o.get("kind") else "")),
                 text=message_of(o)[0], extra=message_of(o)[1]) for o in lines]
    return {"rows": rows, "counts": {lv: sum(1 for r in rows if r["level"] == lv) for lv in LEVELS}}


def render_log_tail(t: dict) -> str:
    e = html.escape
    chips = "".join(f'<button class="lv on" data-lv="{lv}" aria-pressed="true"><i style="background:{LEVEL_INK[lv]}"></i>{lv.title()} <span>{t["counts"][lv]}</span></button>'
                    for lv in LEVELS)
    rows = "".join(f'<tr class="lg {r["level"]}" data-lv="{r["level"]}"><td class="mono">{e(r["at"][5:10])} {e(r["at"][11:19])}</td>'
                   f'<td><i class="dot" style="background:{LEVEL_INK[r["level"]]}" title="{r["level"]}"></i></td><td class="mono src">{e(r["source"])}</td>'
                   f'<td class="mono">{e(r["text"])} <span class="kv">{e(r["extra"])}</span></td></tr>' for r in reversed(t["rows"]))
    return ('<section class="panel" id="logtail"><div class="bar"><h2>Logs <span class="live">● From the run log</span></h2>'
            '<input type="search" placeholder="Search logs" aria-label="Search logs" class="find"></div>'
            f'<div class="chips">{chips}</div><div class="tail"><table class="tbl logs">{rows}</table></div>'
            '<p class="muted">Newest first. Rebuilt with the page: daily, on each release, and when run by hand.</p></section>')


# ------------------------------------------------------------------------------------ guardrails

def guardrails(log: list, now: datetime) -> dict:
    """Guardrail lines, and the older caught lines as flagged ones."""
    rows = []
    for o in log:
        if o.get("kind") == "guardrail":
            rows.append({"action": o.get("action", "flagged"), "rule": o.get("rule", ""), "stage": o.get("stage", ""), "ref": str(o.get("ref", "")),
                         "what": o.get("what", ""), "why": o.get("why", ""), "job": o.get("job", ""), "at": o["at"], "override": o.get("override", "")})
        elif o.get("kind") == "caught" and o.get("rule"):
            rows.append({"action": "flagged", "rule": o["rule"], "stage": o.get("stage", ""), "ref": str(o.get("ref", "")),
                         "what": o.get("what", "a rule caught something"), "why": "", "job": o.get("job", ""), "at": o["at"], "override": ""})
    rows.sort(key=lambda r: r["at"], reverse=True)
    for r in rows:
        r["ago"] = _ago(_t(r["at"]), now)
    return {"rows": rows[:40], "counts": {a: sum(1 for r in rows if r["action"] == a) for a in ACTION_INK}, "total": len(rows)}


def render_guardrails(g: dict) -> str:
    e = html.escape
    tabs = f'<button class="gt on" data-a="all">All <span>{g["total"]}</span></button>' + "".join(
        f'<button class="gt" data-a="{a}">{a.title()} <span>{g["counts"][a]}</span></button>' for a in ACTION_INK)
    if not g["rows"]:
        body = ('<p class="muted">No guardrail lines yet. From now on the jobs log one each time a rule blocks, changes or flags '
                'something: a held issue skipped, a stranger\'s text kept as data, a red check that stopped a merge.</p>')
    else:
        body = "".join(
            f'<article class="gr" data-a="{e(r["action"])}"><div class="gh"><span style="color:{ACTION_INK.get(r["action"], "#b9b3a8")};font-weight:700">'
            f'{e(r["action"].title())}</span> <strong>{e(r["rule"])}</strong>' + (f' <span class="pill">{e(r["stage"].title())}</span>' if r["stage"] else "")
            + f'<span class="when mono">{e(r["ref"] or r["job"])} · {e(r["ago"])}</span></div>'
            f'<blockquote>{e(r["what"])}</blockquote>' + (f'<p class="muted">{e(r["why"])}</p>' if r["why"] else "")
            + (f'<p class="muted"><strong>Overridden:</strong> {e(r["override"])}</p>' if r["override"] else "") + "</article>" for r in g["rows"])
    return (f'<section class="panel" id="guards"><div class="bar"><h2>Guardrails <span class="muted">{g["total"]}</span></h2>'
            f'<div class="tabs2">{tabs}</div></div>{body}</section>')


# ------------------------------------------------------------------------------------ trace of one change

STEP_KIND = {"Waiting to be picked up": "Queue", "Built, with tests": "Agent build", "Checks": "CI",
             "Merged": "Merge", "Waiting for the release": "Human gate"}


def render_trace(journeys: list, dur) -> str:
    """The latest change as a tree: the issue, then each step with its time. The slowest is marked, and a
    step still waiting is Now."""
    e = html.escape
    if not journeys:
        return ""
    j = journeys[0]
    steps = j["steps"]
    hs = [s["h"] for s in steps if s["h"] is not None]
    slow = max(range(len(steps)), key=lambda i: steps[i]["h"] or 0) if hs else None
    now_i = next((i for i, s in enumerate(steps) if s["h"] is None), None)
    nodes = ""
    for i, s in enumerate(steps):
        cls = "node now" if i == now_i else "node slow" if i == slow else "node"
        nodes += (f'<div class="{cls}">' + ('<span class="tag">Now</span>' if i == now_i else "")
                  + f'<strong>{e(s["step"])}</strong><span class="muted">{e(STEP_KIND.get(s["step"], "Step"))} · '
                  + (e(dur(s["h"])) if s["h"] is not None else "waiting") + ("</span><span class=\"slowtag\">slowest</span>" if i == slow and i != now_i else "</span>") + "</div>")
    total = dur(j["total_h"]) if j.get("total_h") else "not released yet"
    return (f'<section class="panel"><div class="bar"><h2>Trace: #{j["number"]} <span class="muted">{len(steps)} steps</span></h2></div>'
            f'<div class="trace"><div class="node root"><strong>#{j["number"]} {e(j["title"][:70])}</strong><span class="muted">Change · {e(total)}</span></div>'
            f'<div class="kids">{nodes}</div></div></section>')


# ------------------------------------------------------------------------------------ the factory as a state machine

STATES = ["Idea", "Hold", "Approved", "Claimed", "In review", "Merged", "Released"]
EDGES = [("Idea", "Approved", "owner says yes"), ("Hold", "Approved", "hold lifted"), ("Approved", "Claimed", "hourly job"),
         ("Claimed", "In review", "pull request"), ("In review", "Merged", "checks green"), ("Merged", "Released", "ship it")]


def state_machine(data: dict, s: dict, claims: dict, releases: list, now: datetime) -> dict:
    """Where each open or recent issue stands, and one to show in full: the newest that is still moving."""
    issues = [i for i in data["issues"] if "pull_request" not in i]
    pulls = data["pulls"]
    owners = {o.lower() for o in s.get("owners", [])}
    idea, hold = {x.lower() for x in s.get("idea_labels", ["idea"])}, {x.lower() for x in s.get("hold_labels", ["hold"])}
    log_label = (s.get("log_label") or "").lower()
    items = []
    for i in issues:
        labels = {l["name"].lower() for l in i.get("labels", [])}
        if log_label and log_label in labels:
            continue
        n = i["number"]
        pr = next((p for p in pulls if f"#{n}" in f"{p.get('title') or ''} {p.get('body') or ''}"), None)
        merged = pr and pr.get("merged_at")
        released = merged and any(r >= _t(pr["merged_at"]) for r in releases)
        if released:
            st = "Released"
        elif merged:
            st = "Merged"
        elif pr and pr.get("state") == "open":
            st = "In review"
        elif i.get("state") == "closed":
            continue
        elif labels & hold:
            st = "Hold"
        elif n in claims:
            st = "Claimed"
        elif labels & idea or (i.get("user") or {}).get("login", "").lower() not in owners:
            st = "Idea"
        else:
            st = "Approved"
        path = ["Approved" if st != "Idea" and st != "Hold" else st]
        for x in STATES[3:]:
            if STATES.index(x) <= STATES.index(st):
                path.append(x)
        items.append({"number": n, "title": i.get("title", ""), "state": st, "updated": i.get("updated_at") or i.get("created_at"),
                      "fields": {"number": n, "state": st, "labels": sorted(labels), "opened": i.get("created_at"),
                                 "claimed": claims[n].isoformat() if n in claims else None,
                                 "pull_request": pr["number"] if pr else None, "merged": pr.get("merged_at") if pr else None},
                      "path": path})
    recent = [x for x in items if x["state"] == "Released"]
    recent.sort(key=lambda x: x["updated"] or "", reverse=True)
    live = [x for x in items if x["state"] != "Released"] + recent[:12]
    counts = {st: sum(1 for x in live if x["state"] == st) for st in STATES}
    focus = next((x for x in sorted(live, key=lambda x: x["updated"] or "", reverse=True) if x["state"] not in ("Released",)), recent[0] if recent else None)
    return {"counts": counts, "items": live[:40], "focus": focus}


def render_state_machine(m: dict) -> str:
    e = html.escape
    if not m.get("items"):
        return ""
    f = m["focus"]
    boxes = ""
    for st in STATES:
        on = f and st == f["state"]
        boxes += (f'<div class="st{" on" if on else ""}" data-st="{e(st)}">' + ('<span class="tag">Now</span>' if on else "")
                  + f'<strong>{e(st)}</strong><span class="muted">{m["counts"][st]} issue{"" if m["counts"][st] == 1 else "s"}</span></div>')
    edges = "".join(f'<li><span class="mono">{e(a)} → {e(b)}</span> <span class="muted">{e(w)}</span></li>' for a, b, w in EDGES)
    opts = "".join(f'<option value="{x["number"]}"{" selected" if f and x["number"] == f["number"] else ""}>#{x["number"]} {e(x["title"][:60])} ({e(x["state"])})</option>'
                   for x in m["items"])
    data = json.dumps({str(x["number"]): {"state": x["state"], "path": x["path"], "fields": x["fields"]} for x in m["items"]})
    data = data.replace("</", "<" + "\\/")
    return ('<section class="panel" id="states"><div class="bar"><h2>The factory as a state machine</h2>'
            f'<select class="pick" aria-label="Pick an issue">{opts}</select></div>'
            f'<div class="sm"><div class="flow">{boxes}</div><div class="state"><p class="muted">State of the issue</p>'
            '<pre class="json mono"></pre><p class="path muted"></p></div></div>'
            f'<ul class="edges">{edges}</ul><script type="application/json" id="smdata">{data}</script></section>')


CSS = """
.bar{display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap}
.live{font-size:13px;color:#5B8FD8;font-weight:600;margin-left:8px}
.find{background:#17181a;border:1px solid #44464b;color:#e8e4dc;padding:8px 12px;border-radius:8px;min-width:220px;font:inherit}
.chips,.tabs2{display:flex;gap:6px;flex-wrap:wrap}
.chips button,.tabs2 button{background:#2b2c30;border:1px solid #44464b;color:#e8e4dc;border-radius:8px;padding:6px 10px;font:inherit;font-size:14px;cursor:pointer;display:flex;align-items:center;gap:6px}
.chips button i{width:8px;height:8px;border-radius:50%}.chips button span,.tabs2 button span{color:#b9b3a8}
.chips button:not(.on){opacity:.45}.tabs2 button.on{border-color:#e8e4dc}
.tail{max-height:420px;overflow:auto;border-top:1px solid #303135}
.logs td{padding:5px 8px;font-size:13px;vertical-align:top;border-bottom:1px solid #26272b}.logs td:first-child{white-space:nowrap}.logs .src{color:#b9b3a8;white-space:nowrap}
.logs .kv{color:#8a867e}.logs tr.warn{background:#E0A24A12}.logs tr.error{background:#E0685A18}.logs tr.debug td{color:#8a867e}
.dot{display:inline-block;width:8px;height:8px;border-radius:50%}
.gr{border-top:1px solid #303135;padding:12px 0;display:flex;flex-direction:column;gap:6px}
.gh{display:flex;gap:8px;align-items:baseline;flex-wrap:wrap}.gh .when{margin-left:auto;color:#b9b3a8}
.pill{background:#2b2c30;border-radius:6px;padding:1px 8px;font-size:13px;color:#b9b3a8}
.gr blockquote{margin:0;border-left:2px solid #44464b;padding-left:14px;color:#d4cfc5}
.trace{display:grid;grid-template-columns:minmax(200px,300px) 1fr;gap:28px;align-items:start}
.trace .kids{display:flex;flex-direction:column;gap:10px;border-left:2px solid #5B8FD8;padding-left:20px}
.node{position:relative;background:#2b2c30;border:1px solid #44464b;border-radius:10px;padding:10px 14px;display:flex;flex-direction:column;gap:2px}
.kids .node:before{content:"";position:absolute;left:-22px;top:50%;width:20px;border-top:1px solid #5a5b60}
.node.root{border-color:#5a5b60}.node.slow{border-color:#E0A24A}.node.now{border:2px solid #5B8FD8}
.tag{position:absolute;top:-10px;left:12px;background:#17181a;color:#5B8FD8;font-size:12px;font-weight:700;padding:0 6px}
.slowtag{color:#E0A24A;font-size:13px;font-weight:600}
.sm{display:grid;grid-template-columns:minmax(220px,340px) 1fr;gap:24px}
.flow{display:flex;flex-direction:column;gap:12px;align-items:stretch}
.st{position:relative;background:#2b2c30;border:1px solid #44464b;border-radius:10px;padding:8px 14px;display:flex;justify-content:space-between;align-items:center}
.st.on{border:2px solid #5B8FD8}.st:not(:last-child):after{content:"↓";position:absolute;left:50%;bottom:-15px;color:#8a867e;font-size:12px}
.json{background:#17181a;border:1px solid #3a3b3f;border-radius:10px;padding:14px;margin:0;white-space:pre-wrap;color:#a6e08a;font-size:13px}
.pick{background:#17181a;border:1px solid #44464b;color:#e8e4dc;padding:8px;border-radius:8px;font:inherit;max-width:100%}
.edges{display:flex;flex-wrap:wrap;gap:6px 18px;padding:0;margin:0;list-style:none;font-size:13px}
@media(max-width:760px){.trace,.sm{grid-template-columns:1fr}}
"""

JS = """
<script>
(function(){
 var t=document.getElementById('logtail');
 if(t){var q=t.querySelector('.find'),bs=t.querySelectorAll('.chips button'),rs=t.querySelectorAll('tr.lg');
  var on={debug:1,info:1,warn:1,error:1};
  function show(){var s=(q.value||'').toLowerCase();rs.forEach(function(r){r.style.display=on[r.dataset.lv]&&(!s||r.textContent.toLowerCase().indexOf(s)>=0)?'':'none';});}
  bs.forEach(function(b){b.addEventListener('click',function(){on[b.dataset.lv]=!on[b.dataset.lv];b.classList.toggle('on');b.setAttribute('aria-pressed',on[b.dataset.lv]?'true':'false');show();});});
  q.addEventListener('input',show);}
 var g=document.getElementById('guards');
 if(g){g.querySelectorAll('.tabs2 button').forEach(function(b){b.addEventListener('click',function(){
  g.querySelectorAll('.tabs2 button').forEach(function(x){x.classList.remove('on');});b.classList.add('on');
  g.querySelectorAll('.gr').forEach(function(r){r.style.display=(b.dataset.a==='all'||r.dataset.a===b.dataset.a)?'':'none';});});});}
 var m=document.getElementById('states');
 if(m){var d=JSON.parse(document.getElementById('smdata').textContent),p=m.querySelector('.pick');
  function pick(){var x=d[p.value];if(!x)return;m.querySelector('.json').textContent=JSON.stringify(x.fields,null,2);
   m.querySelector('.path').textContent=x.path.join(' \\u203a ');
   m.querySelectorAll('.st').forEach(function(s){var now=s.dataset.st===x.state;s.classList.toggle('on',now);var tg=s.querySelector('.tag');
    if(now&&!tg){tg=document.createElement('span');tg.className='tag';tg.textContent='Now';s.prepend(tg);}if(!now&&tg)tg.remove();});}
  p.addEventListener('change',pick);pick();}
})();
</script>
"""
