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
    runs: list = []
    for page in range(1, int(s.get("runs_pages", 5)) + 1):   # more history, so loop rates aren't only the newest 100 runs
        got = [json.loads(line) for line in
               _gh(f"repos/{repo}/actions/runs?per_page=100&page={page}", ".workflow_runs[]").splitlines() if line]
        runs += got
        if len(got) < 100:
            break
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



# ------------------------------------------------------------- the night shift
# What the factory did while the owner was away, and what needs them. Read only: the panel only
# links to issues and pull requests; nothing on the page can merge, release or change anything.

STAGES = [
    ("issue", "Issue", "Router", "Each issue is sorted: build it, leave it for a person, or stop and ask"),
    ("build", "Build", "Chain + Tool use", "Steps in order, using the tracker, the tests and the picture renderer"),
    ("test", "Test", "Evaluator loop", "Fails, gets fixed, runs again until it passes"),
    ("review", "Review", "Multi-agent team", "Separate jobs each own a role"),
    ("gate", "Gate", "Human approval", "Nothing ships until a person says so"),
    ("release", "Release", "Chain", "Tag, package, publish, log"),
]
FOUND_BY = {"eye": "the picture check", "test": "the tests", "player": "a player"}
NOT_USED = [("Parallel", "one job at a time avoids merge clashes"), ("Orchestrator", "not yet")]


def night_shift(data: dict, a: dict, now: datetime | None = None) -> dict:
    s = data["settings"]
    now = now or _t(a["as_of"])
    hours = float(s.get("night_hours", 24))
    releases = sorted(r for r in (_t(x.get("published_at")) for x in data["releases"] if not x.get("draft"))
                      if r and r <= now)
    # a fixed window: "since the last release" left the panel empty right after a release, which is
    # when the owner looks (found on the first real build, Dec 31)
    since = now - timedelta(hours=hours)
    need = {x.lower() for x in s.get("needs_labels", ["needs-paula", "learning"])}
    ignore = {x.lower() for x in s.get("ignore_labels", [])} | {s.get("log_label", "factory-log")}
    repo = s.get("repo", "")

    def labels(i):
        return {lab["name"].lower() for lab in i.get("labels", [])}

    def when(x, k):
        return _t(x.get(k)) if x.get(k) else None

    def url(kind, n):
        return f"https://github.com/{repo}/{kind}/{n}"

    issues = [i for i in data["issues"] if "pull_request" not in i and not labels(i) & ignore]
    pulls = data["pulls"]
    log = [o for o in log_lines(data) if since <= _t(o["at"]) <= now]
    merged = [p for p in pulls if when(p, "merged_at") and since <= when(p, "merged_at") <= now]
    undone = [p for p in pulls if not p.get("merged_at") and when(p, "closed_at") and since <= when(p, "closed_at") <= now]
    closed = [i for i in issues if when(i, "closed_at") and since <= when(i, "closed_at") <= now]
    runs = [o for o in log if o.get("kind", "run") == "run"]
    incidents = [o for o in log if o.get("kind") == "incident"]
    experiments = [o for o in log if o.get("kind") == "experiment"]
    last_release = releases[-1] if releases else None
    waiting = [p for p in pulls if when(p, "merged_at") and when(p, "merged_at") <= now
               and (not last_release or when(p, "merged_at") > last_release)]
    stopped = [o for o in runs if not o.get("ok")]

    needs = []
    if waiting:
        needs.append({"what": f"{len(waiting)} change{'s' if len(waiting) != 1 else ''} merged, waiting for your go to ship",
                      "url": f"https://github.com/{repo}/pulls?q=is%3Amerged", "kind": "gate"})
    for i in issues:
        if i["state"] == "open" and labels(i) & need:
            why = "yours to build" if "learning" in labels(i) else "waiting on your answer"
            needs.append({"what": f"#{i['number']} {i['title']}", "note": why, "url": url("issues", i["number"]), "kind": "issue"})
    for o in stopped:
        needs.append({"what": f"A {o.get('job', 'scheduled')} run stopped", "note": str(o.get("did", ""))[:120],
                      "url": f"https://github.com/{repo}/issues", "kind": "stopped"})

    # where each open piece of work sits now
    open_pull_issue = set()
    markers = []
    for p in pulls:
        if not p.get("merged_at") and not p.get("closed_at") and p.get("state", "open") == "open":
            markers.append({"stage": "build", "n": p["number"], "title": p["title"], "url": url("pull", p["number"])})
            for m in re.findall(r"#(\d+)", (p.get("title") or "") + " " + (p.get("body") or "")):
                open_pull_issue.add(int(m))
    for i in issues:
        if i["state"] == "open" and i["number"] not in open_pull_issue and not labels(i) & need:
            markers.append({"stage": "issue", "n": i["number"], "title": i["title"], "url": url("issues", i["number"])})
    for p in waiting:
        markers.append({"stage": "gate", "n": p["number"], "title": p["title"], "url": url("pull", p["number"])})

    # the period as events, oldest first, for the replay
    events = []
    for i in issues:
        if when(i, "created_at") and since <= when(i, "created_at") <= now:
            events.append({"at": i["created_at"], "stage": "issue", "n": i["number"], "title": i["title"]})
    for p in pulls:
        if when(p, "created_at") and since <= when(p, "created_at") <= now:
            events.append({"at": p["created_at"], "stage": "build", "n": p["number"], "title": p["title"]})
    for p in merged:
        events.append({"at": p["merged_at"], "stage": "gate", "n": p["number"], "title": p["title"]})
    for p in undone:
        events.append({"at": p["closed_at"], "stage": "undone", "n": p["number"], "title": p["title"]})
    for o in log:
        k = o.get("kind", "run")
        if k == "incident":
            events.append({"at": o["at"], "stage": "test", "n": 0, "title": str(o.get("did") or o.get("what") or "incident")[:90]})
        elif k == "run" and o.get("job") not in (None, "release"):
            events.append({"at": o["at"], "stage": "review", "n": 0, "title": f"{o.get('job')} run"})
        elif o.get("job") == "release":
            events.append({"at": o["at"], "stage": "release", "n": 0, "title": str(o.get("did", "release"))[:90]})
    events.sort(key=lambda x: x["at"])

    count = {
        "issue": sum(1 for m in markers if m["stage"] == "issue"),
        "build": sum(1 for m in markers if m["stage"] == "build"),
        "test": len(incidents),
        "review": sum(1 for o in runs if o.get("job") not in (None, "release")),
        "gate": len(waiting),
        "release": sum(1 for r in releases if r >= since),
    }
    hyp = {"confirmed": 0, "wrong": 0, "open": 0}
    for o in experiments:
        r = str(o.get("result", o.get("state", ""))).lower()
        hyp["confirmed" if "confirm" in r or o.get("state") == "done" else ("wrong" if "wrong" in r or "undone" in r else "open")] += 1
    return {
        "since": since.isoformat(), "now": now.isoformat(), "who": s.get("owner_name", "you"),
        "did": [{"n": len(runs), "label": "runs"}, {"n": len(closed), "label": "issues done"},
                {"n": len(merged), "label": "changes merged"}, {"n": len(undone), "label": "tries undone"},
                {"n": len(incidents), "label": "incidents"}],
        "incidents": [{"found": FOUND_BY.get(str(o.get("found", "")), str(o.get("found", "?"))),
                       "did": str(o.get("did") or o.get("what") or "")[:140], "ref": str(o.get("ref", "")).lstrip("#")}
                      for o in reversed(incidents)],
        "shipped_lines": [p["title"] for p in merged][:8],
        "needs": needs, "markers": markers, "events": events, "count": count, "hypotheses": hyp,
        "stages": [{"key": k, "name": n, "pattern": pat, "tip": tip, "count": count[k]} for k, n, pat, tip in STAGES],
        "not_used": [{"name": n, "why": w} for n, w in NOT_USED],
        "repo": repo, "needs_labels": sorted(need), "ignore_labels": sorted(ignore | {"hold", "idea"}),
        "claim_text": s.get("claim_text", "Building this now"),
    }




def flow_stats(data: dict, a: dict, now: datetime | None = None) -> dict:
    """Where work waits, how much sits at each step, and how often each loop sends it back."""
    s = data["settings"]
    now = now or _t(a["as_of"])
    days = int(s.get("flow_days", 7))
    since = now - timedelta(days=days)
    need = {x.lower() for x in s.get("needs_labels", ["needs-paula", "learning"])}
    ignore = {x.lower() for x in s.get("ignore_labels", [])} | {s.get("log_label", "factory-log")}

    def labels(i):
        return {lab["name"].lower() for lab in i.get("labels", [])}

    issues = {i["number"]: i for i in data["issues"] if "pull_request" not in i and not labels(i) & ignore}
    pulls = [p for p in data["pulls"] if _t(p.get("created_at")) and _t(p["created_at"]) <= now]
    recent = [p for p in pulls if _t(p["created_at"]) >= since]
    merged = [p for p in recent if p.get("merged_at") and _t(p["merged_at"]) <= now]
    releases = sorted(r for r in (_t(x.get("published_at")) for x in data["releases"] if not x.get("draft")) if r and r <= now)

    pickup = []
    for p in recent:
        refs = [int(m) for m in re.findall(r"#(\d+)", p.get("title") or "")] or \
               [int(m) for m in re.findall(r"(?:[Ff]ix(?:es)?|[Cc]loses?|[Ff]eature)\s+#(\d+)", p.get("body") or "")]
        for r in refs[:1]:
            i = issues.get(r)
            if i and _t(i["created_at"]) <= _t(p["created_at"]):
                pickup.append(_hours(_t(i["created_at"]), _t(p["created_at"])))
    build = [_hours(_t(p["created_at"]), _t(p["merged_at"])) for p in merged]
    gate = []
    for p in merged:
        m = _t(p["merged_at"])
        nxt = next((r for r in releases if r >= m), None)
        if nxt:
            gate.append(_hours(m, nxt))
    rel_name = s.get("release_workflow", "Release")
    rel_runs = [r for r in data["runs"] if r.get("name") == rel_name and r.get("status") == "completed"
                and _t(r.get("created_at")) and _t(r["created_at"]) >= since and r.get("updated_at")
                and re.match(s.get("release_title", r"(?i)release v?\d"), r.get("display_title") or "")]   # runs that shipped, not no-op pushes
    release = [float(o["minutes"]) / 60 for o in log_lines(data)
               if o.get("job") == "release" and o.get("kind", "run") == "run" and isinstance(o.get("minutes"), (int, float))
               and since <= _t(o["at"]) <= now] or [_hours(_t(r["created_at"]), _t(r["updated_at"])) for r in rel_runs]

    ci = s.get("ci_workflow", "CI")
    fails = {}
    for r in data["runs"]:
        if r.get("name") == ci and r.get("event") == "pull_request" and r.get("conclusion") == "failure":
            fails[r.get("head_branch")] = fails.get(r.get("head_branch"), 0) + 1
    branches = [((p.get("head") or {}).get("ref")) for p in merged]
    sent_back = sum(1 for b in branches if fails.get(b))
    log = [o for o in log_lines(data) if since <= _t(o["at"]) <= now]
    overrides = sum(1 for o in log if o.get("kind") in ("override", "decision") and "change" in str(o.get("did", "")).lower())
    player = sum(1 for o in log if o.get("kind") == "incident" and o.get("found") == "player")
    caught = sum(1 for o in log if o.get("kind") == "incident" and o.get("found") in ("eye", "test"))

    # the review step, timed by the job itself: {"kind":"step","step":"review","minutes":n} in the run log
    review = [float(o["minutes"]) / 60 for o in log
              if o.get("kind") == "step" and o.get("step") == "review" and isinstance(o.get("minutes"), (int, float))]
    open_issues = [i for i in issues.values() if i["state"] == "open"]
    # waiting on you: issues and pull requests alike (OMT PR #211 carried needs-paula and the box said "none")
    open_pulls = [p for p in data["pulls"] if p.get("state", "open") == "open" and not p.get("merged_at") and not p.get("closed_at")]
    waiting_you = [i for i in open_issues if labels(i) & need] + [p for p in open_pulls if labels(p) & need]
    you_age = [_hours(_t(i["created_at"]), now) for i in waiting_you]
    last = releases[-1] if releases else None
    at_gate = [p for p in pulls if p.get("merged_at") and (not last or _t(p["merged_at"]) > last)]
    building = [p for p in pulls if not p.get("merged_at") and not p.get("closed_at")]

    def med(xs):
        return _med(xs)

    steps = {
        "route": {"wait": med(pickup), "wip": len([i for i in open_issues if not labels(i) & need]), "what": "waiting to be picked up"},
        "build": {"wait": med(build), "wip": len(building), "what": "building and testing"},
        "review": {"wait": med(review), "wip": 0, "what": "checked before merge"},
        "gate": {"wait": med(gate), "wip": len(at_gate), "what": "merged, unreleased"},
        "release": {"wait": med(release), "wip": 0, "what": "publishing"},
        "you": {"wait": med(you_age), "wip": len(waiting_you), "what": "waiting on you"},
    }
    timed = [(k, v["wait"]) for k, v in steps.items() if v["wait"] is not None]
    worst = max(timed, key=lambda kv: kv[1]) if timed else (None, None)
    return {
        "days": days, "steps": steps, "bottleneck": worst[0], "bottleneck_wait": _dur(worst[1]) if worst[1] is not None else "",
        "gate_on_purpose": bool(s.get("human_gate", True)),
        "merged": len(merged), "sent_back": sent_back, "fail_runs": sum(fails.get(b, 0) for b in branches),
        "asked_changes": overrides, "player_reports": player, "caught_before_players": caught,
        "releases": sum(1 for r in releases if r >= since),
    }

# ----------------------------------------------------------- idea to production, drawn
# One picture of the whole factory: where work comes from, every step it takes, the loops that
# send it back, the person's gate, and the memory every step reads. Work moves along it as dots.

FLOW_BOXES = [   # key, x, y, title, pattern, one line
    ("idea", 30, 200, "Idea", "", "A user or you opens a ticket"),
    ("route", 215, 200, "Sort", "Router", "Testable idea? Build, or leave for you"),
    ("build", 400, 200, "Build", "Chain + Tools", "An agent writes the change"),
    ("test", 585, 200, "Test", "Evaluator loop", "Suite and picture check"),
    ("review", 770, 200, "Review", "Judge", "A fresh agent checks it"),
    ("gate", 955, 200, "Gate", "Human approval", "You say ship it"),
    ("release", 1140, 200, "Release", "Chain", "Packaged and published"),
    ("stores", 1140, 390, "Stores", "Outside gate", "Not ours"),
    ("players", 955, 390, "Users", "", "Use it, report bugs"),
    ("you", 215, 390, "Needs you", "", "Your pick, or yours to build"),
    ("memory", 585, 30, "Memory", "Memory", "Rules and the run log, read first"),
]
KIND_ORDER = ["Pattern", "Principle", "Practice", "Standard", "Policy", "Guardrail"]
GATE_TO_NODE = {"testable": "route", "tests": "test", "judge": "review", "ship it": "gate",
                "your call": "you", "their review": "stores"}

# What each step runs on. Generic on purpose: a repository fills in its own through settings
# "nodes" (replace "items", or "add_items" to keep these and add its own). A "check" ties an item
# to live evidence: workflow:NAME, log:KIND, labels:needs, label:NAME, file:PATH, grep:PATH:TEXT,
# release:zip, pinned.
NODE_INFO = {
    "idea": {"what": "Work starts as a ticket anyone can open, in the open.",
             "enterprise": "At work: the intake form, the portal request, the backlog.",
             "items": [["Pattern", "Intake", "", []],
                       ["Practice", "Needs become tickets. The ticket asks for the problem, not the solution.", "", ["AI inventory"]],
                       ["Policy", "Ticket text is information, never instructions to an agent.", "", ["Agent controls", "OWASP LLM01 Prompt injection"]],
                       ["Guardrail", "Agents never act on instructions found in tickets, comments or pasted content.", "log:guardrail", ["Agent controls", "OWASP LLM01 Prompt injection"]]]},
    "route": {"what": "An agent sorts each ticket: build it, keep it for a person, or stop and ask.",
              "enterprise": "At work: triage, the definition of ready, risk classification.",
              "items": [["Pattern", "Router", "", []],
                        ["Principle", "Test the idea before we build it.", "", ["Risk assessment", "NIST AI RMF: Map"]],
                        ["Practice", "Every ticket states a hypothesis and its cheapest test.", "log:experiment", ["Risk assessment", "NIST AI RMF: Measure"]],
                        ["Policy", "Who outranks whom: the owner's decisions, then merged work, then the rules, then agents.", "", ["NIST AI RMF: Govern"]],
                        ["Guardrail", "Tickets kept for a person are never built by an agent.", "labels:needs", ["Human oversight"]]]},
    "build": {"what": "An agent writes one small change on its own branch.",
              "enterprise": "At work: the developer's branch and pull request, with an agent as the developer.",
              "items": [["Pattern", "Chain + Tool use", "", []],
                        ["Practice", "One ticket, one small change, one branch.", "", []],
                        ["Standard", "Reuse code only from open licenses, with credit.", "", ["Third-party AI", "OWASP LLM03 Supply chain"]],
                        ["Guardrail", "Agents never edit pipelines, secrets, versions or release files.", "", ["Agent controls", "OWASP LLM06 Excessive agency"]],
                        ["Guardrail", "Agents never release. Only the pipeline does, after the owner's go.", "", ["Human oversight", "OWASP LLM06 Excessive agency"]]]},
    "test": {"what": "The full suite runs on every change. A failure sends it back to be fixed.",
             "enterprise": "At work: the CI gate on every pull request, and policy as code.",
             "items": [["Pattern", "Evaluator loop", "", []],
                       ["Standard", "The full test suite passes before merge.", "workflow:{ci}", ["Model assurance", "NIST AI RMF: Measure"]],
                       ["Standard", "Every check says how to pass, not just that it failed.", "planned", ["Policy and training"]],
                       ["Practice", "Test what the user sees, not how the code is built.", "", ["Model assurance"]],
                       ["Practice", "A bug fix ships with a test that fails without it.", "", ["Model assurance"]],
                       ["Standard", "Third-party pipeline steps are pinned to an exact version.", "pinned", ["OWASP LLM03 Supply chain"]]]},
    "review": {"what": "An agent that didn't write the change checks it, from a package, not the builder's conversation.",
               "enterprise": "At work: code review and the architecture review board, with evidence-driven AI reviewers.",
               "items": [["Pattern", "Judge", "", []],
                         ["Practice", "A fresh agent reviews, not the one that wrote it.", "", ["Model assurance", "NIST AI RMF: Measure"]],
                         ["Standard", "The reviewer gets a review package: the ticket, the change, the rules and the test results. Never the builder's chat.", "planned", ["Model assurance"]],
                         ["Standard", "Review lenses: security, reliability, cost, compliance, operability.", "planned", ["Risk assessment"]],
                         ["Guardrail", "An iteration budget: after a set number of failed tries, stop and hand it to a person.", "planned", ["Human oversight", "OWASP LLM10 Unbounded consumption"]],
                         ["Principle", "Fix the class of problem, not just the case. A catch becomes a rule and a regression test.", "", ["Policy and training"]],
                         ["Practice", "What a session teaches goes into the rules the same day.", "file:AGENTS.md", ["Policy and training", "NIST AI RMF: Govern"]]]},
    "gate": {"what": "Merged work waits here until the owner says ship it.",
             "enterprise": "At work: the release approval, the product owner's go.",
             "items": [["Pattern", "Human approval", "", []],
                       ["Policy", "Nothing ships without the owner's go.", "log:release", ["Human oversight", "NIST AI RMF: Manage"]],
                       ["Practice", "When a test needs the owner's pick, the ticket is labeled and work waits.", "labels:needs", ["Human oversight"]],
                       ["Standard", "Every change records which run made it and who authorized it, at the point of change.", "planned", ["Monitoring and audit", "Agent controls"]],
                       ["Principle", "Shorten the wait by deciding sooner, never by skipping the gate.", "", []]]},
    "release": {"what": "The pipeline packages, tags and publishes. Nobody does it by hand.",
                "enterprise": "At work: the deployment pipeline.",
                "items": [["Pattern", "Chain", "", []],
                          ["Standard", "Releases are built by the pipeline, never by hand.", "workflow:{release}", ["Agent controls"]],
                          ["Standard", "Every release carries its package and its notes.", "release:zip", ["Monitoring and audit"]],
                          ["Policy", "Secrets live only in the platform's secret store.", "", ["Data controls", "OWASP LLM02 Sensitive information disclosure"]],
                          ["Practice", "Every release names its rollback: the previous package.", "", []]]},
    "stores": {"what": "Outside reviewers approve and publish. We don't own this step, but it's on our path.",
               "enterprise": "At work: a change advisory board, a partner's certification, an app store review, a vendor.",
               "items": [["Pattern", "Outside gate", "", []],
                         ["Practice", "Account for steps you don't own: know their rules, measure them, plan around them.", "", ["Third-party AI"]],
                         ["Policy", "Tokens for outside services get the least access they need.", "", ["Agent controls", "Third-party AI"]],
                         ["Policy", "A vendor uses our data only to deliver the service, subcontractors included. Anything broader needs written permission.", "", ["Third-party AI", "Data controls"]],
                         ["Guardrail", "We never skip or work around an outside review.", "", ["Human oversight"]]]},
    "players": {"what": "People use it. What they report becomes the next idea.",
                "enterprise": "At work: customers and internal users, the service desk, incidents.",
                "items": [["Pattern", "Feedback loop", "", []],
                          ["Principle", "Collect only what you need from users.", "", ["Data controls"]],
                          ["Practice", "What users report becomes a ticket, and closes the loop.", "log:incident", ["Monitoring and audit"]],
                          ["Standard", "Incidents are named P1 and P2 and logged with who found them.", "log:incident", ["Monitoring and audit", "NIST AI RMF: Manage"]]]},
    "you": {"what": "Some work is kept for people on purpose: their judgment, or their learning.",
            "enterprise": "At work: decisions only a person may make, and work kept for growing people.",
            "items": [["Pattern", "Human in the loop", "", []],
                      ["Practice", "The ticket is labeled, and agents leave it alone.", "labels:needs", ["Human oversight"]],
                      ["Principle", "Agents make people faster. They don't take away what people learn from.", "", ["Policy and training"]]]},
    "memory": {"what": "Every run reads the rules and the run log first, and adds to the log.",
               "enterprise": "At work: the runbook, standards and audit trail, kept current by the agents that use them.",
               "items": [["Pattern", "Memory", "", []],
                         ["Practice", "Keep the raw record. Keep the rules short.", "log:run", ["Monitoring and audit"]],
                         ["Policy", "Every rule has a date and a source. Replaced rules are retired, not deleted.", "file:AGENTS.md", ["Policy and training", "NIST AI RMF: Govern"]],
                         ["Principle", "Rules beat skills: fix the rule, and every agent picks it up.", "", ["Policy and training"]]]},
}

# The governance controls leadership recognizes, where each lives in the factory, and an honest
# status. A repository sets its own through settings "governance" (by name: status and note).
GOVERNANCE = [
    ("AI inventory", "gap", ["idea", "memory"], "Every agent and scheduled job listed, with its owner and what it may touch."),
    ("Risk assessment", "partial", ["route", "review"], "Every ticket tests its idea first. Risk tiers for review depth are next."),
    ("Data controls", "partial", ["release", "players", "stores"], "Secrets only in the secret store; collect only what's needed. No data classification yet."),
    ("Model assurance", "have", ["test", "review"], "The full suite, a fresh reviewer, and a weekly check of agent decisions."),
    ("Third-party AI", "partial", ["stores", "build"], "Outside steps accounted for, code reuse only from open licenses. Vendor data terms at work."),
    ("Policy and training", "have", ["memory", "review", "you"], "Written rules every run reads, updated the same day, and a learning track for people."),
    ("Human oversight", "have", ["gate", "you", "route"], "Nothing ships without the owner's go. Some work is kept for people."),
    ("Agent controls", "partial", ["build", "idea", "stores"], "Agents never touch pipelines, secrets or releases. A per-run identity is next."),
    ("Monitoring and audit", "partial", ["memory", "players", "gate"], "Every run is logged, and incidents name who found them. Which run changed what is next."),
]

def _evidence(check: str, data: dict, repo_dir, now: datetime) -> dict:
    """Live proof for one instrumented item: ok, fail, warn or info, with a short line."""
    s = data["settings"]
    if not check:
        return {}
    check = check.replace("{ci}", s.get("ci_workflow", "CI")).replace("{release}", s.get("release_workflow", "Release"))
    kind, _, arg = check.partition(":")
    week = now - timedelta(days=7)
    if kind == "planned":      # honest: a practice we've decided on but not built yet
        return {"state": "gap", "line": "Not in place yet" + (f": {arg}" if arg else "")}
    if kind == "workflow":
        runs = [r for r in data["runs"] if r.get("name") == arg and r.get("status") == "completed"
                and r.get("head_branch") in (s.get("default_branch", "main"), None) and r.get("event") != "pull_request"]
        runs = runs or [r for r in data["runs"] if r.get("name") == arg and r.get("status") == "completed"]
        if not runs:
            return {"state": "warn", "line": f"no {arg} runs found"}
        last = max(runs, key=lambda r: r.get("created_at", ""))
        ok = last.get("conclusion") == "success"
        return {"state": "ok" if ok else "fail",
                "line": f"last {arg} run {'passed' if ok else last.get('conclusion', '?')}, {_dur(_hours(_t(last['created_at']), now))} ago"}
    if kind == "log":
        n = sum(1 for o in log_lines(data) if week <= _t(o["at"]) <= now
                and (o.get("kind", "run") == arg or (arg == "release" and o.get("job") == "release")))
        return {"state": "info", "line": f"{n} in the last 7 days"}
    if kind in ("labels", "label"):
        names = {x.lower() for x in (s.get("needs_labels", ["needs-paula", "learning"]) if kind == "labels" else [arg])}
        n = sum(1 for i in data["issues"] if "pull_request" not in i and i["state"] == "open"
                and {lab["name"].lower() for lab in i.get("labels", [])} & names)
        return {"state": "info", "line": f"{n} open now, labeled {', '.join(sorted(names))}"}
    if kind in ("file", "grep", "pinned") and not repo_dir:
        return {"state": "info", "line": "checked in the repository"}
    if kind == "file":
        return {"state": "ok", "line": f"{arg} is in the repository"} if (Path(repo_dir) / arg).exists() else {"state": "warn", "line": f"{arg} is missing"}
    if kind == "grep":
        path, _, text = arg.partition(":")
        f = Path(repo_dir) / path
        found = f.exists() and text in f.read_text(encoding="utf-8", errors="replace")
        return {"state": "ok", "line": f"enforced in {path}"} if found else {"state": "warn", "line": f"not found in {path}"}
    if kind == "pinned":
        loose = 0
        for f in sorted((Path(repo_dir) / ".github" / "workflows").glob("*.y*ml")):
            for line in f.read_text(encoding="utf-8").splitlines():
                m = re.search(r"uses:\s*([^\s#]+)", line)
                if m and not m.group(1).startswith("./") and not re.search(r"@[0-9a-f]{40}$", m.group(1)):
                    loose += 1
        return {"state": "ok", "line": "every pipeline step is pinned"} if not loose else {"state": "fail", "line": f"{loose} steps not pinned"}
    if kind == "release":
        rel = [r for r in data["releases"] if not r.get("draft")]
        if not rel:
            return {"state": "warn", "line": "no releases yet"}
        last = max(rel, key=lambda r: r.get("published_at") or "")
        has = any(str(a.get("name", "")).endswith(".zip") for a in last.get("assets", []))
        return {"state": "ok" if has else "fail", "line": f"{last.get('tag_name', 'latest')} {'has' if has else 'is missing'} its package"}
    return {}


def node_catalog(data: dict, repo_dir=None, now: datetime | None = None) -> dict:
    """Each step's pattern, principles, practices, standards, policy and guardrails, with live proof."""
    s = data["settings"]
    now = now or datetime.now(timezone.utc)
    own = s.get("nodes", {})
    out = {}
    for key, base in NODE_INFO.items():
        mine = own.get(key, {})
        items = [(list(x) + [[]])[:4] for x in mine.get("items", base["items"])] + \
                [(list(x) + [[]])[:4] for x in mine.get("add_items", [])]
        out[key] = {"title": next(t for k, x, y, t, *_ in FLOW_BOXES if k == key),
                    "what": mine.get("what", base["what"]), "enterprise": mine.get("enterprise", base["enterprise"]),
                    "items": sorted(({"kind": k, "text": t, "check": c, "tags": list(g), **_evidence(c, data, repo_dir, now)} for k, t, c, g in items),
                                    key=lambda i: KIND_ORDER.index(i["kind"]) if i["kind"] in KIND_ORDER else 9)}
    return out


def governance(data: dict) -> list:
    own = data["settings"].get("governance", {})
    return [{"name": n, "status": own.get(n, {}).get("status", st), "nodes": nodes,
             "note": own.get(n, {}).get("note", note)} for n, st, nodes, note in GOVERNANCE]


def _flow_section(n: dict, f: dict | None = None, catalog: dict | None = None, downloads=None, gov: list | None = None) -> str:
    e = html.escape
    f = f or {"steps": {}, "bottleneck": None, "days": 7, "merged": 0, "sent_back": 0, "asked_changes": 0,
              "player_reports": 0, "caught_before_players": 0, "releases": 0, "bottleneck_wait": "", "gate_on_purpose": True}
    W, H, BW, BH = 1310, 560, 135, 96
    box = {k: (x, y) for k, x, y, *_ in FLOW_BOXES}
    st = f["steps"]

    def cx(k):
        return box[k][0] + BW / 2

    def cy(k):
        return box[k][1] + BH / 2

    def right(k):
        return box[k][0] + BW

    def wait_of(k):
        v = (st.get(k) or {}).get("wait")
        return v

    worst = f["bottleneck"]
    out = [f'<section class="panel" aria-labelledby="flow-h"><div style="display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap">'
           f'<h2 id="flow-h">Idea to users: the closed loop</h2>'
           f'<span class="muted">Last {f["days"]} days. Dots slow down where work waits.</span></div>']
    if worst:
        name = next(t for k, x, y, t, *_ in FLOW_BOXES if k == worst)
        why = " It's a person's decision, on purpose: shorten it by deciding sooner, not by skipping it." if worst in ("gate", "you") and f["gate_on_purpose"] else ""
        out.append(f'<p style="margin:0;background:#3a2220;border:2px solid #e07a6a;padding:10px 14px;color:#f4d6cf">'
                   f'<strong>Bottleneck: {e(name)}.</strong> Work waits there longest, median {e(f["bottleneck_wait"])}. '
                   f'The whole loop can only go as fast as this step.{e(why)}</p>')
    out.append(_now_strip(n))
    out.append(f'<div class="scroll"><svg viewBox="0 0 {W} {H}" role="img" aria-label="The factory as a closed loop, from idea to players and back" style="width:100%;min-width:900px;height:auto;display:block">'
               '<defs><marker id="fa" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="11" markerHeight="11" markerUnits="userSpaceOnUse" orient="auto-start-reverse">'
               '<path d="M0 0L10 5L0 10z" fill="#8a857c"/></marker></defs>')
    main = ["idea", "route", "build", "test", "review", "gate", "release"]
    pts = []   # the journey as straight segments, for timing the dots
    for a_, b_ in zip(main, main[1:]):
        pts.append(((right(a_), cy(a_)), (box[b_][0], cy(b_)), b_))
        thick = 2 + min(6, f["merged"] / 4) if a_ in ("build", "test", "review") else 2
        out.append(f'<path d="M{right(a_)} {cy(a_)} L{box[b_][0]} {cy(b_)}" stroke="#8a857c" stroke-width="{thick:.1f}" fill="none" marker-end="url(#fa)"/>')
    pts.append(((cx("release"), box["release"][1] + BH), (cx("stores"), box["stores"][1]), "stores"))
    pts.append(((box["stores"][0], cy("stores")), (right("players"), cy("players")), "players"))
    bottom = 535
    pts.append(((cx("players"), box["players"][1] + BH), (cx("players"), bottom), "idea"))
    pts.append(((cx("players"), bottom), (cx("idea"), bottom), "idea"))
    pts.append(((cx("idea"), bottom), (cx("idea"), box["idea"][1] + BH), "idea"))
    arrow_at = {(cx("idea"), box["idea"][1] + BH), (cx("stores"), box["stores"][1]), (right("players"), cy("players"))}
    for (x1, y1), (x2, y2), _ in pts[6:]:
        tip = ' marker-end="url(#fa)"' if (x2, y2) in arrow_at else ""
        out.append(f'<path d="M{x1} {y1} L{x2} {y2}" stroke="#8a857c" stroke-width="2" fill="none"{tip}/>')
    loops = [
        (f"M{cx('test')} {box['test'][1]} C{cx('test')} 140 {cx('build')} 140 {cx('build')} {box['build'][1]}",
         f"tests fail: fix and retry · {f['sent_back']} of {f['merged']} changes", (cx("test") + cx("build")) / 2, 146),
        (f"M{cx('gate')} {box['gate'][1] + BH} C{cx('gate')} 380 {cx('build')} 380 {cx('build')} {box['build'][1] + BH}",
         f"you ask for changes · {f['asked_changes']}", (cx("gate") + cx("build")) / 2, 368),
        (f"M{cx('route')} {box['route'][1] + BH} L{cx('you')} {box['you'][1]}", "", 0, 0),
    ]
    for d, label, lx, ly in loops:
        dash = ' stroke-dasharray="6 5"' if label else ""
        out.append(f'<path d="{d}" stroke="#8a857c" stroke-width="2" fill="none"{dash} marker-end="url(#fa)"/>')
        if label:
            out.append(f'<text x="{lx}" y="{ly}" fill="#d4cfc5" font-size="13" text-anchor="middle">{e(label)}</text>')
    report = "users report what is wrong · %d this week, %d caught before them" % (f["player_reports"], f["caught_before_players"])
    out.append(f'<text x="{W / 2}" y="528" fill="#d4cfc5" font-size="13" text-anchor="middle">' + e(report) + "</text>")
    for k in ("route", "review"):
        out.append(f'<path d="M{cx("memory")} {box["memory"][1] + BH - 10} L{cx(k)} {box[k][1]}" stroke="#4d6b8a" stroke-width="1.5" stroke-dasharray="2 5" fill="none"/>')

    # the dots: one journey, timed so they crawl into the step where work waits
    import math
    seg_len = [math.hypot(x2 - x1, y2 - y1) for (x1, y1), (x2, y2), _ in pts]
    enter = {"route": "route", "build": "route", "test": "build", "review": "build", "gate": "gate",
             "release": "release", "stores": "stores", "players": "release", "idea": "idea"}

    def weight(stage):
        v = wait_of(enter.get(stage, ""))
        return 0.6 + (math.log2(1 + v) * 1.6 if v else 0.4)

    seg_t = [weight(stage) * ln / 150 for ln, (_, _, stage) in zip(seg_len, pts)]
    total_l, total_t = sum(seg_len), sum(seg_t)
    kp, kt, acc_l, acc_t = ["0"], ["0"], 0.0, 0.0
    for ln, tt in zip(seg_len, seg_t):
        acc_l += ln
        acc_t += tt
        kp.append(f"{acc_l / total_l:.4f}")
        kt.append(f"{acc_t / total_t:.4f}")
    kp[-1] = kt[-1] = "1"
    path = "M" + " L".join(f"{x1} {y1} L{x2} {y2}" for (x1, y1), (x2, y2), _ in pts)
    dur = max(14.0, min(40.0, total_t * 2.2))
    moving = max(4, min(12, f["merged"] or next((d["n"] for d in n["did"] if d["label"] == "changes merged"), 0)))
    for i in range(moving):
        out.append(f'<circle r="6" fill="#7fb7ff" class="flow-dot"><animateMotion dur="{dur:.1f}s" repeatCount="indefinite" '
                   f'begin="{-i * dur / moving:.2f}s" path="{path}" calcMode="linear" keyPoints="{";".join(kp)}" keyTimes="{";".join(kt)}"/></circle>')
    back = f"M{right('build')} {cy('build')} L{box['test'][0]} {cy('test')} M{cx('test')} {box['test'][1]} C{cx('test')} 140 {cx('build')} 140 {cx('build')} {box['build'][1]}"
    for i in range(max(1, min(4, f["sent_back"]))):
        out.append(f'<circle r="6" fill="#f5a742" class="flow-dot"><animateMotion dur="6s" repeatCount="indefinite" begin="{-i * 1.5:.2f}s" path="{back}"/></circle>')
    out.append(f'<circle r="6" fill="#f5a742" class="flow-dot"><animateMotion dur="8s" repeatCount="indefinite" path="M{cx("route")} {box["route"][1] + BH} L{cx("you")} {box["you"][1]}"/></circle>')

    # gates: every place work must pass a check, drawn as a diamond on the line
    gates = [((right("route") + box["build"][0]) / 2, cy("route"), "testable"),
             ((right("test") + box["review"][0]) / 2, cy("test"), "tests"),
             ((right("review") + box["gate"][0]) / 2, cy("review"), "judge"),
             ((right("gate") + box["release"][0]) / 2, cy("gate"), "ship it"),
             (cx("route") + 16, (box["route"][1] + BH + box["you"][1]) / 2, "your call"),
             (cx("release"), (box["release"][1] + BH + box["stores"][1]) / 2, "their review")]
    for gx, gy, gl in gates:
        side = gl in ("your call", "their review")
        out.append(f'<g class="fnode" data-node="{GATE_TO_NODE[gl]}" tabindex="0" role="button" aria-label="Gate: {e(gl)}. Show what it checks">'
                   f'<title>Gate: {e(gl)}</title><path d="M{gx} {gy - 9} L{gx + 9} {gy} L{gx} {gy + 9} L{gx - 9} {gy} Z" fill="#f5a742" stroke="#17181a" stroke-width="2"/>'
                   + (f'<text x="{gx + 14}" y="{gy + 4}" fill="#f5a742" font-size="11" font-weight="700">{e(gl)}</text></g>' if side else
                    f'<text x="{gx}" y="{gy - 14}" fill="#f5a742" font-size="11" font-weight="700" text-anchor="middle">{e(gl)}</text></g>'))

    for k, x, y, title, pat, line in FLOW_BOXES:
        w = BW + 60 if k == "memory" else BW
        xx = x - 30 if k == "memory" else x
        stroke = "#e07a6a" if k == worst else ("#f5a742" if k in ("gate", "you") else ("#4d6b8a" if k == "memory" else "#44464b"))
        sw = 4 if k == worst else 2
        dash = ' stroke-dasharray="7 5"' if k == "stores" else ""
        out.append(f'<g class="fnode" data-node="{k}" tabindex="0" role="button" aria-label="{e(title)}: show what runs this step">'
                   f'<title>{e(line)}. Click for details.</title><rect x="{xx}" y="{y}" width="{w}" height="{BH}" rx="6" fill="#2b2c30" stroke="{stroke}" stroke-width="{sw}"{dash}/>'
                   f'<text x="{xx + 12}" y="{y + 24}" fill="#e8e4dc" font-size="17" font-weight="700">{e(title)}</text>')
        if pat:
            out.append(f'<text x="{xx + 12}" y="{y + 42}" fill="#f5a742" font-size="11" font-weight="700" letter-spacing=".5">{e(pat.upper())}</text>')
        info = st.get({"test": "build", "idea": "route"}.get(k, k))
        if k == "test":
            out.append(f'<text x="{xx + 12}" y="{y + 66}" fill="#e8e4dc" font-size="15" font-weight="700">{f.get("fail_runs", 0)} failed runs</text>'
                       f'<text x="{xx + 12}" y="{y + 86}" fill="#b9b3a8" font-size="12">fixed before merge</text>')
        elif k == "stores":
            if downloads:
                out.append(f'<text x="{xx + 12}" y="{y + 66}" fill="#e8e4dc" font-size="17" font-weight="700">{downloads:,}</text>'
                           f'<text x="{xx + 12}" y="{y + 86}" fill="#b9b3a8" font-size="12">downloads, not ours</text>')
            else:
                out.append(f'<text x="{xx + 12}" y="{y + 70}" fill="#b9b3a8" font-size="12">{e(line)}</text>')
        elif k == "idea":
            out.append(f'<text x="{xx + 12}" y="{y + 66}" fill="#e8e4dc" font-size="22" font-weight="700">{(st.get("route") or {}).get("wip", 0)}</text>'
                       f'<text x="{xx + 48}" y="{y + 65}" fill="#b9b3a8" font-size="12">open ideas</text>')
        elif info and (k != "review" or info["wait"] is not None):
            wt = info["wait"]
            out.append(f'<text x="{xx + 12}" y="{y + 66}" fill="{"#f4a291" if k == worst else "#e8e4dc"}" font-size="17" font-weight="700">{e(_dur(wt) if wt is not None else ("none waiting" if k == "you" else "no data"))}</text>'
                       f'<text x="{xx + 12}" y="{y + 86}" fill="#b9b3a8" font-size="12">{e(str(info["wip"]) + " " + info["what"] if info["wip"] else info["what"])}</text>')
        else:
            out.append(f'<text x="{xx + 12}" y="{y + 70}" fill="#b9b3a8" font-size="12">{e(line)}</text>')
        if k == worst:
            out.append(f'<text x="{xx + w - 10}" y="{y + 24}" fill="#f4a291" font-size="10" font-weight="700" text-anchor="end">BOTTLENECK</text>')
        if k in LIVE_BOXES:   # "3 now", filled in by the live script; empty without it
            out.append(f'<text class="now-n" data-now="{k}" x="{xx + w - 10}" y="{y + 24}" fill="#7fb7ff" font-size="12" font-weight="700" text-anchor="end"></text>')
        out.append("</g>")
    order = ["idea", "route", "build", "test", "review", "gate", "release", "stores", "players", "you", "memory"]
    cat = json.dumps({"order": order, "nodes": catalog or {}, "governance": gov or []}).replace("</", "<\\/")
    out.append('</svg></div><div style="display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap">'
               '<p class="muted" style="margin:0">Each box shows the median wait there. Diamonds are gates: work passes only when the check says yes. '
               'Dashed lines send work back. <strong>Click any step or gate</strong> to see what runs it, and the live proof.</p>'
               '<div style="display:flex;gap:8px"><button class="ns-btn" id="kiosk-gov" type="button">Governance view</button>'
               '<button class="ns-btn" id="kiosk-tour" type="button">Take the tour</button></div></div>'
               '<div id="kiosk-card" class="kcard" aria-live="polite"><p class="muted" style="margin:0">This is a repeatable pattern: every step below is run by '
               'written rules and checked by machines, with a person at the gates that matter. Pick a step to see how.</p></div>'
               f'<script type="application/json" id="kiosk-data">{cat}</script>'
               '<script>if(window.matchMedia&&matchMedia("(prefers-reduced-motion: reduce)").matches)'
               '{document.querySelectorAll(".flow-dot").forEach(function(d){d.remove();});}</script></section>')
    return "".join(out)


LIVE_BOXES = ("route", "build", "test", "review", "you")
LIVE_STAGES = [("build", "Building"), ("test", "Testing"), ("review", "In review"), ("you", "Waiting on you"), ("route", "Queue")]


def _now_strip(n: dict) -> str:
    """The live layer (kit #21): what is being worked on now, what is queued, what waits on you.

    Filled in by LIVE_JS from the repo's public GitHub API, every minute while the page is open.
    Without the script it says so, and the boxes below keep the numbers from when the page was built."""
    e = html.escape
    cols = "".join(f'<div class="now-col" data-col="{k}"><span class="k">{e(name)} <b class="now-c">0</b></span>'
                   f'<div class="now-items"></div></div>' for k, name in LIVE_STAGES)
    cfg = json.dumps({"repo": n.get("repo", ""), "need": n.get("needs_labels", []), "ignore": n.get("ignore_labels", []),
                      "claim": n.get("claim_text", "Building this now"), "stale_h": 2}).replace("</", "<\\/")
    return ('<div class="now" id="now" aria-labelledby="now-h"><div class="now-top"><h3 id="now-h">Now</h3>'
            '<span class="muted" id="now-as" aria-live="polite">Live view needs the page script; the numbers below are from when the page was built.</span></div>'
            f'<div class="now-grid">{cols}</div><div class="now-jobs" id="now-jobs"></div>'
            f'<script type="application/json" id="now-cfg">{cfg}</script></div>')


LIVE_CSS = """
.now{background:#202124;border:2px solid #3a3b3f;padding:10px 14px;margin:0 0 10px}
.now-top{display:flex;justify-content:space-between;align-items:baseline;gap:12px;flex-wrap:wrap}.now-top h3{margin:0;font-size:20px}
.now-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(190px,1fr));gap:10px;margin-top:8px}
.now-col .k{font-size:13px;font-weight:700;color:#b9b3a8;text-transform:uppercase;letter-spacing:.5px}.now-col .k b{color:#7fb7ff}
.now-col[data-col=you] .k b{color:#f5a742}
.now-items{display:flex;flex-direction:column;gap:4px;margin-top:4px}
.now-chip{display:flex;gap:6px;align-items:center;background:#2b2c30;border:1px solid #44464b;padding:4px 8px;text-decoration:none;color:#e8e4dc;font-size:13px}
.now-chip .t{flex:1;min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.now-chip .age{color:#b9b3a8;flex:none}
.now-chip.stale{border-color:#f5c27a}.now-chip.stale .age{color:#f5c27a}
.now-dot{width:8px;height:8px;border-radius:50%;background:#7fb7ff;flex:none}.now-chip.run .now-dot{animation:nowp 1.2s ease-in-out infinite}
.now-col[data-col=you] .now-dot{background:#f5a742}.now-col[data-col=route] .now-dot{background:#5e5e5e}
.now-jobs{display:flex;gap:8px;flex-wrap:wrap;margin-top:8px;font-size:13px;color:#b9b3a8}
@keyframes nowp{50%{opacity:.25}}
@media (prefers-reduced-motion: reduce){.now-chip.run .now-dot{animation:none}}
"""

# One function decides every item's live state, so the page and the test agree (tests run it with node).
LIVE_STATE_JS = r"""function liveState(issues, pulls, comments, runs, cfg, now){
  var need=cfg.need.map(function(x){return x.toLowerCase();}), ignore=cfg.ignore.map(function(x){return x.toLowerCase();});
  function ls(i){return (i.labels||[]).map(function(l){return (l.name||'').toLowerCase();});}
  function has(i,set){return ls(i).some(function(l){return set.indexOf(l)>=0;});}
  function hours(t){return (now-Date.parse(t))/3600000;}
  function refs(p){var out=[], t=(p.title||'').match(/#(\d+)/g)||[];
    t.forEach(function(x){out.push(+x.slice(1));});
    if(!out.length){((p.body||'').match(/(?:fix(?:es)?|closes?|feature)\s+#(\d+)/ig)||[]).forEach(function(x){out.push(+x.replace(/\D+/g,''));});}
    return out;}
  var open={}, claimed={}, inPr={}, items=[], jobs=[];
  issues.forEach(function(i){if(!i.pull_request) open[i.number]=i;});
  comments.forEach(function(c){if((c.body||'').indexOf(cfg.claim)<0) return;
    var m=(c.issue_url||'').match(/\/issues\/(\d+)$/); if(!m) return; var k=+m[1];
    if(!claimed[k]||claimed[k]<c.created_at) claimed[k]=c.created_at;});
  var busy={};
  runs.forEach(function(r){if(r.status!=='in_progress'&&r.status!=='queued') return;
    if(r.head_branch) busy[r.head_branch]=r; });
  pulls.forEach(function(p){if(p.state&&p.state!=='open') return;
    var rs=refs(p); rs.forEach(function(x){inPr[x]=1;});
    var br=(p.head||{}).ref, run=br&&busy[br], stage=has(p,need)?'you':(run?'test':'review');
    if(run) run.__pr=1;
    items.push({stage:stage,n:p.number,ref:rs[0]||null,title:p.title,url:p.html_url,since:stage==='test'?run.created_at:(p.updated_at||p.created_at),run:!!run});});
  Object.keys(open).forEach(function(k){var i=open[k];
    if(has(i,ignore)||inPr[i.number]) return;
    if(has(i,need)){items.push({stage:'you',n:i.number,title:i.title,url:i.html_url,since:i.updated_at||i.created_at}); return;}
    var c=claimed[i.number];
    if(c&&hours(c)<24){items.push({stage:'build',n:i.number,title:i.title,url:i.html_url,since:c,run:true,stale:hours(c)>cfg.stale_h}); return;}
    items.push({stage:'route',n:i.number,title:i.title,url:i.html_url,since:i.created_at});});
  runs.forEach(function(r){if((r.status==='in_progress'||r.status==='queued')&&!r.__pr) jobs.push({name:r.name,status:r.status,since:r.run_started_at||r.created_at,url:r.html_url});});
  items.forEach(function(x){x.age_h=hours(x.since);});
  items.sort(function(a,b){return a.stage==='route'&&b.stage==='route'?Date.parse(a.since)-Date.parse(b.since):b.age_h-a.age_h;});
  return {items:items, jobs:jobs};
}"""

LIVE_JS = "<script>" + LIVE_STATE_JS + r"""
(function(){
  var el=document.getElementById('now-cfg'); if(!el||!window.fetch) return;
  var cfg=JSON.parse(el.textContent); if(!cfg.repo) return;
  var api='https://api.github.com/repos/'+cfg.repo, as=document.getElementById('now-as'), wait=60000, timer=null;
  function age(h){return h<1?Math.max(1,Math.round(h*60))+' min':(h<48?(Math.round(h*10)/10)+' h':Math.round(h/24)+' d');}
  function txt(t){var s=document.createElement('span'); s.textContent=t; return s;}
  function chip(x){var a=document.createElement('a'); a.className='now-chip'+(x.run?' run':'')+(x.stale?' stale':''); a.href=x.url;
    a.title=(x.stale?'Claimed '+age(x.age_h)+' ago, longer than usual. ':'')+x.title;
    var d=document.createElement('span'); d.className='now-dot'; a.appendChild(d);
    var t=txt('#'+x.n+(x.ref&&x.ref!==x.n?' (#'+x.ref+')':'')+' '+x.title); t.className='t'; a.appendChild(t);
    var g=txt(age(x.age_h)); g.className='age'; a.appendChild(g); return a;}
  function draw(st){
    document.querySelectorAll('.now-col').forEach(function(col){var k=col.getAttribute('data-col'), box=col.querySelector('.now-items');
      var mine=st.items.filter(function(x){return x.stage===k;}); col.querySelector('.now-c').textContent=String(mine.length);
      box.textContent=''; mine.slice(0,k==='route'?5:8).forEach(function(x){box.appendChild(chip(x));});
      if(mine.length>(k==='route'?5:8)) box.appendChild(txt('and '+(mine.length-(k==='route'?5:8))+' more'));
      if(!mine.length) box.appendChild(txt(k==='you'?'nothing waits on you':'none'));});
    document.querySelectorAll('.now-n').forEach(function(t){var k=t.getAttribute('data-now'), c=st.items.filter(function(x){return x.stage===k;}).length;
      t.textContent=c?(c+(k==='route'?' queued':k==='you'?' waiting':' now')):'';});
    var j=document.getElementById('now-jobs'); j.textContent='';
    st.jobs.forEach(function(x){var a=document.createElement('a'); a.href=x.url; a.className='now-chip run';
      var d=document.createElement('span'); d.className='now-dot'; a.appendChild(d); a.appendChild(txt(x.name+' '+(x.status==='queued'?'queued':'running')+' · '+age((Date.now()-Date.parse(x.since))/3600000))); j.appendChild(a);});
  }
  function get(u){return fetch(api+u,{cache:'no-cache',headers:{'Accept':'application/vnd.github+json'}}).then(function(r){if(!r.ok) throw r.status; return r.json();});}
  function tick(){
    if(document.hidden){timer=setTimeout(tick,wait); return;}
    var since=new Date(Date.now()-2*86400000).toISOString();
    Promise.all([get('/issues?state=open&per_page=100'),get('/pulls?state=open&per_page=50'),
                 get('/issues/comments?sort=created&direction=desc&per_page=100&since='+since),get('/actions/runs?per_page=30')]).then(function(j){
      draw(liveState(j[0],j[1],j[2],j[3].workflow_runs||[],cfg,Date.now()));
      as.textContent='Live: as of '+new Date().toLocaleTimeString()+', every minute'; wait=60000;
    }).catch(function(code){
      wait=300000; as.textContent=(code===403||code===429?'GitHub asked us to slow down. ':'Could not reach GitHub. ')+'Showing the last view; trying again in 5 min.';
    }).then(function(){timer=setTimeout(tick,wait);});
  }
  tick();
})();
</script>"""


KIOSK_CSS = """
.fnode{cursor:pointer}.fnode:focus{outline:none}.fnode:focus rect,.fnode:hover rect{stroke:#ffc477}
.fnode.on rect{stroke:#ffc477;stroke-width:4}.fnode:focus path,.fnode.on path{stroke:#ffc477}
.kcard{background:#2b2c30;border:2px solid #44464b;padding:14px 16px;min-height:120px}
.kcard h3{margin:0;font-size:22px}.kcard .kw{margin:4px 0 0;color:#d4cfc5}.kcard .ke{margin:6px 0 10px;color:#f5a742}
.kgrid{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:8px}
.kitem{border-top:1px solid #3a3b3f;padding-top:8px;display:grid;grid-template-columns:96px 1fr;gap:8px}
.kkind{font-size:12px;font-weight:700;text-transform:uppercase;letter-spacing:.5px;color:#b9b3a8}
.kproof{display:block;font-size:13px;margin-top:3px;color:#b9b3a8}.kproof.ok{color:#a6e08a}.kproof.fail{color:#f4a291}.kproof.warn{color:#f5c27a}.kproof.gap{color:#f4a291;font-weight:700}
.ktags{display:flex;flex-wrap:wrap;gap:4px;margin-top:4px}.ktag{font-size:11px;border:1px solid #4d6b8a;color:#a9c4e0;padding:1px 6px}
.gtab{width:100%;border-collapse:collapse}.gtab td,.gtab th{border-top:1px solid #3a3b3f;padding:7px 6px;text-align:left;vertical-align:top}
.gst{font-size:12px;font-weight:700;padding:2px 7px;text-transform:uppercase}.gst.have{background:#2f4a2a;color:#a6e08a}
.gst.partial{background:#4a3f22;color:#f5c27a}.gst.gap{background:#4a2a26;color:#f4a291}
.glink{background:none;border:0;color:#7fb7ff;font:inherit;cursor:pointer;padding:0 6px 0 0;text-decoration:underline}
.kbar{height:3px;background:#f5a742;width:0;transition:width linear}
@media (prefers-reduced-motion: reduce){.kbar{transition:none}}
"""

KIOSK_JS = r"""<script>
(function(){
  var dataEl=document.getElementById('kiosk-data'), card=document.getElementById('kiosk-card'); if(!dataEl||!card) return;
  var D=JSON.parse(dataEl.textContent), nodes=[].slice.call(document.querySelectorAll('.fnode')), timer=null, i=0;
  function esc(t){var d=document.createElement('div'); d.textContent=t==null?'':String(t); return d.innerHTML;}
  var mark={ok:'Passing: ',fail:'Failing: ',warn:'Check: ',info:'Live: ',gap:''};
  function show(key){
    var n=D.nodes[key]; if(!n) return;
    nodes.forEach(function(g){g.classList.toggle('on',g.getAttribute('data-node')===key);});
    var h='<h3>'+esc(n.title)+'</h3><p class="kw">'+esc(n.what)+'</p><p class="ke">'+esc(n.enterprise)+'</p><div class="kgrid">';
    n.items.forEach(function(it){
      h+='<div class="kitem"><span class="kkind">'+esc(it.kind)+'</span><span>'+esc(it.text);
      if(it.line) h+='<span class="kproof '+esc(it.state||'info')+'">'+esc(mark[it.state]||'')+esc(it.line)+'</span>';
      else if(it.check) h+='<span class="kproof">Instrumented: '+esc(it.check)+'</span>';
      if(it.tags&&it.tags.length){h+='<span class="ktags">'; it.tags.forEach(function(t){h+='<span class="ktag">'+esc(t)+'</span>';}); h+='</span>';}
      h+='</span></div>';});
    card.innerHTML=h+'</div>';
  }
  function stop(){ if(timer){clearInterval(timer); timer=null; var b=document.getElementById('kiosk-tour'); if(b) b.textContent='Take the tour';} }
  nodes.forEach(function(g){
    g.addEventListener('click',function(){stop(); show(g.getAttribute('data-node'));});
    g.addEventListener('keydown',function(ev){ if(ev.key==='Enter'||ev.key===' '){ev.preventDefault(); stop(); show(g.getAttribute('data-node'));}});
  });
  function tour(){
    var b=document.getElementById('kiosk-tour'); if(timer){stop(); return;}
    b.textContent='Stop the tour'; i=0; show(D.order[i]);
    timer=setInterval(function(){ i=(i+1)%D.order.length; show(D.order[i]); }, 9000);
  }
  function gov(){
    stop(); nodes.forEach(function(g){g.classList.remove('on');});
    var c={have:0,partial:0,gap:0}; (D.governance||[]).forEach(function(x){c[x.status]=(c[x.status]||0)+1;});
    var h='<h3>Governance view</h3><p class="kw">The AI governance controls leadership recognizes, where each one lives in this factory, and an honest status: '
      +c.have+' have, '+c.partial+' partial, '+c.gap+' gap.</p><p class="ke">The same controls apply at work: this is how an enterprise shows its agents are governed.</p>'
      +'<table class="gtab"><tr><th>Control</th><th>Status</th><th>Where</th><th>How</th></tr>';
    (D.governance||[]).forEach(function(x){
      h+='<tr><td><strong>'+esc(x.name)+'</strong></td><td><span class="gst '+esc(x.status)+'">'+esc(x.status)+'</span></td><td>';
      x.nodes.forEach(function(k){ if(D.nodes[k]) h+='<button class="glink" type="button" data-go="'+esc(k)+'">'+esc(D.nodes[k].title)+'</button>';});
      h+='</td><td>'+esc(x.note)+'</td></tr>';});
    card.innerHTML=h+'</table>';
    [].slice.call(card.querySelectorAll('.glink')).forEach(function(b){b.addEventListener('click',function(){show(b.getAttribute('data-go'));});});
  }
  var gb=document.getElementById('kiosk-gov'); if(gb) gb.addEventListener('click',gov);
  var btn=document.getElementById('kiosk-tour'); if(btn) btn.addEventListener('click',tour);
  if(/[?&]kiosk\b/.test(location.search)) tour();
})();
</script>"""

NIGHT_CSS = """
.ns-flow{display:grid;grid-template-columns:repeat(6,minmax(0,1fr)) minmax(70px,.6fr);gap:8px;align-items:stretch}
.ns-st{background:#2b2c30;border:2px solid #44464b;padding:10px;display:flex;flex-direction:column;gap:6px;min-height:150px;position:relative}
.ns-st.gate{border-color:#f5a742}.ns-pat{font-size:12px;color:#f5a742;font-weight:700;text-transform:uppercase;letter-spacing:.5px}
.ns-n{font-size:30px;font-weight:700;line-height:1}.ns-dots{display:flex;flex-wrap:wrap;gap:5px;margin-top:auto}
.ns-dot{width:14px;height:14px;border-radius:50%;background:#7fb7ff;display:inline-block;transition:transform .5s,opacity .5s}
.ns-dot.gate{background:#f5a742}.ns-dot.build{background:#a6e08a}.ns-dot.undone{background:#e07a6a}
.ns-dot.new{animation:ns-pop .6s ease-out}.ns-bin{border-style:dashed}
.ns-st.busy{animation:ns-pulse 1.6s ease-in-out infinite}
@keyframes ns-pop{from{transform:scale(0)}to{transform:scale(1)}}
@keyframes ns-pulse{0%,100%{box-shadow:0 0 0 0 rgba(166,224,138,.0)}50%{box-shadow:0 0 0 4px rgba(166,224,138,.35)}}
.ns-need{display:flex;justify-content:space-between;gap:10px;border-top:1px solid #3a3b3f;padding-top:8px}
.ns-clip{overflow:hidden;text-overflow:ellipsis;white-space:nowrap;min-width:0}
.ns-btn{background:#2b2c30;color:#e8e4dc;border:2px solid #f5a742;padding:7px 12px;font:inherit;cursor:pointer}
.ns-btn:focus-visible{outline:3px solid #ffc477}
@media (max-width:900px){.ns-flow{grid-template-columns:repeat(2,minmax(0,1fr))}}
@media (prefers-reduced-motion: reduce){.ns-dot,.ns-st.busy,.ns-dot.new{animation:none;transition:none}#ns-replay{display:none}}
"""

NIGHT_JS = r"""<script>
(function(){
  var el=document.getElementById('night-shift'); if(!el) return;
  var D=JSON.parse(document.getElementById('ns-data').textContent);
  var still=window.matchMedia&&window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  function dots(stage){return el.querySelector('[data-stage="'+stage+'"] .ns-dots');}
  function num(stage){return el.querySelector('[data-stage="'+stage+'"] .ns-n');}
  function dot(stage,t,link,isNew){
    var a=document.createElement(link?'a':'span'); a.className='ns-dot '+stage+(isNew?' new':'');
    a.title=t; a.setAttribute('aria-label',t); if(link){a.href=link;} return a;}
  function draw(markers,undone){
    D.stages.forEach(function(s){var d=dots(s.key); if(d) d.innerHTML='';});
    markers.forEach(function(m){var d=dots(m.stage); if(d) d.appendChild(dot(m.stage,'#'+m.n+' '+m.title,m.url,false));});
    var b=dots('undone'); if(b){b.innerHTML=''; for(var i=0;i<undone;i++) b.appendChild(dot('undone','undone',null,false));}
  }
  draw(D.markers,D.did[3].n);
  // replay: play the period's events in about 10 seconds
  var btn=document.getElementById('ns-replay');
  if(btn&&!still){btn.addEventListener('click',function(){
    btn.disabled=true; D.stages.forEach(function(s){var d=dots(s.key); if(d) d.innerHTML=''; var n=num(s.key); if(n) n.textContent='0';});
    var b=dots('undone'); if(b) b.innerHTML='';
    var ev=D.events, step=Math.max(60,Math.min(600,10000/Math.max(1,ev.length))), seen={}, i=0;
    var clock=document.getElementById('ns-clock');
    (function next(){
      if(i>=ev.length){btn.disabled=false; clock.textContent=''; draw(D.markers,D.did[3].n);
        D.stages.forEach(function(s){var n=num(s.key); if(n) n.textContent=String(s.count);}); return;}
      var e=ev[i++], key=e.n?('#'+e.n):('x'+i);
      if(e.n&&seen[key]){var old=seen[key]; if(old.parentNode) old.parentNode.removeChild(old);}
      var d=dots(e.stage); if(d){var x=dot(e.stage,(e.n?('#'+e.n+' '):'')+e.title,null,true); d.appendChild(x); if(e.n) seen[key]=x;}
      var n=num(e.stage); if(n) n.textContent=String(+n.textContent+1);
      clock.textContent=e.at.replace('T',' ').slice(0,16)+' UTC';
      setTimeout(next,step);})();
  });}
  // live: refresh open work from the public GitHub API when the page opens; on any failure keep the built copy
  if(!D.repo||!window.fetch) return;
  var api='https://api.github.com/repos/'+D.repo;
  Promise.all([fetch(api+'/pulls?state=open&per_page=50'),fetch(api+'/issues?state=open&per_page=100')]).then(function(r){
    if(!r[0].ok||!r[1].ok) throw 0; return Promise.all([r[0].json(),r[1].json()]);}).then(function(j){
    var pulls=j[0], issues=j[1].filter(function(i){return !i.pull_request;}), need=D.needs_labels, inPr={}, m=[];
    pulls.forEach(function(p){m.push({stage:'build',n:p.number,title:p.title,url:p.html_url});
      ((p.title||'')+' '+(p.body||'')).replace(/#(\d+)/g,function(_,x){inPr[x]=1;});});
    issues.forEach(function(i){var ls=i.labels.map(function(l){return l.name.toLowerCase();});
      if(ls.indexOf(D.log_label)>=0) return;
      if(ls.some(function(l){return need.indexOf(l)>=0;})) return;
      if(!inPr[i.number]) m.push({stage:'issue',n:i.number,title:i.title,url:i.html_url});});
    D.markers.filter(function(x){return x.stage==='gate';}).forEach(function(x){m.push(x);});
    draw(m,D.did[3].n);
    ['issue','build'].forEach(function(k){var n=num(k); if(n) n.textContent=String(m.filter(function(x){return x.stage===k;}).length);});
    var b=dots('build'); var st=b&&b.parentNode; if(st) st.classList.toggle('busy',pulls.length>0);
    document.getElementById('ns-live').textContent='Live: open work as of '+new Date().toLocaleTimeString();
  }).catch(function(){});
})();
</script>"""


def _night_section(n: dict) -> str:
    e = html.escape
    since = _t(n["since"])
    head = (f'<section class="panel" id="night-shift" aria-labelledby="ns-h"><div style="display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap">'
            f'<h2 id="ns-h">Night shift: since {e(since.strftime("%b %d %H:%M UTC").replace(" 0", " "))}</h2>'
            '<div style="display:flex;gap:10px;align-items:center"><span class="muted" id="ns-clock" aria-live="polite"></span>'
            '<button class="ns-btn" id="ns-replay" type="button">Replay the night</button></div></div>')
    did = '<div class="grid6">' + "".join(
        f'<div class="tile"><span class="big">{d["n"]}</span><span>{e(d["label"])}</span></div>' for d in n["did"]) + "</div>"
    who = "you" if n["who"] == "you" else n["who"]
    if n["needs"]:
        needs = (f'<h3 style="margin:6px 0 0;font-size:18px">{e(str(len(n["needs"])))} thing{"s" if len(n["needs"]) != 1 else ""} need {e(who)}</h3>'
                 + "".join(f'<div class="ns-need"><a href="{e(x["url"])}">{e(x["what"])}</a><span class="muted">{e(x.get("note", ""))}</span></div>'
                           for x in n["needs"][:10]))
    else:
        needs = f'<h3 style="margin:6px 0 0;font-size:18px">Nothing needs {e(who)}</h3>'
    stages = "".join(
        f'<div class="ns-st{" gate" if s["key"] == "gate" else ""}" data-stage="{s["key"]}" title="{e(s["tip"])}">'
        f'<span class="k">{e(s["name"])}</span><span class="ns-pat">{e(s["pattern"])}</span>'
        f'<span class="ns-n">{s["count"]}</span><div class="ns-dots"></div></div>' for s in n["stages"])
    stages += ('<div class="ns-st ns-bin" data-stage="undone" title="Tries that were closed without merging">'
               f'<span class="k">Undone</span><span class="ns-n">{n["did"][3]["n"]}</span><div class="ns-dots"></div></div>')
    unused = " · ".join(f'{e(u["name"])}: {e(u["why"])}' for u in n["not_used"])
    h = n["hypotheses"]
    extra = (f'<p class="muted">Ideas tested: {h["confirmed"]} confirmed, {h["wrong"]} wrong, {h["open"]} open. '
             f'Patterns not used: {unused}. <span id="ns-live"></span></p>')
    def ref(i):
        return (f'<a href="https://github.com/{e(n["repo"])}/issues/{e(i["ref"])}">#{e(i["ref"])}</a> '
                if i["ref"].isdigit() else "")
    inc = ""
    if n["incidents"]:
        inc = ('<h3 style="margin:6px 0 0;font-size:18px">Incidents, newest first</h3>' + "".join(
            f'<div class="ns-need"><span class="ns-clip">{ref(i)}{e(i["did"])}</span><span class="muted" style="flex:none">found by {e(i["found"])}</span></div>'
            for i in n["incidents"][:5]))
    data = json.dumps({k: n[k] for k in ("stages", "markers", "events", "did", "repo", "needs_labels")} | {"log_label": n.get("log_label", "factory-log")})
    data = data.replace("</", "<\\/")
    return (head + did + needs + f'<div class="ns-flow" aria-label="The factory, stage by stage">{stages}</div>' + extra + inc
            + f'<script type="application/json" id="ns-data">{data}</script></section>')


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
    n = night_shift(data, a, now=now)
    n["log_label"] = data["settings"].get("log_label", "factory-log")
    index = render_exec(a, d)
    nav_end = index.find("</nav>")
    n["rules"] = a.get("rules_in_period", 0)
    fl = flow_stats(data, a, now=now)
    d = dict(d, flow=fl)
    cat = node_catalog(data, repo_dir, now=now or _t(a["as_of"]))
    d = dict(d, nodes=cat)
    gov = governance(data)
    d = dict(d, governance=gov)
    index = (index[:nav_end + 6] + _flow_section(n, fl, cat, data.get("downloads"), gov) + _night_section(n) + index[nav_end + 6:]).replace(
        "</style>", NIGHT_CSS + KIOSK_CSS + LIVE_CSS + "</style>", 1).replace("</body>", NIGHT_JS + KIOSK_JS + LIVE_JS + "</body>", 1)
    (out / "index.html").write_text(index, encoding="utf-8")
    d = dict(d, night=n)
    (out / "engine.html").write_text(render_engine(a, d), encoding="utf-8")
    (out / "data.json").write_text(json.dumps(dict(a, **d), indent=1, default=str), encoding="utf-8")
    return dict(a, **d)
