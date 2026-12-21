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


def build(folder: str | Path, out_dir: str | Path, repo_dir: str | Path | None = None,
          now: datetime | None = None) -> dict:
    data = load(folder)
    a = analyze(data, now=now, checks=static_checks(repo_dir))
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    (out / "index.html").write_text(render(a), encoding="utf-8")
    (out / "data.json").write_text(json.dumps(a, indent=1, default=str), encoding="utf-8")
    return a
