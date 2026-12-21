"""Issue analytics from GitHub: measures chosen for the behavior they drive.

"Tell me how you measure me, and I will tell you how I will behave." (Eliyahu Goldratt)

Every measure here comes with why it is tracked and the measure it is paired
with, so improving one by hurting the other shows up. Nothing is counted per
person. Standard library only.

Input folder (fetch() writes it from the GitHub REST API):

    issues.json    /repos/{repo}/issues?state=all      (includes pull requests)
    comments.json  /repos/{repo}/issues/comments
    events.json    /repos/{repo}/issues/events
    releases.json  /repos/{repo}/releases
    pulls.json     /repos/{repo}/pulls?state=all
    settings.json  see examples/issues/settings.json
"""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from collections import Counter, defaultdict
from datetime import datetime, timedelta, timezone
from pathlib import Path
from statistics import median

ENDPOINTS = {
    "issues.json": "issues?state=all&per_page=100",
    "comments.json": "issues/comments?per_page=100",
    "events.json": "issues/events?per_page=100",
    "releases.json": "releases?per_page=100",
    "pulls.json": "pulls?state=all&per_page=100",
}


def fetch(repo: str, folder: str | Path) -> Path:
    """Download what the measures need, with the gh CLI (read only)."""
    if not shutil.which("gh"):
        raise FileNotFoundError("The gh command is needed to fetch from GitHub. Install it, or "
                                "export the five JSON files another way (see the docstring).")
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    for name, path in ENDPOINTS.items():
        out = subprocess.run(["gh", "api", f"repos/{repo}/{path}", "--paginate"],
                             capture_output=True, text=True, check=True).stdout
        # --paginate concatenates JSON arrays: "][" joins pages
        (folder / name).write_text("[" + out.strip().strip("[]").replace("][", ",") + "]"
                                   if out.strip() else "[]", encoding="utf-8")
    return folder


# ------------------------------------------------------------------ helpers

def _t(s: str | None) -> datetime | None:
    return datetime.fromisoformat(s.replace("Z", "+00:00")) if s else None


def _hours(a: datetime, b: datetime) -> float:
    return (b - a).total_seconds() / 3600


def _fmt(h: float | None) -> str:
    if h is None:
        return "-"
    if h < 1:
        return f"{h * 60:.0f} min"
    if h < 48:
        return f"{h:.1f} h"
    return f"{h / 24:.1f} days"


def _stats(pairs: list[tuple[float, int]]) -> dict:
    """Median and slowest of (hours, issue number) pairs; the slowest is named by number."""
    if not pairs:
        return {"n": 0, "median": None, "slowest": None, "slowest_issue": None}
    hours = [h for h, _ in pairs]
    worst = max(pairs)
    return {"n": len(pairs), "median": median(hours), "slowest": worst[0],
            "slowest_issue": worst[1]}


def load(folder: str | Path) -> dict:
    folder = Path(folder)
    data = {name[:-5]: json.loads((folder / name).read_text(encoding="utf-8"))
            for name in ENDPOINTS}
    data["settings"] = json.loads((folder / "settings.json").read_text(encoding="utf-8"))
    return data


# ----------------------------------------------------------------- measures

def analyze(data: dict, now: datetime | None = None) -> dict:
    s = data["settings"]
    now = now or (_t(s["as_of"]) if s.get("as_of") else datetime.now(timezone.utc))
    days = int(s.get("period_days", 28))
    since = now - timedelta(days=days)
    owners = {o.lower() for o in s.get("owners", [])}
    team = owners | {m.lower() for m in s.get("maintainers", [])}
    markers = s.get("agent_markers", [])
    hold = {x.lower() for x in s.get("hold_labels", ["hold"])}
    idea = {x.lower() for x in s.get("idea_labels", ["idea"])}
    ignore = {x.lower() for x in s.get("ignore_labels", ["flow-report"])}
    docs = {x.lower() for x in s.get("docs_pr_prefixes", ["docs", "agents.md", "readme"])}
    grace = timedelta(minutes=int(s.get("release_grace_minutes", 30)))
    reopen_grace = timedelta(minutes=int(s.get("reopen_grace_minutes", 60)))
    bug_words = [w.lower() for w in s.get("bug_words", ["bug", "error", "broken", "crash",
                                                        "fails", "wrong", "doesn't work"])]
    type_labels = {k.lower(): v for k, v in s.get("type_labels", {
        "bug": "bug", "enhancement": "feature", "feature": "feature", "idea": "idea",
        "chore": "chore", "documentation": "chore"}).items()}

    def is_team(login: str) -> bool:
        login = login.lower()
        return login in team or login.endswith("[bot]")

    def is_agent(c: dict) -> bool:
        return any(m in (c.get("body") or "") for m in markers)

    issues = [i for i in data["issues"] if "pull_request" not in i
              and not ({lab["name"].lower() for lab in i.get("labels", [])} & ignore)]
    pulls = data["pulls"]
    comments = defaultdict(list)
    for c in data["comments"]:
        comments[int(c["issue_url"].rsplit("/", 1)[1])].append(c)
    events = defaultdict(list)
    for e in data["events"]:
        if e.get("issue") and "pull_request" not in e["issue"]:
            events[e["issue"]["number"]].append(e)
    releases = sorted(t for t in (_t(r.get("published_at")) for r in data["releases"]
                                  if not r.get("draft")) if t and t <= now)

    closing = defaultdict(dict)                    # issue -> {pr number: pr}, no duplicates
    for p in pulls:
        text = f"{p.get('title') or ''}\n{p.get('body') or ''}"
        for m in re.finditer(r"(?i)\b(?:fix(?:es|ed)?|close[sd]?|resolve[sd]?|feature)\s+#(\d+)",
                             text):
            closing[int(m.group(1))][p["number"]] = p

    def first_release(at: datetime | None, from_close: bool) -> datetime | None:
        if not at:
            return None
        start = at - grace if from_close else at
        return next((r for r in releases if r >= start), None)

    def kind(i: dict) -> str:
        for lab in i.get("labels", []):
            if lab["name"].lower() in type_labels:
                return type_labels[lab["name"].lower()]
        for p in closing.get(i["number"], {}).values():
            t = (p.get("title") or "").lower()
            if t.startswith("fix"):
                return "bug"
            if t.startswith("feature"):
                return "feature"
        title = i["title"].lower()
        if any(w in title for w in bug_words):
            return "bug"
        return "unlabeled"

    rows = []
    for i in issues:
        num, created = i["number"], _t(i["created_at"])
        if created > now:
            continue
        author = i["user"]["login"]
        cs = sorted((c for c in comments[num] if _t(c["created_at"]) <= now),
                    key=lambda c: c["created_at"])
        team_cs = [c for c in cs if c["user"]["login"].lower() != author.lower()
                   and (is_team(c["user"]["login"]) or is_agent(c))]
        first = _t(team_cs[0]["created_at"]) if team_cs else None
        prs = [p for p in closing.get(num, {}).values()]
        pr_opened = [_t(p["created_at"]) for p in prs if p.get("created_at")
                     and _t(p["created_at"]) <= now]
        merged = [_t(p["merged_at"]) for p in prs if p.get("merged_at")
                  and _t(p["merged_at"]) <= now]
        closed = _t(i.get("closed_at"))
        if closed and closed > now:
            closed = None
        state = "closed" if closed else "open"
        started = min([t for t in [first] + pr_opened if t], default=None)
        done = max(merged) if merged else closed
        shipped = first_release(done, from_close=not merged) if state == "closed" else None
        # a reopen counts as a quality miss only if it came well after the close it undid
        closes = sorted(_t(e["created_at"]) for e in events[num] if e["event"] == "closed")
        real_reopens = 0
        for e in events[num]:
            if e["event"] != "reopened" or _t(e["created_at"]) > now:
                continue
            when = _t(e["created_at"])
            prior = [c for c in closes if c <= when]
            if not prior or when - prior[-1] > reopen_grace:
                real_reopens += 1
        agent_cs = [c for c in cs if is_agent(c)]
        stepped_in = bool(agent_cs) and any(
            c["user"]["login"].lower() in owners and not is_agent(c)
            and c["created_at"] > agent_cs[0]["created_at"] for c in cs)
        last = cs[-1] if cs else None
        labels = {lab["name"].lower() for lab in i.get("labels", [])}
        rows.append({
            "number": num, "title": i["title"], "kind": kind(i), "state": state,
            "report": not is_team(author), "created": created, "closed": closed,
            "first_response": first, "started": started, "shipped": shipped,
            "not_planned": i.get("state_reason") == "not_planned",
            "reopened": real_reopens, "agent": bool(agent_cs), "stepped_in": stepped_in,
            "labels": labels,
            # waiting on the reporter: the team asked a question and the reporter hasn't answered
            "waiting_on_reporter": (state == "open" and last is not None
                                    and last["user"]["login"].lower() != author.lower()
                                    and (is_team(last["user"]["login"]) or is_agent(last))
                                    and "?" in (last.get("body") or "")),
        })

    in_period = [r for r in rows if r["closed"] and since <= r["closed"] <= now
                 and not r["not_planned"]]
    opened = [r for r in rows if since <= r["created"] <= now]
    reports = [r for r in opened if r["report"]]
    open_rows = [r for r in rows if r["state"] == "open"]
    parked = [r for r in open_rows if r["labels"] & (hold | idea)]
    active = [r for r in open_rows if r not in parked]

    m = {}
    m["first_response"] = _stats([(_hours(r["created"], r["first_response"]), r["number"])
                                  for r in reports if r["first_response"]])
    m["no_response_yet"] = [r for r in active if r["report"] and not r["first_response"]]
    m["to_resolution"] = _stats([(_hours(r["created"], r["closed"]), r["number"])
                                 for r in in_period])
    m["report_to_shipped"] = _stats([(_hours(r["created"], r["shipped"]), r["number"])
                                     for r in in_period if r["report"] and r["shipped"]])
    m["planned_to_shipped"] = _stats([(_hours(r["created"], r["shipped"]), r["number"])
                                      for r in in_period if not r["report"] and r["shipped"]])
    m["to_shipped"] = _stats([(_hours(r["created"], r["shipped"]), r["number"])
                              for r in in_period if r["shipped"]])
    m["closed_not_shipped"] = [r for r in in_period if not r["shipped"]]
    m["cycle"] = _stats([(_hours(r["started"], r["closed"]), r["number"])
                         for r in in_period if r["started"]])
    m["aging"] = sorted(((_hours(r["created"], now), r) for r in active), key=lambda x: -x[0])
    m["parked"] = sorted(((_hours(r["created"], now), r) for r in parked), key=lambda x: -x[0])
    m["wip"] = len([r for r in active if r["started"]])
    weeks = max(days / 7, 1)
    m["throughput_per_week"] = len(in_period) / weeks
    m["reopened"] = [r for r in in_period if r["reopened"]]
    m["reopen_rate"] = len(m["reopened"]) / len(in_period) if in_period else None
    rel_in = [r for r in releases if since <= r <= now]
    m["releases"] = len(rel_in)
    m["releases_per_week"] = len(rel_in) / weeks
    m["bugs_reported"] = [r for r in reports if r["kind"] == "bug"]
    m["bugs_per_week"] = len(m["bugs_reported"]) / weeks
    m["mix"] = Counter(r["kind"] for r in in_period)
    linked = {pn for d in closing.values() for pn in d}
    waits = []
    for p in pulls:
        mt = _t(p.get("merged_at"))
        if mt and since <= mt <= now and p["number"] in linked:
            nxt = next((r for r in releases if r >= mt), None)
            waits.append((_hours(mt, nxt if nxt else now), p["number"]))
    m["merged_to_released"] = _stats(waits)
    last_rel = releases[-1] if releases else None
    m["unreleased_now"] = sorted(
        p["number"] for p in pulls if _t(p.get("merged_at")) and _t(p["merged_at"]) <= now
        and (not last_rel or _t(p["merged_at"]) > last_rel) and p["number"] in linked
        and not (p.get("title") or "").lower().startswith(tuple(docs)))
    m["on_hold"] = [(_hours(r["created"], now), r) for r in parked if r["labels"] & hold]
    m["waiting_on_reporter"] = [(_hours(r["created"], now), r) for r in active
                                if r["waiting_on_reporter"] and r["report"]]
    handled = [r for r in in_period if r["agent"] and not r["stepped_in"]]
    m["agent_share"] = len(handled) / len(in_period) if in_period else None
    m["stepped_in"] = [r for r in in_period if r["stepped_in"]]
    m["agent_reopen_rate"] = (sum(1 for r in handled if r["reopened"]) / len(handled)
                              if handled else None)
    m["unlabeled"] = m["mix"].get("unlabeled", 0)
    return {"repo": s.get("repo", ""), "since": since, "now": now, "days": days,
            "measures": m, "counts": {"closed": len(in_period), "opened": len(opened),
                                      "reports": len(reports), "open": len(active),
                                      "parked": len(parked)}}


# ------------------------------------------------------------------- output

WHY = {
    "first_response": ("Nobody who takes the time to report should feel ignored.",
                       "Time to resolution: a fast thank-you isn't a fix."),
    "to_shipped": ("A fix only counts when people have it, not when it merges.",
                   "Reopen rate: speed that breaks things isn't speed."),
    "cycle": ("Finishing beats starting.", "Aging of open work: fast cycle times can hide "
              "work that never starts."),
    "aging": ("Nothing should quietly rot.", "Parked items shown apart: on hold or an idea "
              "on purpose is not stuck."),
    "throughput": ("Steady flow, not bursts.", "Work in progress: more at once isn't faster."),
    "reopen": ("Fix the kind of problem, not just the case.", "Cycle time: going slower "
               "isn't the answer."),
    "bugs_per_release": ("Tests before shipping.", "Releases: shipping less often isn't the "
                         "answer."),
    "mix": ("Where the effort goes: balance, not only firefighting.", "Not a target, so no "
            "pair."),
    "decisions": ("Shows when a decision, not the work, is what everyone is waiting on, "
                  "including the owner's.", "Time waiting on reporters: some waits are theirs."),
    "agents": ("Trust the routine where it earns it.", "Reopen rate on agent-handled issues."),
}


def _pct(v: float | None) -> str:
    return "-" if v is None else f"{100 * v:.0f}%"


def _med(st: dict, unit: str = "issues") -> str:
    if not st["n"]:
        return "none in the period"
    return (f"median {_fmt(st['median'])}, slowest {_fmt(st['slowest'])} "
            f"(#{st['slowest_issue']}), {st['n']} {unit}")


def markdown(a: dict, view: str = "team", trend: list[dict] | None = None) -> str:
    m, c = a["measures"], a["counts"]
    out = [f"# Flow report: {a['repo']}", "",
           f"As of {a['now']:%b %d, %Y %H:%M} UTC, covering the last {a['days']} days "
           f"(from {a['since']:%b %d}). {c['opened']} opened ({c['reports']} reports from "
           f"outside the team), {c['closed']} closed, {c['open']} open and active, "
           f"{c['parked']} parked (on hold or ideas). Medians, with the slowest named by issue "
           "number. Nothing is counted per person.", ""]

    def block(title, key, lines):
        why, pair = WHY[key]
        out.extend([f"## {title}", "", f"_Why: {why} Paired with: {pair}_", ""] + lines + [""])

    block("First response to reports", "first_response", [
        f"- Reports opened in the period: {_med(m['first_response'])}."]
        + ([f"- No response yet: " + ", ".join(f"#{r['number']}" for r in m["no_response_yet"])]
           if m["no_response_yet"] else ["- Every open report has a response from the team."]))
    block("From report to shipped", "to_shipped", [
        f"- Reports closed in the period, to the release that shipped the fix: "
        f"{_med(m['report_to_shipped'])}.",
        f"- The team's own planned work, to release: {_med(m['planned_to_shipped'])}.",
        f"- Everything closed in the period, to closed: {_med(m['to_resolution'])}."]
        + ([f"- Closed but not in a release yet: "
            + ", ".join(f"#{r['number']}" for r in m["closed_not_shipped"][:10])]
           if m["closed_not_shipped"] else []))
    block("Cycle time (started to closed)", "cycle", [
        f"- Closed in the period: {_med(m['cycle'])}. Started means the first pull request or "
        "the team's first reply, whichever came first."])
    ag = m["aging"]
    block("Aging of open work", "aging",
          ([f"- #{r['number']} {r['title'][:70]}: open {_fmt(h)}" for h, r in ag[:5]]
           or ["- Nothing active is open."])
          + ([f"- Parked on purpose: " + ", ".join(
              f"#{r['number']} ({_fmt(h)})" for h, r in m["parked"])] if m["parked"] else []))
    block("Throughput and work in progress", "throughput", [
        f"- {m['throughput_per_week']:.1f} issues closed a week; {m['wip']} started and still "
        "open. Throughput counts issues, so splitting work raises it: read it with cycle time."])
    block("Quality", "reopen", [
        f"- Reopened after closing (closed in the period, reopened more than an hour later): "
        f"{_pct(m['reopen_rate'])}"
        + (" (" + ", ".join(f"#{r['number']}" for r in m["reopened"]) + ")"
           if m["reopened"] else "") + ".",
        f"- Bugs reported from outside the team: {len(m['bugs_reported'])} in the period "
        f"({m['bugs_per_week']:.1f} a week), with {m['releases']} releases "
        f"({m['releases_per_week']:.1f} a week)."])
    mix = m["mix"]
    total = sum(mix.values()) or 1
    block("Where the effort went", "mix", [
        "- Closed in the period: " + ", ".join(
            f"{k} {v} ({100 * v / total:.0f}%)" for k, v in mix.most_common())
        if mix else "- Nothing closed in the period."]
        + ([f"- Closed issues with no type: {m['unlabeled']}. A bug, feature or chore label "
            "would make this picture sharper."] if m["unlabeled"] else []))
    mr = m["merged_to_released"]
    lines = [f"- Fixes and features merged in the period, waiting for a release: "
             f"{_med(mr, 'pull requests')}."]
    if m["unreleased_now"]:
        lines.append("- Merged and not released now: "
                     + ", ".join(f"#{n}" for n in m["unreleased_now"]) + ".")
    if m["on_hold"]:
        lines.append("- On hold for a decision: " + ", ".join(
            f"#{r['number']} ({_fmt(h)})" for h, r in m["on_hold"]))
    if m["waiting_on_reporter"]:
        lines.append("- Waiting on the reporter to answer a question: " + ", ".join(
            f"#{r['number']} ({_fmt(h)})" for h, r in m["waiting_on_reporter"]))
    block("Decisions", "decisions", lines)
    block("The routine and the team", "agents", [
        f"- The routine handled {_pct(m['agent_share'])} of issues closed in the period without "
        "the owner stepping in; reopen rate on those "
        f"{_pct(m['agent_reopen_rate'])}."]
        + ([f"- The owner stepped in on: " + ", ".join(f"#{r['number']}" for r in m["stepped_in"])]
           if m["stepped_in"] else []))
    if trend:
        out += ["## Trend, week by week", "",
                "_Why: the point is to get better over time, not to hit a number once._", "",
                "| Week ending | First response | Report to shipped | Cycle time | Closed | "
                "Reopened | Oldest open |",
                "| --- | ---: | ---: | ---: | ---: | ---: | ---: |"]
        for w in trend:
            out.append(f"| {w['end']:%b %d} | {_fmt(w['first_response'])} | "
                       f"{_fmt(w['to_shipped'])} | {_fmt(w['cycle'])} | {w['closed']} | "
                       f"{w['reopened']} | {_fmt(w['oldest_open'])} |")
        out.append("")
    out += ["## Not measured, on purpose", "",
            "- Issues closed per person, or story points: they reward splitting work and closing "
            "fast, and they make a leaderboard.",
            "- The number of issues opened: more reports can mean more users, not worse quality.",
            "- Averages alone: one stuck issue hides in an average, so the slowest is shown by "
            "number.", ""]
    return "\n".join(out)


def trend(data: dict, weeks: int = 4, now: datetime | None = None) -> list[dict]:
    """The same measures for each of the last few weeks, oldest first, all medians."""
    s = data["settings"]
    now = now or (_t(s["as_of"]) if s.get("as_of") else datetime.now(timezone.utc))
    out = []
    for k in range(weeks - 1, -1, -1):
        end = now - timedelta(days=7 * k)
        week = dict(data, settings={**s, "period_days": 7})
        a = analyze(week, now=end)
        m = a["measures"]
        out.append({
            "end": end,
            "first_response": m["first_response"]["median"],
            "to_shipped": m["report_to_shipped"]["median"],
            "cycle": m["cycle"]["median"],
            "closed": a["counts"]["closed"],
            "reopened": len([r for r in m["reopened"]
                             if r["closed"] and end - timedelta(days=7) <= r["closed"] <= end]),
            "oldest_open": m["aging"][0][0] if m["aging"] else None,
        })
    return out
