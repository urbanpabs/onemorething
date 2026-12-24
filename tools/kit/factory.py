"""The factory page: is the delivery system humming, and where does it back up?

Story points and pull request counts stopped meaning much once agents write the code: output is
cheap. What matters is flow (where work waits), stability, quality, efficiency, security, and
whether the system learns. This builds one static page from a repository's GitHub data, plus a
run log the scheduled jobs write, and a data.json an agent reads for the daily factory review.
Standard library only.

Input folder (fetch() writes it):

    issues.json, comments.json, events.json, releases.json, pulls.json   (as in issues.py)
    runs.json      GitHub Actions runs, one object per run
    rules.json     commits that changed the rules file (AGENTS.md), newest first
    log.json       comments on the pinned run-log issue (label in settings: log_label)
    downloads.json optional: {"downloads": N} (fetch() asks CurseForge's public widget API)
    settings.json  see examples/factory/settings.json

The run log: one comment per day on an issue labeled log_label, each line a JSON object:
    {"at": "2026-12-21T08:46:00Z", "job": "hourly", "ok": true, "minutes": 12, "did": "built #92"}
    {"at": "...", "job": "session", "kind": "toil", "q": "a question a person had to answer",
     "fix": "what now answers it"}
Only lines in comments by an owner count: the issue is public, and anyone can comment on it.
"""

from __future__ import annotations

import html
import json
import re
import shutil
import subprocess
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path
from statistics import median

from . import observe, stats

from . import issues as _issues

GREEN, YELLOW, RED, BLUE, ORANGE = "#7bc85a", "#e8c547", "#e8705a", "#8fa3c7", "#f5a742"


# ------------------------------------------------------------------ fetching

def _gh(path: str, jq: str | None = None) -> str:
    cmd = ["gh", "api", path, "--paginate"] + (["--jq", jq] if jq else [])
    return subprocess.run(cmd, capture_output=True, text=True, check=True).stdout


def _array(out: str) -> list:
    out = out.strip()
    return json.loads("[" + out.strip("[]").replace("][", ",") + "]") if out else []


def fetch(repo: str, folder: str | Path, settings: dict | None = None) -> Path:
    """Download what the page needs, with the gh CLI (read only)."""
    if not shutil.which("gh"):
        raise FileNotFoundError("The gh command is needed to fetch from GitHub.")
    folder = Path(folder)
    _issues.fetch(repo, folder)
    s = settings or {}
    runs = [json.loads(line) for line in
            _gh(f"repos/{repo}/actions/runs?per_page=100", ".workflow_runs[]").splitlines() if line]
    (folder / "runs.json").write_text(json.dumps(runs), encoding="utf-8")
    rules = _array(_gh(f"repos/{repo}/commits?path={s.get('rules_file', 'AGENTS.md')}&per_page=100"))
    (folder / "rules.json").write_text(json.dumps(rules), encoding="utf-8")
    log: list = []
    label = s.get("log_label", "factory-log")
    found = _array(_gh(f"repos/{repo}/issues?labels={label}&state=all&per_page=10"))
    if found:
        log = _array(_gh(f"repos/{repo}/issues/{found[0]['number']}/comments?per_page=100"))
    (folder / "log.json").write_text(json.dumps(log), encoding="utf-8")
    project = s.get("curseforge_project")
    if project:
        try:   # public, no key; a failure leaves the number out rather than failing the page
            with urllib.request.urlopen(f"https://api.cfwidget.com/{int(project)}", timeout=20) as r:
                n = json.loads(r.read().decode("utf-8")).get("downloads", {}).get("total")
            if isinstance(n, int):
                (folder / "downloads.json").write_text(json.dumps({"downloads": n}), encoding="utf-8")
        except Exception:
            pass
    return folder


def load(folder: str | Path) -> dict:
    folder = Path(folder)
    data = _issues.load(folder)
    for name in ("runs", "rules", "log"):
        p = folder / f"{name}.json"
        data[name] = json.loads(p.read_text(encoding="utf-8")) if p.exists() else []
    p = folder / "downloads.json"
    data["downloads"] = json.loads(p.read_text(encoding="utf-8")).get("downloads") if p.exists() else None
    return data


# ----------------------------------------------------------------- measures

_t, _hours = _issues._t, _issues._hours


def _med(xs: list[float]) -> float | None:
    return median(xs) if xs else None


def _p90(xs: list[float]) -> float | None:
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(len(xs) * 0.9))] if xs else None


def _dur(h: float | None) -> str:
    if h is None:
        return "no data yet"
    if h < 1 / 30:
        return "about 1 min"
    if h < 1:
        return f"{round(h * 60)} min"
    if h < 48:
        return f"{h:.1f} h"
    return f"{h / 24:.1f} days"


def log_lines(data: dict) -> list[dict]:
    owners = {o.lower() for o in data["settings"].get("owners", [])}
    out = []
    for c in data["log"]:
        if (c.get("user") or {}).get("login", "").lower() not in owners:
            continue
        for line in (c.get("body") or "").splitlines():
            line = line.strip()
            if line.startswith("{") and line.endswith("}"):
                try:
                    obj = json.loads(line)
                except ValueError:
                    continue
                if isinstance(obj, dict) and _t(obj.get("at")):
                    out.append(obj)
    return sorted(out, key=lambda o: o["at"])


def static_checks(repo_dir: str | Path | None) -> dict:
    """Guard rails you can see in the checkout: pinned actions, a lint step, no secrets in files."""
    if not repo_dir:
        return {}
    root = Path(repo_dir)
    wf = list((root / ".github" / "workflows").glob("*.y*ml"))
    uses = [m.group(1) for f in wf for m in re.finditer(r"uses:\s*([^\s#]+)", f.read_text(encoding="utf-8"))]
    unpinned = sorted({u for u in uses if "@" not in u or u.split("@", 1)[1] in ("master", "main", "latest")})
    lint = any(re.search(r"(?i)\b(luacheck|ruff|eslint|flake8|pylint|shellcheck)\b", f.read_text(encoding="utf-8"))
               for f in wf)
    secret = re.compile(r"(ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,}|AKIA[0-9A-Z]{16}|"
                        r"-----BEGIN (RSA |EC )?PRIVATE KEY-----)")
    leaks = []
    try:
        files = subprocess.run(["git", "-C", str(root), "ls-files"], capture_output=True,
                               text=True, check=True).stdout.split()
    except Exception:
        files = []
    for name in files:
        p = root / name
        if p.suffix.lower() in (".png", ".jpg", ".tga", ".blp", ".zip", ".ogg", ".mp3", ".ttf"):
            continue
        try:
            if p.stat().st_size < 2_000_000 and secret.search(p.read_text(encoding="utf-8", errors="ignore")):
                leaks.append(name)
        except OSError:
            pass
    return {"workflows": len(wf), "unpinned": unpinned, "lint": lint, "secret_files": leaks}


def analyze(data: dict, now: datetime | None = None, checks: dict | None = None) -> dict:
    s = data["settings"]
    now = now or (_t(s["as_of"]) if s.get("as_of") else datetime.now(timezone.utc))
    since = now - timedelta(days=int(s.get("period_days", 30)))
    owners = {o.lower() for o in s.get("owners", [])}
    idea = {x.lower() for x in s.get("idea_labels", ["idea"]) + s.get("hold_labels", ["hold"])}
    ignore = {x.lower() for x in s.get("ignore_labels", [])} | {s.get("log_label", "factory-log")}
    bug = {x.lower() for x in s.get("bug_labels", ["bug"])}
    gate = s.get("gate_hours", {"yellow": 24, "red": 72})

    def labels(i):
        return {lab["name"].lower() for lab in i.get("labels", [])}

    issues = [i for i in data["issues"] if "pull_request" not in i and not labels(i) & ignore]
    pulls = data["pulls"]
    merged = [p for p in pulls if p.get("merged_at") and _t(p["merged_at"]) <= now]
    releases = sorted(r for r in (_t(x.get("published_at")) for x in data["releases"] if not x.get("draft"))
                      if r and r <= now)
    last_release = releases[-1] if releases else None

    open_issues = [i for i in issues if i["state"] == "open"]
    ideas = [i for i in open_issues if labels(i) & idea]
    work = [i for i in open_issues if not labels(i) & idea]
    building = [p for p in pulls if p.get("state", "closed" if p.get("merged_at") or p.get("closed_at") else "open") == "open"]
    waiting = [p for p in merged if not last_release or _t(p["merged_at"]) > last_release]
    oldest_wait = max((_hours(_t(p["merged_at"]), now) for p in waiting), default=None)

    gate_waits = []
    for p in merged:
        m = _t(p["merged_at"])
        nxt = next((r for r in releases if r >= m), None)
        if nxt:
            gate_waits.append(_hours(m, nxt))
    closed = [_hours(_t(i["created_at"]), _t(i["closed_at"])) for i in issues if i.get("closed_at")]
    to_merge = [_hours(_t(p["created_at"]), _t(p["merged_at"])) for p in merged]

    gate_color = GREEN
    # Work waiting at the gate is normal; it's a problem only once it has waited a long time
    if oldest_wait is not None and oldest_wait > gate["yellow"]:
        gate_color = RED if oldest_wait > gate["red"] else YELLOW
    stations = [
        {"name": "Ideas", "count": len(ideas), "unit": "held for a decision", "wait": "waiting on a person", "color": BLUE},
        {"name": "Issues", "count": len(work), "unit": "open, approved work",
         "wait": f"median {_dur(_med(closed))} to close", "color": GREEN},
        {"name": "Building", "count": len(building), "unit": "pull requests open",
         "wait": f"median {_dur(_med(to_merge))} to merge", "color": GREEN if len(building) < 5 else YELLOW},
        {"name": "Merged", "count": len(waiting), "unit": "on main, not released",
         "wait": (f"oldest {_dur(oldest_wait)}" if waiting else "nothing waiting"), "color": gate_color},
        {"name": "Shipped", "count": len(releases), "unit": "releases",
         "wait": f"median {_dur(_med(gate_waits))} at the gate", "color": GREEN},
        {"name": "Players", "count": (f"{data['downloads']:,}" if data.get("downloads") else "n/a"),
         "unit": "downloads", "wait": f"{sum(1 for i in issues if i['user']['login'].lower() not in owners)} issues from players",
         "color": ORANGE},
    ]

    # Stability: release and CI runs in the period, and the scheduled jobs' own log
    runs = [r for r in data["runs"] if _t(r.get("created_at")) and _t(r["created_at"]) >= since]
    rel_name = s.get("release_workflow", "Release")
    rel_events = set(s.get("release_events", ["push", "workflow_dispatch"]))
    rel = [r for r in runs if r.get("name") == rel_name and r.get("status") == "completed"
           and r.get("event") in rel_events]
    rel_ok = sum(r.get("conclusion") == "success" for r in rel)
    # A run's whole time, waiting for a runner included (GitHub's run_started_at doesn't show a
    # stalled queue: Dec 21, a release run sat queued 40 minutes with run_started_at = created_at)
    took = [_hours(_t(r["created_at"]), _t(r["updated_at"])) for r in rel if r.get("updated_at")]
    worst_queue = max(took, default=None)
    week = now - timedelta(days=7)
    rel_week = [r for r in rel if _t(r["created_at"]) >= week]
    rel_week_bad = sum(r.get("conclusion") != "success" for r in rel_week)
    slow_week = any(_hours(_t(r["created_at"]), _t(r["updated_at"])) > float(s.get("slow_release_hours", 0.25))
                    for r in rel_week if r.get("updated_at"))
    ci_name = s.get("ci_workflow", "CI")
    ci_main = [r for r in runs if r.get("name") == ci_name and r.get("event") == "push" and r.get("status") == "completed"]
    ci_pr = [r for r in runs if r.get("name") == ci_name and r.get("event") == "pull_request" and r.get("status") == "completed"]
    log = [o for o in log_lines(data) if _t(o["at"]) >= since]
    jobs = [o for o in log if o.get("kind", "run") == "run"]
    jobs_ok = sum(bool(o.get("ok")) for o in jobs)
    ci_main_now = sorted(ci_main, key=lambda r: r["created_at"])[-1:] if ci_main else []
    main_red = bool(ci_main_now) and ci_main_now[0].get("conclusion") != "success"
    jobs_week_bad = sum(not o.get("ok") for o in jobs if _t(o["at"]) >= week)
    stability_state = "Good"
    if rel_week_bad or slow_week or jobs_week_bad:
        stability_state = "Watch"
    if rel_week_bad >= 2 or main_red or jobs_week_bad >= 3:
        stability_state = "Fix"

    # Quality: bugs players found, and bugs that came back
    bugs = [i for i in issues if labels(i) & bug and _t(i["created_at"]) >= since]
    reopened = set()
    for e in data.get("events", []):
        if e.get("event") == "reopened" and e.get("issue") and "pull_request" not in e["issue"]:
            if {lab["name"].lower() for lab in e["issue"].get("labels", [])} & bug:
                reopened.add(e["issue"]["number"])
    ci_pr_ok = sum(r.get("conclusion") == "success" for r in ci_pr)
    quality_state = "Fix" if len(reopened) >= 2 or main_red else ("Watch" if reopened else "Good")

    # Efficiency: time to close, to merge, and the scheduled jobs' minutes
    minutes = [o["minutes"] for o in jobs if isinstance(o.get("minutes"), (int, float))]

    # Security: what you can see in the checkout
    c = checks or {}
    sec_rows = []
    if c:
        sec_rows = [{"k": "Actions not pinned to a version", "v": str(len(c["unpinned"]))},
                    {"k": "Lint step in CI", "v": "yes" if c["lint"] else "no"},
                    {"k": "Files that look like secrets", "v": str(len(c["secret_files"]))}]
    security_state = "Held" if c and not c["unpinned"] and c["lint"] and not c["secret_files"] else ("Fix" if c else "No data")

    def badge(state):
        good = state in ("Good", "Held")
        return {"bg": "#24391c" if good else ("#4a3f1c" if state == "Watch" else "#4a2620"),
                "fg": "#a6e08a" if good else ("#f3d36b" if state == "Watch" else "#f4a291")}

    gauges = [
        {"name": "Stability", "state": stability_state, "question": "Do releases and scheduled jobs run clean?",
         "rows": [{"k": "Release runs green", "v": f"{rel_ok} of {len(rel)}"},
                  {"k": "Longest release run, queue included", "v": _dur(worst_queue)},
                  {"k": "Scheduled runs ok", "v": f"{jobs_ok} of {len(jobs)}" if jobs else "log starting"}]},
        {"name": "Quality", "state": quality_state, "question": "Do bugs reach players, and do they come back?",
         "rows": [{"k": "Bugs reported", "v": str(len(bugs))},
                  {"k": "Bugs that came back", "v": str(len(reopened))},
                  {"k": "Pull request test runs green", "v": f"{ci_pr_ok} of {len(ci_pr)}" if ci_pr else "no data yet"}]},
        {"name": "Efficiency", "state": "Good", "question": "How fast does a need become a shipped change?",
         "rows": [{"k": "Issue to closed", "v": f"median {_dur(_med(closed))}"},
                  {"k": "Merged to shipped", "v": f"median {_dur(_med(gate_waits))}"},
                  {"k": "Scheduled job time", "v": f"median {round(_med(minutes))} min" if minutes else "log starting"}]},
        {"name": "Security", "state": security_state, "question": "Did the guard rails hold?", "rows": sec_rows},
    ]
    for g in gauges:
        g.update(badge(g["state"]))

    research = []
    pick = re.compile(s.get("research_match", r"(?i)agents\.md|\brule"))
    lessons = [c for c in data["rules"] if pick.search(c.get("commit", {}).get("message") or "")] or data["rules"]
    for commit in lessons[: int(s.get("research_rows", 6))]:
        msg = (commit.get("commit", {}).get("message") or "").split("\n")[0]
        when = _t(commit.get("commit", {}).get("author", {}).get("date"))
        research.append({"date": when.strftime("%b %d").replace(" 0", " ") if when else "",
                         "rule": re.sub(r"^(?i:agents\.md:\s*)", "", msg).strip() or msg,
                         "url": commit.get("html_url", "")})
    rules_in_period = sum(1 for cmt in data["rules"]
                          if (_t(cmt.get("commit", {}).get("author", {}).get("date")) or now) >= since)
    toil = [o for o in log if o.get("kind") == "toil"][-int(s.get("toil_rows", 6)):]

    bottleneck = max(
        [("the release gate", _med(gate_waits)), ("closing issues", _med(closed)), ("merging", _med(to_merge))],
        key=lambda x: x[1] or 0)
    states = [g["state"] for g in gauges] + (["Watch"] if gate_color == YELLOW else []) + (["Fix"] if gate_color == RED else [])
    watch = [g["name"].lower() for g in gauges if g["state"] == "Watch"] + (["the release gate"] if gate_color == YELLOW else [])
    fix = [g["name"].lower() for g in gauges if g["state"] == "Fix"] + (["the release gate"] if gate_color == RED else [])
    status = ("Jammed: " + ", ".join(fix)) if fix else (("Humming, watch " + " and ".join(watch)) if watch else "Humming")

    return {
        "as_of": now.isoformat(), "title": s.get("title", s.get("repo", "")), "tagline": s.get("tagline", ""),
        "repo": s.get("repo", ""), "status": status, "stations": stations, "gauges": gauges,
        "bottleneck": {"where": bottleneck[0], "median": _dur(bottleneck[1]), "p90": _dur(_p90(gate_waits)),
                       "gate_on_purpose": bool(s.get("human_gate", True))},
        "research": research, "rules_in_period": rules_in_period, "toil": toil,
        "output": [{"n": len(releases), "label": "releases"},
                   {"n": len(merged), "label": "changes merged, each behind the test gate"},
                   {"n": sum(1 for i in issues if i["user"]["login"].lower() not in owners), "label": "issues from players"},
                   {"n": (f"{data['downloads']:,}" if data.get("downloads") else "n/a"), "label": "downloads"}],
        "log_recent": log[-20:],
    }


# ------------------------------------------------------------------ the page

_CSS = """
body{margin:0;background:#17181a;color:#e8e4dc;font-family:'Titillium Web',system-ui,sans-serif}
a{color:#f5a742}a:hover{color:#ffc477}
.wrap{max-width:1320px;margin:0 auto;padding:40px 24px 64px;display:flex;flex-direction:column;gap:28px}
.panel{background:#222326;border:2px solid #3a3b3f;padding:24px;display:flex;flex-direction:column;gap:14px;min-width:0}
.grid6{display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:12px}
.grid4{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:16px}
.tile{background:#2b2c30;border:2px solid #44464b;padding:14px;display:flex;flex-direction:column;gap:6px;min-width:0}
.k{font-size:13px;text-transform:uppercase;letter-spacing:1px;color:#b9b3a8}
.big{font-size:34px;font-weight:700;line-height:1}
.row{display:flex;justify-content:space-between;gap:10px;border-top:1px solid #3a3b3f;padding-top:8px;font-size:15px}
.muted{color:#b9b3a8;font-size:14px;margin:0}
h1{margin:0;font-size:44px;line-height:1.1}h2{margin:0;font-size:22px}
@keyframes belt{from{background-position:0 0}to{background-position:28px 0}}
.belt{height:10px;border-top:2px solid #4a4130;border-bottom:2px solid #4a4130;
background-image:repeating-linear-gradient(90deg,#3a3326 0 14px,#2b261d 14px 28px);animation:belt 1.2s linear infinite}
@media (prefers-reduced-motion: reduce){.belt{animation:none}}
.two{display:flex;flex-wrap:wrap;gap:16px}.two>.panel:first-child{flex:999 1 560px}.two>.panel:last-child{flex:1 1 360px}
"""


def render(a: dict) -> str:
    e = html.escape
    status_color = GREEN if a["status"] == "Humming" else (YELLOW if a["status"].startswith("Humming") else RED)
    out = ['<!doctype html><html lang="en"><head><meta charset="utf-8">',
           '<meta name="viewport" content="width=device-width,initial-scale=1">',
           f'<title>{e(a["title"])}: the factory</title>',
           '<link href="https://fonts.googleapis.com/css2?family=Titillium+Web:wght@400;600;700&display=swap" rel="stylesheet">',
           f"<style>{_CSS}</style></head><body><main class=\"wrap\">"]
    asof = _t(a["as_of"])
    out.append(f'<header style="display:flex;flex-wrap:wrap;justify-content:space-between;align-items:flex-end;gap:16px">'
               f'<div style="display:flex;flex-direction:column;gap:4px"><p class="k" style="color:#f5a742;margin:0">{e(a["title"])} · the factory</p>'
               f'<h1>Is the factory humming?</h1><p class="muted" style="font-size:17px;max-width:760px">{e(a["tagline"])}</p></div>'
               f'<div style="border:2px solid {status_color};padding:12px 18px;background:#22251f">'
               f'<div style="font-size:20px;font-weight:700;color:{status_color}">{e(a["status"])}</div>'
               f'<div class="muted">Updated {e(asof.strftime("%b %d, %Y %H:%M UTC"))}</div></div></header>')
    out.append('<section class="panel"><h2>The belt: idea to players\' hands</h2><div class="belt" aria-hidden="true"></div><div class="grid6">')
    for st in a["stations"]:
        out.append(f'<div class="tile" style="border-top:6px solid {st["color"]}"><span class="k">{e(st["name"])}</span>'
                   f'<span class="big">{e(str(st["count"]))}</span><span>{e(st["unit"])}</span>'
                   f'<span style="color:{st["color"]};font-weight:600">{e(st["wait"])}</span></div>')
    b = a["bottleneck"]
    note = " That wait is on purpose: a person decides what reaches players." if b["gate_on_purpose"] and b["where"] == "the release gate" else ""
    out.append(f'</div><p class="muted" style="background:#2a2620;border:1px solid #5a4a2c;padding:12px 14px;color:#d4cfc5">'
               f'Longest wait: {e(b["where"])}, median {e(b["median"])} (90% within {e(b["p90"])}).{e(note)}</p></section>')
    out.append('<div class="grid4">')
    for g in a["gauges"]:
        out.append(f'<section class="panel" style="padding:20px"><div style="display:flex;justify-content:space-between;gap:8px">'
                   f'<h2>{e(g["name"])}</h2><span style="font-size:13px;font-weight:700;padding:3px 10px;background:{g["bg"]};color:{g["fg"]}">{e(g["state"])}</span></div>'
                   f'<p class="muted">{e(g["question"])}</p>')
        for r in g["rows"]:
            out.append(f'<div class="row"><span>{e(r["k"])}</span><strong>{e(r["v"])}</strong></div>')
        out.append("</section>")
    out.append('</div><div class="two"><section class="panel">'
               f'<h2>Research tree: what the factory learned</h2><p class="muted">{a["rules_in_period"]} rule changes in the last 30 days</p>')
    for r in a["research"]:
        link = f'<a href="{e(r["url"])}">{e(r["rule"])}</a>' if r["url"].startswith("https://github.com/") else e(r["rule"])
        out.append(f'<div class="row" style="justify-content:flex-start"><span style="flex:0 0 64px;color:#f5a742;font-weight:700">{e(r["date"])}</span><span>{link}</span></div>')
    out.append('</section><section class="panel"><h2>Toil: questions a person had to answer</h2>'
               '<p class="muted">Each one is a log jam the system should clear next time.</p>')
    if not a["toil"]:
        out.append('<p class="muted">None logged yet.</p>')
    for t in a["toil"]:
        out.append(f'<div class="row" style="flex-direction:column;gap:2px"><strong>{e(str(t.get("q", "")))}</strong>'
                   f'<span style="color:#a6e08a">{e(str(t.get("fix", "")))}</span></div>')
    out.append('</section></div><section class="panel"><h2>Output: what reached players</h2><div class="grid4">')
    for o in a["output"]:
        out.append(f'<div class="tile"><span class="big" style="color:#f5a742">{e(str(o["n"]))}</span><span>{e(o["label"])}</span></div>')
    repo = e(a["repo"])
    out.append(f'</div></section><footer class="muted" style="display:flex;flex-wrap:wrap;justify-content:space-between;gap:12px">'
               f'<span>Built from public GitHub data by a read-only workflow. Numbers cover the last 30 days.</span>'
               f'<a href="https://github.com/{repo}">github.com/{repo}</a></footer></main></body></html>')
    return "\n".join(out)


# ------------------------------------------------- the executive view and the engine room

RATES = {"input": 4.0, "cache_read": 0.20, "cache_write": 5.0, "output": 20.0}   # Opus 5.5, $ per million
DEFAULT_MODEL = "Claude Opus 5.5"
KINDS = [("input", "Input"), ("cache_read", "Cached input"), ("cache_write", "Cache write"), ("output", "Output")]


def uptime(log: list, s: dict, now: datetime, most: int | None = None) -> dict:
    """A status strip from the run log: for each job and each day, ok (every run worked), degraded (some
    failed), down (all failed) or none (no runs). The whole factory takes the worst job of the day, and an
    incident line marks its day too: P1 down, any other level degraded. Uptime is runs that worked over all
    runs. The strip always shows settings uptime_days (30 by default): days before the first run are gray.
    The factory's day is down only when every run failed or a P1 was written up."""
    runs = [o for o in log if o.get("job") and not o.get("kind") and o.get("at")]
    incidents = [o for o in log if o.get("kind") == "incident" and o.get("at")]
    if not runs:
        return {}
    n = int(most or s.get("uptime_days", 30))
    start = (now - timedelta(days=n - 1)).date()
    keys = [(start + timedelta(days=i)).isoformat() for i in range(n)]
    label = lambda k: datetime.strptime(k, "%Y-%m-%d").strftime("%b ") + str(int(k[8:]))
    rank = {"none": 0, "ok": 1, "degraded": 2, "down": 3}

    def day_status(rs):
        if not rs:
            return "none"
        bad = sum(1 for o in rs if o.get("ok") is False)
        if not bad:
            return "degraded" if any(o.get("level") == "warn" for o in rs) else "ok"   # a run that worked around a problem
        return "down" if bad == len(rs) else "degraded"

    jobs = {}
    for o in runs:
        if o["at"][:10] in keys:
            jobs.setdefault(o["job"], {k: [] for k in keys})[o["at"][:10]].append(o)
    rows = []
    for job, per in sorted(jobs.items(), key=lambda kv: -sum(len(v) for v in kv[1].values())):
        allr = [o for v in per.values() for o in v]
        ok = sum(1 for o in allr if o.get("ok") is not False)
        days = [{"label": label(k), "status": day_status(per[k]), "note": f"{len(per[k])} runs" if per[k] else ""} for k in keys]
        rows.append({"job": job, "days": days, "uptime": ok / len(allr), "runs": len(allr),
                     "today": next((d["status"] for d in reversed(days) if d["status"] != "none"), "none")})
    overall = []
    inc_rows = []
    for i, k in enumerate(keys):
        st = day_status([o for o in runs if o["at"][:10] == k])
        note = ""
        for o in incidents:
            if o["at"][:10] == k:
                lv = "down" if str(o.get("level", "")).upper() == "P1" else "degraded"
                if rank[lv] > rank[st]:
                    st = lv
                note = str(o.get("title", ""))
        overall.append({"label": label(k), "status": st, "note": note})
    allruns = [o for o in runs if o["at"][:10] in keys]
    for o in sorted(incidents, key=lambda o: o["at"], reverse=True):
        if o["at"][:10] in keys:
            day = [x for x in allruns if x["at"][:10] == o["at"][:10]]
            inc_rows.append({"status": "down" if str(o.get("level", "")).upper() == "P1" else "degraded", "level": str(o.get("level", "")),
                             "label": label(o["at"][:10]), "title": str(o.get("title", "")),
                             "day_uptime": (sum(1 for x in day if x.get("ok") is not False) / len(day)) if day else None})
    up = sum(1 for o in allruns if o.get("ok") is not False) / len(allruns) if allruns else None
    today = next((d["status"] for d in reversed(overall) if d["status"] != "none"), "none")
    return {"days": overall, "rows": rows, "incidents": inc_rows[:5], "incident_count": len(inc_rows), "uptime": up, "today": today, "first": label(keys[0]), "n": n}


def spend(log: list, s: dict, now: datetime, days: int = 14) -> dict:
    """Token spend from the run log: by day and model (the last `days` against the ones before), by
    kind of token, which share of runs logged tokens at all, and how runs flow from job to model to
    outcome. A line's `model` is optional: settings default_model, else Opus 5.5. Prices are the
    public API's ($ per million), settings `rates` by model where it has them: an estimate."""
    rates = dict(s.get("rates", {}))
    model_of = lambda o: o.get("model") or s.get("default_model", DEFAULT_MODEL)

    def usd(o):
        t, r = o.get("tokens"), rates.get(model_of(o), RATES)
        if not isinstance(t, dict):
            return 0.0
        return sum((t.get(k, 0) if isinstance(t.get(k, 0), (int, float)) else 0) * r.get(k, RATES[k]) / 1e6 for k in RATES)

    runs = [o for o in log if o.get("job") and not o.get("kind") and o.get("at")]
    start = (now - timedelta(days=days - 1)).replace(hour=0, minute=0, second=0, microsecond=0)
    before = start - timedelta(days=days)
    day_keys = [(start + timedelta(days=i)).strftime("%Y-%m-%d") for i in range(days)]
    labels = [(start + timedelta(days=i)).strftime("%b ") + str((start + timedelta(days=i)).day) for i in range(days)]
    now_runs = [o for o in runs if start <= _t(o["at"]) <= now]
    old_runs = [o for o in runs if before <= _t(o["at"]) < start]
    models = sorted({model_of(o) for o in now_runs + old_runs})
    by_model = {m: [0.0] * days for m in models}
    kinds = {k: [0] * days for k, _ in KINDS}
    for o in now_runs:
        i = day_keys.index(o["at"][:10]) if o["at"][:10] in day_keys else None
        if i is None:
            continue
        by_model[model_of(o)][i] += usd(o)
        t = o.get("tokens")
        if isinstance(t, dict):
            for k, _ in KINDS:
                kinds[k][i] += t.get(k, 0) if isinstance(t.get(k, 0), (int, float)) else 0
    total, prior = sum(usd(o) for o in now_runs), sum(usd(o) for o in old_runs)
    rows = []
    for m in models:
        mine = sum(by_model[m])
        old = sum(usd(o) for o in old_runs if model_of(o) == m)
        rows.append({"name": m, "usd": round(mine, 2), "share": (mine / total) if total else 0,
                     "change": ((mine - old) / old) if old else None, "runs": sum(1 for o in now_runs if model_of(o) == m)})
    rows.sort(key=lambda r: -r["usd"])
    logged = [o for o in now_runs if isinstance(o.get("tokens"), dict)]
    tok_total = {k: sum(kinds[k]) for k, _ in KINDS}
    flows, seen = {}, {}
    for o in now_runs:
        job, m, out = o["job"], model_of(o), ("Done" if o.get("ok", True) else "Failed")
        flows[(job, m)] = flows.get((job, m), 0) + 1
        flows[(m, out)] = flows.get((m, out), 0) + 1
        seen[job] = seen.get(job, 0) + 1
    return {"labels": labels, "days": day_keys, "by_model": by_model, "models": rows, "total": round(total, 2),
            "prior": round(prior, 2), "delta": ((total - prior) / prior) if prior else None, "kinds": kinds,
            "tokens": tok_total, "cached_share": (tok_total["cache_read"] / sum(tok_total.values())) if sum(tok_total.values()) else None,
            "runs": len(now_runs), "logged": len(logged), "jobs": sorted(seen, key=lambda j: -seen[j]),
            "flows": [[a, b, v] for (a, b), v in flows.items()], "budget_daily": s.get("budget_daily_usd")}


def _tests_by_day(repo_dir, s: dict, now: datetime, days: int = 14) -> list[dict]:
    """How many checks the test suite had at the end of each day, from git history."""
    spec = s.get("tests", {})
    if not repo_dir or not spec.get("file"):
        return []
    pattern = spec.get("pattern", "assert")
    out = []
    for back in range(days - 1, -1, -1):
        day = (now - timedelta(days=back)).date()
        try:
            sha = subprocess.run(["git", "-C", str(repo_dir), "rev-list", "-1", f"--before={day}T23:59:59Z", "HEAD"],
                                 capture_output=True, text=True, check=True).stdout.strip()
            if not sha:
                continue
            text = subprocess.run(["git", "-C", str(repo_dir), "show", f"{sha}:{spec['file']}"],
                                  capture_output=True, text=True, check=True).stdout
        except Exception:
            continue
        out.append({"day": day.isoformat(), "checks": text.count(pattern)})
    # git dates a squash merge by its first commit, so keep the counts that only grow or hold
    clean = []
    for row in out:
        if clean and row["checks"] < clean[-1]["checks"] * 0.8:
            continue
        clean.append(row)
    return clean


def deeper(data: dict, a: dict, now: datetime | None = None, repo_dir=None) -> dict:
    """What the executive view and the engine room add on top of analyze()."""
    s = data["settings"]
    now = now or _t(a["as_of"])
    since = now - timedelta(days=int(s.get("period_days", 30)))
    owners = {o.lower() for o in s.get("owners", [])}
    markers = s.get("agent_markers", [])
    bug = {x.lower() for x in s.get("bug_labels", ["bug"])}
    releases = sorted(r for r in (_t(x.get("published_at")) for x in data["releases"] if not x.get("draft")) if r and r <= now)
    rel_period = [r for r in releases if r >= since]
    pulls = data["pulls"]
    merged = [p for p in pulls if p.get("merged_at") and _t(p["merged_at"]) <= now]
    issues = [i for i in data["issues"] if "pull_request" not in i]
    log = log_lines(data)

    def next_release(t):
        return next((r for r in releases if r >= t), None) if t else None

    # ---- the journey of each change: issue, claimed, pull request, CI, merged, released
    claims = {}
    for c in data["comments"]:
        if any(m in (c.get("body") or "") for m in markers):
            n = int(c["issue_url"].rsplit("/", 1)[1])
            t = _t(c["created_at"])
            if n not in claims or t < claims[n]:
                claims[n] = t
    ci = [r for r in data["runs"] if r.get("event") == "pull_request" and r.get("name") == s.get("ci_workflow", "CI")]
    journeys = []
    for i in sorted(issues, key=lambda i: i.get("closed_at") or "", reverse=True):
        if not i.get("closed_at") or _t(i["closed_at"]) > now:
            continue
        n = i["number"]
        pr = next((p for p in merged if re.search(rf"(?i)\b(?:fix(?:es|ed)?|close[sd]?|resolve[sd]?|feature)\s+#{n}\b",
                                                  f"{p.get('title') or ''} {p.get('body') or ''}")), None)
        if not pr:
            continue
        opened, claimed, pr_open, done = _t(i["created_at"]), claims.get(n), _t(pr["created_at"]), _t(pr["merged_at"])
        branch = (pr.get("head") or {}).get("ref")
        runs = [r for r in ci if branch and r.get("head_branch") == branch]
        ci_start = min((_t(r["created_at"]) for r in runs), default=None)
        ci_end = max((_t(r["updated_at"]) for r in runs if r.get("updated_at")), default=None)
        shipped = next_release(done)
        claimed = claimed if claimed and claimed >= opened else opened
        steps = [("Waiting to be picked up", opened, claimed), ("Built, with tests", claimed, pr_open),
                 ("Checks", ci_start or pr_open, ci_end or pr_open), ("Merged", ci_end or pr_open, done),
                 ("Waiting for the release", done, shipped)]
        journeys.append({"number": n, "title": i.get("title", ""), "opened": opened.isoformat(),
                         "total_h": _hours(opened, shipped) if shipped else None,
                         "steps": [{"step": k, "h": max(0.0, _hours(x, y)) if x and y else None,
                                    "from": x.isoformat() if x else None, "to": y.isoformat() if y else None}
                                   for k, x, y in steps]})
        if len(journeys) >= int(s.get("journeys", 12)):
            break
    stage = {}
    for j in journeys:
        for st in j["steps"]:
            if st["h"] is not None:
                stage.setdefault(st["step"], []).append(st["h"])
    stage_medians = [{"step": k, "median": _dur(_med(v)), "h": _med(v)} for k, v in stage.items()]
    slowest = max(stage_medians, key=lambda x: x["h"] or 0) if stage_medians else None

    # ---- DORA
    bugs = [i for i in issues if {lab["name"].lower() for lab in i.get("labels", [])} & bug]
    restore = [_hours(_t(i["created_at"]), next_release(_t(i["closed_at"])))
               for i in bugs if i.get("closed_at") and next_release(_t(i["closed_at"])) and _t(i["created_at"]) >= since]
    reopened = {e["issue"]["number"] for e in data.get("events", []) if e.get("event") == "reopened" and e.get("issue")
                and {lab["name"].lower() for lab in e["issue"].get("labels", [])} & bug}
    regressions = len(reopened) + sum(1 for o in log if o.get("kind") == "incident" and o.get("regression"))
    days = max(1.0, _hours(rel_period[0], now) / 24) if rel_period else 1.0
    lead = [_hours(_t(p["merged_at"]), next_release(_t(p["merged_at"]))) for p in merged
            if _t(p["merged_at"]) >= since and next_release(_t(p["merged_at"]))]
    # ---- the trend behind each measure: one point a week, oldest first (the stat cards' sparklines)
    # (a young project gets shorter periods, about 8 points, so a line has something to say)
    weeks = int(s.get("trend_weeks", 6))
    first = releases[0] if releases else now
    age_days = max(1.0, _hours(first, now) / 24)
    span = 7 if age_days >= 7 * weeks else max(1, round(age_days / 8))
    count = weeks if span == 7 else max(2, -(-int(age_days) // span))
    edges = [now - timedelta(days=span * (count - k)) for k in range(count + 1)]
    per = "vs last week" if span == 7 else ("vs the day before" if span == 1 else f"vs the {span} days before")

    def by_week(stamps_values, how):
        out = []
        for a0, a1 in zip(edges, edges[1:]):
            xs = [v for t, v in stamps_values if t and a0 <= t < a1]
            out.append(len(xs) if how == "count" else _med(xs))
        return out

    keep = [k for k in range(count) if edges[k + 1] > first]
    def trim(xs):
        return [xs[k] for k in keep]

    def change(xs, hours=False):
        """Percent for counts; for times, the change itself in hours (a percent of a few minutes says nothing)."""
        if len(xs) < 2 or xs[-1] is None or xs[-2] is None:
            return None
        if hours:
            return xs[-1] - xs[-2]
        return (xs[-1] - xs[-2]) / xs[-2] if xs[-2] else None

    rel_w = trim(by_week([(r, 1) for r in releases], "count"))
    lead_w = trim(by_week([(_t(p["merged_at"]), _hours(_t(p["merged_at"]), next_release(_t(p["merged_at"]))))
                           for p in merged if next_release(_t(p["merged_at"]))], "median"))
    fail_t = [_t(e.get("created_at")) for e in data.get("events", []) if e.get("event") == "reopened" and e.get("issue")
              and {lab["name"].lower() for lab in e["issue"].get("labels", [])} & bug]
    fail_t += [_t(o["at"]) for o in log if o.get("kind") == "incident" and o.get("regression")]
    fail_w = trim(by_week([(t, 1) for t in fail_t], "count"))
    rest_w = trim(by_week([(next_release(_t(i["closed_at"])), _hours(_t(i["created_at"]), next_release(_t(i["closed_at"]))))
                           for i in bugs if i.get("closed_at") and next_release(_t(i["closed_at"]))], "median"))
    dora = [
        {"name": "Release frequency", "value": f"{len(rel_period) / days:.1f} a day" if rel_period else "none yet",
         "detail": f"{len(rel_period)} releases in {round(days)} days", "why": "Small changes, shipped often"},
        {"name": "Lead time for changes", "value": _dur(_med(lead)), "detail": "Median from merged to released",
         "why": "Most of it is the human release gate, on purpose" if s.get("human_gate", True) else ""},
        {"name": "Change failure rate", "value": f"{regressions} of {len(rel_period)}",
         "detail": "Releases that brought a bug back", "why": "Every fix ships with its test"},
        {"name": "Time to restore", "value": _dur(_med(restore)), "detail": f"Median from bug report to fix released ({len(restore)} bugs)",
         "why": "Most of the wait is for the next release"},
    ]
    for item, trend, style, good in zip(dora, (rel_w, lead_w, fail_w, rest_w), ("bars", "line", "bars", "line"),
                                        ("up", "down", "down", "down")):
        item.update({"trend": trend, "trend_style": style, "good": good, "delta": change(trend, style == "line"),
                     "delta_format": "hours" if style == "line" else "percent", "delta_label": per,
                     "trend_unit": "hours" if style == "line" else ""})

    # ---- the business case and cost
    closed = [i for i in issues if i.get("closed_at") and _t(i["closed_at"]) >= since]
    agent_share = (sum(1 for i in closed if i["number"] in claims) / len(closed)) if closed else None
    tok = {k: 0 for k in RATES}
    tok_jobs: dict[str, dict] = {}
    for o in log:
        t = o.get("tokens")
        if isinstance(t, dict) and _t(o["at"]) >= since:
            j = tok_jobs.setdefault(o.get("job", "?"), {"runs": 0, "usd": 0.0})
            j["runs"] += 1
            for k, rate in RATES.items():
                v = t.get(k, 0) if isinstance(t.get(k, 0), (int, float)) else 0
                tok[k] += v
                j["usd"] += v * rate / 1e6
    api_usd = sum(tok[k] * RATES[k] / 1e6 for k in RATES)
    changes = len([p for p in merged if _t(p["merged_at"]) >= since])
    plan = s.get("plan_monthly_usd")
    total_tok = sum(tok.values())
    cost = {"tokens": tok, "api_usd": round(api_usd, 2), "by_job": tok_jobs, "changes": changes,
            "per_change_plan": round(plan * int(s.get("period_days", 30)) / 30 / changes, 2) if plan and changes else None,
            "per_change_api": round(api_usd / changes, 2) if api_usd and changes else None,
            "cache_share": round(tok["cache_read"] / total_tok, 3) if total_tok else None,
            "logged_runs": sum(j["runs"] for j in tok_jobs.values())}
    business = [
        {"value": f"{round(agent_share * 100)}%" if agent_share is not None else "n/a", "name": "of issues handled by agents",
         "detail": "Picked up, built and tested by an agent"},
        {"value": "1", "name": "human decision per release", "detail": s.get("gate_text", "The owner decides what reaches users")},
        {"value": f"${cost['per_change_plan']:.2f}" if cost["per_change_plan"] else "n/a",
         "name": "cost per shipped change, on a plan",
         "detail": "Plan price over changes shipped" if cost["per_change_plan"] else "Waiting for the plan price in the settings"},
        {"value": f"${api_usd:,.2f}" if api_usd else "starting", "name": "at public API rates, last 30 days",
         "detail": f"From tokens logged on {cost['logged_runs']} run{'' if cost['logged_runs'] == 1 else 's'}; an estimate", "good": "down",
         "target": ({"value": api_usd, "target": float(s["budget_monthly_usd"]), "label": "monthly budget",
                     "shown": f"${api_usd:,.0f}", "target_shown": f"${float(s['budget_monthly_usd']):,.0f}"}
                    if s.get("budget_monthly_usd") and api_usd else None)},
    ]
    shares = []
    for a0, a1 in zip(edges, edges[1:]):
        wk = [i for i in issues if i.get("closed_at") and a0 <= _t(i["closed_at"]) < a1]
        shares.append(round(sum(1 for i in wk if i["number"] in claims) / len(wk) * 100) if wk else None)
    shares = trim(shares)
    business[0].update({"trend": shares, "good": "up", "delta": None, "trend_unit": "percent"})

    # ---- the failure library: written-up incidents first, then events nobody has written up yet
    written = [o for o in log if o.get("kind") == "incident"]
    failures = [{"level": o.get("level", "Incident"), "date": o["at"][:10], "title": o.get("title", ""),
                 "why": o.get("why", ""), "fix": o.get("fix", ""), "ref": o.get("ref", "")} for o in written]
    covered = {str(o.get("ref", "")) for o in written}
    for r in data["runs"]:
        if r.get("conclusion") in ("failure", "cancelled", "timed_out") and _t(r["created_at"]) >= since \
                and str(r.get("id")) not in covered and r.get("name") in (s.get("release_workflow", "Release"), s.get("ci_workflow", "CI")) \
                and (r.get("name") != s.get("ci_workflow", "CI") or r.get("event") == "push"):
            msg = ((r.get("head_commit") or {}).get("message") or "").split("\n")[0]
            failures.append({"level": "Not written up", "date": r["created_at"][:10],
                             "title": f"{r.get('name')} {r.get('conclusion')}: {msg}"[:120], "why": "[open: read the run]",
                             "fix": "[open: the check that catches its kind]", "ref": str(r.get("id"))})
    for i in bugs:
        if str(i["number"]) not in covered and _t(i["created_at"]) >= since:
            failures.append({"level": "Escaped bug", "date": i["created_at"][:10], "title": f"#{i['number']}: {i.get('title', '')}"[:120],
                             "why": "[open]", "fix": "a test named for it" if i.get("state") == "closed" else "[open]",
                             "ref": str(i["number"])})
    failures.sort(key=lambda f: f["date"], reverse=True)

    # ---- rules, tests, experiments
    caught = {}
    for o in log:
        if o.get("kind") == "caught" and o.get("rule"):
            caught[o["rule"].lower()] = caught.get(o["rule"].lower(), 0) + 1
    rules = [dict(r, caught=next((f"{v} so far" for k, v in caught.items() if k in r["rule"].lower()), "tracking starts"))
             for r in a["research"]]
    experiments = []
    for o in log:
        if o.get("kind") == "experiment" and o.get("id"):
            prev = next((e for e in experiments if e["id"] == o["id"]), None)
            if prev:
                prev.update({k: v for k, v in o.items() if v})
            else:
                experiments.append(dict(o))
    tests = _tests_by_day(repo_dir, s, now)
    return {"log_tail": observe.log_tail(log), "guardrails": observe.guardrails(log, now),
            "states": observe.state_machine(data, s, claims, releases, now),
            "uptime": uptime(log, s, now), "spend": spend(log, s, now), "dora": dora, "business": business, "cost": cost, "journeys": journeys, "stage_medians": stage_medians,
            "slowest_stage": slowest, "failures": failures[: int(s.get("failure_rows", 12))], "rules": rules,
            "tests": tests, "bugs_with_tests": None, "experiments": experiments[-9:]}


# ------------------------------------------------------------------ the pages

def _page(a: dict, title: str, here: str, body: str) -> str:
    e = html.escape
    nav = "".join(
        (f'<span class="tab on">{e(n)}</span>' if f == here else f'<a class="tab" href="{f}">{e(n)}</a>')
        for f, n in (("index.html", "Executive view"), ("floor.html", "Factory floor"), ("engine.html", "Engine room")))
    return ('<!doctype html><html lang="en"><head><meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width,initial-scale=1">'
            f'<title>{e(a["title"])}: {e(title)}</title>'
            '<link href="https://fonts.googleapis.com/css2?family=Titillium+Web:wght@400;600;700&display=swap" rel="stylesheet">'
            f'<style>{_CSS}{stats.CSS}{stats.SPEND_CSS}{stats.UPTIME_CSS}{observe.CSS}.tab{{padding:9px 14px;border:2px solid #44464b;text-decoration:none;font-size:15px}}'
            '.tab.on{border-color:#f5a742;color:#f5a742}.mono{font-family:ui-monospace,Menlo,Consolas,monospace;font-size:13px}'
            '.scroll{overflow-x:auto}.tbl{width:100%;border-collapse:collapse;min-width:560px}'
            '.tbl th,.tbl td{text-align:left;padding:7px 8px;border-bottom:1px solid #303135;font-size:15px}'
            '.tbl th{font-size:13px;text-transform:uppercase;letter-spacing:1px;color:#b9b3a8}</style></head><body>'
            f'<main class="wrap"><nav aria-label="Views" style="display:flex;gap:8px;flex-wrap:wrap">{nav}</nav>{body}'
            f'<footer class="muted" style="display:flex;flex-wrap:wrap;justify-content:space-between;gap:12px">'
            f'<span>Built daily from public GitHub data and the run log. Cost figures are estimates. '
            f'<a href="data.json">Download the data</a>.</span>'
            f'<a href="https://github.com/{e(a["repo"])}">github.com/{e(a["repo"])}</a></footer></main>' + observe.JS + '</body></html>')


def _tiles(items, big_color="#e8e4dc"):
    e = html.escape
    return '<div class="grid4">' + "".join(
        f'<div class="tile" style="border-top:6px solid #7bc85a"><span class="k">{e(d["name"])}</span>'
        f'<span class="big" style="color:{big_color}">{e(str(d["value"]))}</span><span>{e(d["detail"])}</span>'
        f'<span style="color:#a6e08a;font-weight:600">{e(d.get("why", ""))}</span></div>' for d in items) + "</div>"


def _stats(items) -> str:
    """The DORA measures as stat cards: a figure, a delta chip that knows which way is good, a trend."""
    return stats.stat_group([
        stats.stat_card(m["name"], m["value"], delta=m.get("delta"), delta_label=m.get("delta_label", "vs last week"),
                        delta_format=m.get("delta_format", "percent"), good=m.get("good", "up"),
                        trend=m.get("trend"), trend_style=m.get("trend_style", "line"), trend_unit=m.get("trend_unit", ""),
                        hint=m["detail"], why=m.get("why", ""))
        for m in items])


def _uptime_section(u: dict, title: str) -> str:
    """The status strip: the whole factory, its incidents, then a row for each job."""
    e = html.escape
    if not u:
        return ""
    pct = lambda v: "n/a" if v is None else f"{v * 100:.2f}%"
    out = (f'<section class="panel"><div style="display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap">'
           f'<h2 style="display:flex;align-items:center;gap:10px">{e(title)} {stats.status_chip(u["today"])}</h2>'
           f'<span><b>{pct(u["uptime"])}</b> <span class="muted">of runs worked, {u["incident_count"]} incident{"" if u["incident_count"] == 1 else "s"}</span></span></div>'
           + stats.strip(u["days"])
           + f'<div style="display:flex;justify-content:space-between" class="muted"><span>{e(u["first"])}</span><span>Today</span></div>')
    if u["incidents"]:
        out += '<div style="border-top:1px solid #3a3b3f;padding-top:6px">' + "".join(
            f'<div class="incident">{stats.status_chip(i["status"])}<span class="muted">{e(i["label"])}</span><span>{e(i["title"])}'
            + (f' <span class="muted">· that day {pct(i["day_uptime"])}</span>' if i["day_uptime"] is not None else "") + "</span></div>"
            for i in u["incidents"]) + "</div>"
    out += "".join(f'<div class="uprow"><span style="display:flex;align-items:center;gap:8px">'
                   f'<i style="width:10px;height:10px;border-radius:50%;background:{stats.STATUS[r["today"]][0]};display:inline-block"></i>'
                   f'<strong>{e(r["job"])}</strong> <span class="muted">{r["runs"]} run{"" if r["runs"] == 1 else "s"}</span></span>{stats.strip(r["days"], True)}<b>{pct(r["uptime"])}</b></div>'
                   for r in u["rows"])
    return out + "</section>"


def render_exec(a: dict, d: dict) -> str:
    e = html.escape
    s_exec = a.get("exec", {})
    body = (f'<header style="display:flex;flex-direction:column;gap:10px"><p class="k" style="color:#f5a742;margin:0">Executive view · {e(a["title"])}</p>'
            f'<h1>{e(s_exec.get("headline", "Is the factory humming?"))}</h1>'
            f'<p style="margin:0;font-size:19px;line-height:1.5;color:#d4cfc5;max-width:940px">{e(s_exec.get("summary", a["tagline"]))}</p>'
            f'<p class="muted">Status: <strong style="color:#e8e4dc">{e(a["status"])}</strong></p></header>'
            '<section class="panel"><h2>Delivery performance: the four DORA measures</h2>' + _stats(d["dora"]) + "</section>"
            + _uptime_section(d.get("uptime", {}), "The factory's jobs")
            + '<section class="panel"><h2>The business case</h2>' + stats.stat_group([
                stats.stat_card(b["name"], b["value"], trend=b.get("trend"), trend_unit=b.get("trend_unit", ""),
                                good=b.get("good", "up"), hint=b["detail"], target=b.get("target"))
                for b in d["business"]]) + "</section>")
    controls = s_exec.get("controls", [])
    if controls:
        body += '<section class="panel"><h2>Controls: why it\'s safe to let agents build</h2>' + "".join(
            f'<div class="row" style="flex-direction:column;gap:2px"><strong>{e(c[0])}</strong><span class="muted">{e(c[1])}</span></div>'
            for c in controls) + "</section>"
    if s_exec.get("meaning"):
        body += (f'<section class="panel" style="background:#2a2620;border-color:#5a4a2c"><h2>{e(s_exec.get("meaning_title", "What this means"))}</h2>'
                 f'<p style="margin:0;font-size:16px;line-height:1.5;color:#d4cfc5">{e(s_exec["meaning"])}</p></section>')
    if s_exec.get("byline"):
        body += f'<p class="muted">{e(s_exec["byline"])}</p>'
    return _page(a, "executive view", "index.html", body)


def _spend_section(sp: dict) -> str:
    """Token spend: by day and model with the budget, the models as a table, tokens by kind, and how runs
    flow from job to model to outcome. Says plainly how many runs logged tokens at all."""
    e = html.escape
    colors = {m["name"]: stats.SERIES[i % 6] for i, m in enumerate(sp["models"])}
    cover = f'{sp["logged"]} of {sp["runs"]} runs logged their tokens'
    head = ('<section class="panel"><h2>Token spend, last 14 days</h2>'
            + stats.stat_card("At public API rates", f'${sp["total"]:,.2f}', delta=sp["delta"], delta_label="vs the 14 days before",
                              good="down", hint=cover + ". Runs without tokens count as $0, so this is a floor.", size="lg"))
    series = [{"name": m["name"], "color": colors[m["name"]], "values": [round(v, 2) for v in sp["by_model"][m["name"]]]} for m in sp["models"]]
    bars = stats.stacked_bars(sp["labels"], series, title="Spend by day", money=True, budget=sp["budget_daily"],
                              budget_label=f'Budget ${sp["budget_daily"]:,.0f}/day' if sp["budget_daily"] else "")
    head += stats.legend([(m["name"], colors[m["name"]], f'${m["usd"]:,.2f}') for m in sp["models"]]) + bars
    head += stats.model_table([dict(m, color=colors[m["name"]]) for m in sp["models"]]) + "</section>"
    kc = dict(zip([k for k, _ in KINDS], [stats.SERIES[0], stats.SERIES[2], stats.SERIES[5], stats.SERIES[1]]))
    total_tok = sum(sp["tokens"].values())
    kinds = ('<section class="panel"><h2>Tokens by kind</h2>'
             f'<div class="sc-v"><span class="sc-n">{e(stats.compact(total_tok))}</span><span class="sc-u">tokens</span>'
             + (f'<span class="chip" style="color:#7bc85a;background:#7bc85a22">{round(sp["cached_share"] * 100)}% cached</span>' if sp["cached_share"] is not None else "")
             + f'<span class="sc-u">{e(sp["labels"][0])} to {e(sp["labels"][-1])}</span></div>'
             + stats.legend([(n, kc[k], stats.compact(sp["tokens"][k])) for k, n in KINDS])
             + stats.split_bar([(n, kc[k], sp["tokens"][k]) for k, n in KINDS], says=f"{stats.compact(total_tok)} tokens by kind")
             + stats.stacked_bars(sp["labels"], [{"name": n, "color": kc[k], "values": sp["kinds"][k]} for k, n in KINDS], title="Tokens by day", height=260)
             + '<p class="muted">Cache reads cost a twentieth of fresh input: a high cached share is the cheap way to run.</p></section>')
    jobs = sp["jobs"]
    outs = [o for o in ("Done", "Failed") if any(l[1] == o for l in sp["flows"])]
    jc = {j: stats.SERIES[i % 6] for i, j in enumerate(jobs)}
    fails = sum(l[2] for l in sp["flows"] if l[1] == "Failed")
    flows = ('<section class="panel"><h2>Runs by job, model and outcome</h2>'
             f'<div class="sc-v"><span class="sc-n">{sp["runs"]:,}</span><span class="sc-u">runs</span>'
             + (f'<span class="chip" style="color:#e0685a;background:#e0685a22">{fails} failed</span>' if fails else '<span class="chip" style="color:#7bc85a;background:#7bc85a22">none failed</span>')
             + "</div>" + stats.legend([(j, jc[j], "") for j in jobs])
             + stats.sankey([("Job", jobs), ("Model", [m["name"] for m in sp["models"]]), ("Outcome", outs)], sp["flows"],
                            dict(jc, **colors, Done="#7bc85a", Failed="#e0685a"), width=1200, height=max(280, 40 * len(jobs) + 60))
             + '<p class="muted">One model for every job today. The next step is the right model for each job: the cheap ones for triage and checks.</p></section>')
    return head + kinds + flows


def render_engine(a: dict, d: dict) -> str:
    e = html.escape
    body = ('<header><p class="k" style="color:#f5a742;margin:0">The engine room</p><h1>How the factory actually runs</h1>'
            '<p class="muted" style="font-size:17px;max-width:860px">For engineers who want to know why. Follow one change, '
            'read the failures, question the rules, and propose the next experiment.</p></header>')
    if d["journeys"]:
        j = d["journeys"][0]
        colors = ["#e8c547", "#7bc85a", "#7bc85a", "#7bc85a", "#8fa3c7"]
        hs = [st["h"] or 0 for st in j["steps"]]
        tot = sum(hs) or 1
        bar = "".join(f'<div style="flex:{max(h / tot, 0.01):.4f} 1 0;background:{c};border-right:2px solid #17181a;min-width:6px"></div>'
                      for h, c in zip(hs, colors))
        legend = "".join(f'<div style="border-left:6px solid {c};padding:6px 10px"><strong>{e(st["step"])}</strong><br>'
                         f'<span class="big" style="font-size:22px">{e(_dur(st["h"]))}</span></div>'
                         for st, c in zip(j["steps"], colors))
        slow = d["slowest_stage"]
        body += (f'<section class="panel"><h2>The journey of one change: #{j["number"]} {e(j["title"])}</h2>'
                 f'<p class="muted">Reported to released: {e(_dur(j["total_h"]))}</p>'
                 f'<div style="display:flex;height:40px;border:2px solid #44464b">{bar}</div><div class="grid6">{legend}</div>'
                 '<h2 style="font-size:18px">Median of each step, last ' + str(len(d["journeys"])) + ' changes</h2><div class="grid6">' + "".join(
                     f'<div class="tile"><span class="k">{e(m["step"])}</span><span class="big" style="font-size:24px">{e(m["median"])}</span></div>'
                     for m in d["stage_medians"]) + "</div>"
                 + (f'<p class="muted" style="background:#2a2620;border:1px solid #5a4a2c;padding:12px 14px;color:#d4cfc5">'
                    f'Be curious: the slowest step is "{e(slow["step"])}", a median of {e(slow["median"])}.</p>' if slow else "")
                 + "</section>")
    runs = [o for o in a["log_recent"] if o.get("kind", "run") == "run"][-15:]
    def tokens_of(o):   # (Python 3.9: no nested quotes inside f-strings)
        t = o.get("tokens")
        return f"{sum(v for v in t.values() if isinstance(v, (int, float))):,}" if isinstance(t, dict) else ""

    rows = "".join(f'<tr><td class="mono">{e(o["at"][5:16].replace("T", " "))}</td><td>{e(str(o.get("job", "")))}</td>'
                   f'<td>{"ok" if o.get("ok") else "failed"}</td><td>{e(str(o.get("minutes", "")))}</td>'
                   f'<td>{e(tokens_of(o))}</td><td>{e(str(o.get("did", "")))}</td></tr>' for o in reversed(runs))
    c = d["cost"]
    cost_rows = [("Runs with tokens logged", str(c["logged_runs"])), ("At public API rates", f'${c["api_usd"]:,.2f}' if c["api_usd"] else "logging starts"),
                 ("Per shipped change (API)", f'${c["per_change_api"]:,.2f}' if c["per_change_api"] else "n/a"),
                 ("Cache reads, share of tokens", f'{round(c["cache_share"] * 100)}%' if c["cache_share"] is not None else "n/a")]
    cost_rows += [(f"Job: {k}", f'{v["runs"]} runs, ${v["usd"]:,.2f}') for k, v in sorted(c["by_job"].items())]
    body += observe.render_trace(d.get("journeys", []), _dur)
    if d.get("states"):
        body += observe.render_state_machine(d["states"])
    if d.get("guardrails") is not None:
        body += observe.render_guardrails(d["guardrails"])
    if d.get("log_tail"):
        body += observe.render_log_tail(d["log_tail"])
    if d.get("spend"):
        body += _spend_section(d["spend"])
    body += ('<div class="two"><section class="panel"><h2>Run timeline</h2><p class="muted">From the run log, newest first</p>'
             f'<div class="scroll"><table class="tbl"><tr><th>When UTC</th><th>Job</th><th>Result</th><th>Min</th><th>Tokens</th><th>Did</th></tr>{rows}</table></div></section>'
             '<section class="panel"><h2>Cost and efficiency</h2>' + "".join(
                 f'<div class="row"><span>{e(k)}</span><strong>{e(v)}</strong></div>' for k, v in cost_rows) + "</section></div>")
    body += ('<section class="panel"><h2>Failure library</h2><p class="muted">Blameless: what happened, why, and what now catches its whole kind. '
             '"[open]" is an invitation to write it up.</p><div class="grid4">' + "".join(
                 f'<article class="tile"><span class="k">{e(f["level"])} · {e(f["date"])}</span><strong>{e(f["title"])}</strong>'
                 f'<span class="muted"><strong>Why:</strong> {e(f["why"])}</span><span style="color:#a6e08a"><strong>Now caught by:</strong> {e(f["fix"])}</span></article>'
                 for f in d["failures"]) + "</div></section>")
    tests = d["tests"]
    chart = ""
    if tests:
        vals = [t["checks"] for t in tests]
        grew = (vals[-1] - vals[0]) / vals[0] if vals[0] else None
        chart = stats.chart([t["day"][5:] for t in tests], vals, kind="area", title="Checks in the test suite",
                            headline=f"{vals[-1]:,}", unit="checks", delta=grew, delta_label=f"in {len(vals)} days", height=200)
    body += ('<div class="two"><section class="panel"><h2>Rulebook history</h2><p class="muted">A rule that never catches anything is a candidate to drop.</p>' + "".join(
        f'<div class="row" style="flex-direction:column;gap:2px"><span><span style="color:#f5a742;font-weight:700">{e(r["date"])}</span> {e(r["rule"])}</span>'
        f'<span class="muted">Caught since: {e(r["caught"])}</span></div>' for r in d["rules"]) + '</section>'
        '<section class="panel"><h2>Tests against bugs</h2><p class="muted">Checks in the test suite, end of each day</p>'
        f'{chart or "<p class=muted>No data</p>"}</section></div>')
    body += '<section class="panel"><h2>Experiment log</h2><p class="muted">From the daily factory review: saw, changed, measured.</p>'
    if not d["experiments"]:
        body += '<p class="muted">None logged yet.</p>'
    body += '<div class="grid4">' + "".join(
        f'<div class="tile"><span class="k" style="color:#f5a742">{e(str(x.get("state", "proposed")))}</span>'
        f'<span><strong>Saw:</strong> {e(str(x.get("saw", "")))}</span><span><strong>Change:</strong> {e(str(x.get("change", "")))}</span>'
        f'<span><strong>Measure:</strong> {e(str(x.get("measure", "")))}</span>'
        + (f'<span style="color:#a6e08a"><strong>Result:</strong> {e(str(x["result"]))}</span>' if x.get("result") else "") + "</div>"
        for x in d["experiments"]) + "</div></section>"
    body += ('<section class="panel" style="background:#2a2620;border-color:#5a4a2c"><h2>Open data: ask your own question</h2>'
             '<p style="margin:0;color:#d4cfc5">Every number on these pages comes from one file, rebuilt daily. '
             '<a href="data.json">Download data.json</a>, check a number, or find a pattern we missed, then open an issue.</p></section>')
    return _page(a, "engine room", "engine.html", body)


def build(folder: str | Path, out_dir: str | Path, repo_dir: str | Path | None = None,
          now: datetime | None = None) -> dict:
    data = load(folder)
    a = analyze(data, now=now, checks=static_checks(repo_dir))
    a["exec"] = data["settings"].get("exec", {})
    d = deeper(data, a, now=now, repo_dir=repo_dir)
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    floor = render(a)
    nav = '<nav aria-label="Views" style="display:flex;gap:8px;flex-wrap:wrap"><a class="tab" href="index.html">Executive view</a><span class="tab on">Factory floor</span><a class="tab" href="engine.html">Engine room</a></nav>'
    floor = floor.replace('<main class="wrap">', '<main class="wrap">' + nav, 1).replace(
        "</style>", ".tab{padding:9px 14px;border:2px solid #44464b;text-decoration:none;font-size:15px}.tab.on{border-color:#f5a742;color:#f5a742}</style>", 1)
    (out / "floor.html").write_text(floor, encoding="utf-8")
    (out / "index.html").write_text(render_exec(a, d), encoding="utf-8")
    (out / "engine.html").write_text(render_engine(a, d), encoding="utf-8")
    (out / "data.json").write_text(json.dumps(dict(a, **d), indent=1, default=str), encoding="utf-8")
    return dict(a, **d)
