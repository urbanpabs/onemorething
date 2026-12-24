"""Resource loading and the monthly cost pack, from plain CSV exports.

Standard library only, so it runs on a locked-down work laptop. The skills tell
the agent to run this for every number; the agent writes the words around it.

Inputs live in one folder (see examples/costs/ for the shapes):

    settings.json     currency, fiscal year start, as-of month, thresholds
    roster.csv        person, role, team, vertical, hours_per_week, rate
    rates.csv         role, rate                  (used when a person has no rate)
    assignments.csv   person, project, month, hours
    projects.csv      project, team, vertical
    budget.csv        project, cost_type, amount  (the fiscal year's budget)
    actuals.csv       month, cost_type, project, vendor, amount, source
    contracts.csv     vendor, contract, type, project, start, end, amount,
                      rate, cap, notes
    milestones.csv    contract, month, amount      (milestone payments)
    usage_plan.csv    month, cost_type, project, vendor, amount  (optional)

Every output number is computed here from those files. Nothing is guessed: a
missing rate, budget or contract term becomes an OPEN question in the result.
"""

from __future__ import annotations

import csv
import json
from collections import defaultdict
from pathlib import Path

HOURS_PER_MONTH_PER_WEEKLY_HOUR = 52 / 12      # 40 h/week -> 173.3 h/month
COST_TYPES = ("labor", "vendor", "cloud", "ai")
CONTRACT_TYPES = ("fixed_fee", "tm", "tm_capped", "subscription", "usage",
                  "retainer", "milestone")


# ------------------------------------------------------------------ reading

def _read(folder: Path, name: str, required: bool = True) -> list[dict]:
    path = folder / name
    if not path.exists():
        if required:
            raise FileNotFoundError(f"{name} is missing from {folder}")
        return []
    with path.open(newline="", encoding="utf-8-sig") as f:
        return [{k.strip(): (v or "").strip() for k, v in row.items() if k}
                for row in csv.DictReader(f)]


def _num(text: str) -> float | None:
    text = (text or "").replace(",", "").replace("$", "").strip()
    if not text:
        return None
    return float(text)


def _months(start: str, count: int) -> list[str]:
    y, m = (int(p) for p in start.split("-"))
    out = []
    for _ in range(count):
        out.append(f"{y:04d}-{m:02d}")
        m += 1
        if m > 12:
            y, m = y + 1, 1
    return out


def fiscal_months(settings: dict) -> list[str]:
    """The twelve months of the fiscal year that contains the as-of month."""
    y, m = (int(p) for p in settings["as_of"].split("-"))
    start_m = int(settings.get("fiscal_year_start_month", 1))
    start_y = y if m >= start_m else y - 1
    return _months(f"{start_y:04d}-{start_m:02d}", 12)


def load(folder: str | Path) -> dict:
    folder = Path(folder)
    settings = json.loads((folder / "settings.json").read_text(encoding="utf-8"))
    return {
        "settings": settings,
        "roster": _read(folder, "roster.csv"),
        "rates": _read(folder, "rates.csv", required=False),
        "assignments": _read(folder, "assignments.csv"),
        "projects": _read(folder, "projects.csv"),
        "budget": _read(folder, "budget.csv", required=False),
        "actuals": _read(folder, "actuals.csv", required=False),
        "contracts": _read(folder, "contracts.csv", required=False),
        "milestones": _read(folder, "milestones.csv", required=False),
        "usage_plan": _read(folder, "usage_plan.csv", required=False),
    }


# --------------------------------------------------------- resource loading

def resource_loading(data: dict) -> dict:
    """Allocation by person and month, team load, and labor cost by project."""
    s = data["settings"]
    over = float(s.get("overallocation_pct", 100))
    under = float(s.get("underallocation_pct", 50))
    role_rate = {r["role"]: _num(r["rate"]) for r in data["rates"] if r.get("role")}
    people = {}
    open_q: list[str] = []
    for p in data["roster"]:
        rate = _num(p.get("rate", "")) or role_rate.get(p.get("role", ""))
        hours_week = _num(p.get("hours_per_week", ""))
        if rate is None:
            open_q.append(f"OPEN: no rate for {p['person']} ({p.get('role') or 'no role'}). "
                          "Their hours are loaded but not costed.")
        if not hours_week:
            open_q.append(f"OPEN: no weekly capacity for {p['person']}. Their allocation "
                          "can't be computed.")
        people[p["person"]] = {**p, "rate_value": rate, "hours_week": hours_week}

    proj_info = {p["project"]: p for p in data["projects"]}
    alloc = defaultdict(lambda: defaultdict(float))       # person -> month -> hours
    by_proj = defaultdict(lambda: defaultdict(list))      # person -> month -> [(proj, h)]
    labor = defaultdict(lambda: defaultdict(float))       # project -> month -> cost
    team_hours = defaultdict(lambda: defaultdict(float))  # team -> month -> hours
    months = set()
    for a in data["assignments"]:
        who, proj, month = a["person"], a["project"], a["month"]
        hours = _num(a["hours"]) or 0.0
        months.add(month)
        if who not in people:
            open_q.append(f"OPEN: {who} is assigned to {proj} in {month} but is not on "
                          "the roster.")
            continue
        if proj not in proj_info:
            open_q.append(f"OPEN: {proj} (assigned to {who}) is not in projects.csv.")
        alloc[who][month] += hours
        by_proj[who][month].append((proj, hours))
        team_hours[people[who].get("team", "")][month] += hours
        rate = people[who]["rate_value"]
        if rate is not None:
            labor[proj][month] += hours * rate

    months = sorted(months)
    rows, flags = [], []
    for who in sorted(people):
        cap = (people[who]["hours_week"] or 0) * HOURS_PER_MONTH_PER_WEEKLY_HOUR
        per_month = {}
        for m in months:
            h = alloc[who][m]
            pct = round(100 * h / cap, 1) if cap else None
            per_month[m] = pct
            if pct is not None and pct > over:
                causes = ", ".join(f"{p} {h:g}h" for p, h in sorted(by_proj[who][m]))
                extra = h - cap * over / 100
                flags.append(f"{who} is at {pct:g}% in {m}, {extra:.0f} hours over: {causes}.")
            elif pct is not None and pct < under:
                flags.append(f"{who} is at {pct:g}% in {m} (under {under:g}%): capacity to "
                             "give.")
        rows.append({"person": who, "role": people[who].get("role", ""),
                     "team": people[who].get("team", ""), "allocation_pct": per_month})

    team_load = {}
    for team in sorted(team_hours):
        cap = sum((p["hours_week"] or 0) for p in people.values() if p.get("team") == team)
        cap *= HOURS_PER_MONTH_PER_WEEKLY_HOUR
        team_load[team] = {m: (round(100 * team_hours[team][m] / cap, 1) if cap else None)
                           for m in months}

    return {
        "months": months,
        "people": rows,
        "teams": team_load,
        "labor_cost": {p: {m: round(labor[p][m], 2) for m in months} for p in sorted(labor)},
        "flags": flags,
        "open": sorted(set(open_q)),
        "uncosted": sorted({a["person"] for a in data["assignments"]
                            if a["person"] in people and people[a["person"]]["rate_value"] is None}),
        "method": ("Allocation = assigned hours / (weekly hours x 52 / 12). Team load counts each "
                   "person's hours on their own team. Labor cost = hours x the person's rate, or "
                   "their role's rate from rates.csv."),
    }


# ---------------------------------------------------------------- forecast

def _contract_forecast(c: dict, months_left: list[str], actual_by_month: dict,
                       milestones: list[dict], open_q: list[str]) -> dict:
    """Expected spend per future month for one contract, from its own terms."""
    kind = c.get("type", "")
    start, end = c.get("start", ""), c.get("end", "")
    active = [m for m in months_left if (not start or m >= start) and (not end or m <= end)]
    amount, rate, cap = _num(c.get("amount", "")), _num(c.get("rate", "")), _num(c.get("cap", ""))
    out = {m: 0.0 for m in months_left}
    name = f"{c['vendor']} ({c.get('contract') or kind})"
    if kind not in CONTRACT_TYPES:
        open_q.append(f"OPEN: {name} has contract type '{kind}'. Use one of "
                      f"{', '.join(CONTRACT_TYPES)}.")
        return out
    if kind in ("subscription", "retainer"):
        if amount is None:
            open_q.append(f"OPEN: {name} has no monthly amount.")
        else:
            for m in active:
                out[m] = amount
    elif kind in ("milestone", "fixed_fee"):
        sched = [x for x in milestones if x.get("contract") == c.get("contract")]
        if sched:
            for x in sched:
                if x["month"] in out:
                    out[x["month"]] += _num(x["amount"]) or 0.0
        elif kind == "fixed_fee" and amount is not None:
            all_months = _months(start, 120) if start else []
            term = [m for m in all_months if not end or m <= end]
            if term:
                for m in active:
                    out[m] = amount / len(term)
            else:
                open_q.append(f"OPEN: {name} is fixed fee with no start and end dates.")
        else:
            open_q.append(f"OPEN: {name} has no payment schedule in milestones.csv.")
    else:  # tm, tm_capped, usage: run rate of the last three months with spend
        recent = [v for _, v in sorted(actual_by_month.items())][-3:]
        avg = sum(recent) / len(recent) if recent else 0.0
        if not recent:
            open_q.append(f"OPEN: {name} is {kind} with no actuals yet, so there is no run "
                          "rate. Add a plan in usage_plan.csv.")
        for m in active:
            out[m] = avg
        if kind == "tm_capped":
            if cap is None:
                open_q.append(f"OPEN: {name} is capped time and materials with no cap.")
            else:
                spent = sum(actual_by_month.values())
                room = max(cap - spent, 0.0)
                for m in active:
                    take = min(out[m], room)
                    out[m], room = take, room - take
    return out


def cost_pack(data: dict) -> dict:
    s = data["settings"]
    fy = fiscal_months(s)
    as_of = s["as_of"]
    done = [m for m in fy if m <= as_of]
    left = [m for m in fy if m > as_of]
    pct_limit = float(s.get("variance_pct", 10))
    amt_limit = float(s.get("variance_amount", 50000))
    open_q: list[str] = []
    proj = {p["project"]: p for p in data["projects"]}

    # line key: (project, cost_type, vendor)
    actual = defaultdict(lambda: defaultdict(float))
    for a in data["actuals"]:
        if a["month"] not in fy:
            continue
        ct = a.get("cost_type", "")
        if ct not in COST_TYPES:
            open_q.append(f"OPEN: an actuals row for {a.get('project')} has cost type "
                          f"'{ct}'. Use one of {', '.join(COST_TYPES)}.")
            continue
        key = (a.get("project", ""), ct, a.get("vendor", ""))
        actual[key][a["month"]] += _num(a["amount"]) or 0.0

    forecast = defaultdict(lambda: defaultdict(float))

    # labor: from resource loading for the months left
    loading = resource_loading(data)
    open_q += loading["open"]
    for p, by_month in loading["labor_cost"].items():
        for m, v in by_month.items():
            if m in left:
                forecast[(p, "labor", "")][m] += v

    def _no_rate_note(p: str) -> str:
        who = sorted({a["person"] for a in data["assignments"]
                      if a["project"] == p and a["person"] in loading["uncosted"]})
        return f" Part of the gap: no rate for {', '.join(who)}." if who else ""

    # a labor plan far from what labor has actually cost is a forecast risk
    for p in proj:
        recent = [actual[(p, "labor", "")].get(m, 0.0) for m in done[-3:]]
        avg = sum(recent) / len(recent) if recent else 0.0
        plan = [forecast[(p, "labor", "")].get(m, 0.0) for m in left]
        if avg and plan:
            gap = (sum(plan) / len(plan) - avg) / avg
            worst = min(left, key=lambda m: forecast[(p, "labor", "")].get(m, 0.0))
            worst_gap = (forecast[(p, "labor", "")].get(worst, 0.0) - avg) / avg
            if abs(gap) <= 0.2 and worst_gap < -0.3:
                open_q.append(
                    f"RISK: The labor plan for {p} drops to "
                    f"{forecast[(p, 'labor', '')].get(worst, 0.0):,.0f} in {worst}, "
                    f"{100 * worst_gap:+.0f}% against the last three months' actual {avg:,.0f}. "
                    "Check whether people roll off or assignments are missing."
                    + _no_rate_note(p))
            if abs(gap) > 0.2:
                open_q.append(
                    f"RISK: The labor plan for {p} averages {sum(plan) / len(plan):,.0f} a month, "
                    f"{100 * gap:+.0f}% against the last three months' actual "
                    f"{avg:,.0f}. Check the assignments (missing people, rates or months) "
                    "before trusting the labor forecast." + _no_rate_note(p))

    # vendors: from each contract's own terms
    terms: dict = {}
    for c in data["contracts"]:
        key = (c.get("project", ""), "vendor", c["vendor"])
        out = _contract_forecast(c, left, actual.get(key, {}), data["milestones"], open_q)
        for m, v in out.items():
            forecast[key][m] += v
        terms[key] = c
        if (c.get("end") and as_of <= c["end"] <= _months(as_of, 4)[-1]
                and c.get("type") not in ("milestone", "fixed_fee")):
            open_q.append(f"RISK: {c['vendor']} ({c.get('contract')}) ends {c['end']}, "
                          "within three months. A renewal is not in the forecast.")
        if c.get("type") == "tm_capped" and _num(c.get("cap", "")):
            cap = _num(c["cap"])
            spent = sum(actual.get(key, {}).values())
            year = spent + sum(out.values())
            if year >= 0.8 * cap:
                open_q.append(f"RISK: {c['vendor']} ({c.get('contract')}) is forecast to use "
                              f"{100 * year / cap:.0f}% of its {cap:,.0f} cap by year end "
                              f"({100 * spent / cap:.0f}% used so far).")

    # cloud and ai: a plan if given, otherwise the three-month run rate
    planned = defaultdict(lambda: defaultdict(float))
    for u in data["usage_plan"]:
        planned[(u.get("project", ""), u["cost_type"], u.get("vendor", ""))][u["month"]] += \
            _num(u["amount"]) or 0.0
    for key, by_month in list(actual.items()):
        if key[1] not in ("cloud", "ai"):
            continue
        recent = [by_month[m] for m in done if m in by_month][-3:]
        avg = sum(recent) / len(recent) if recent else 0.0
        for m in left:
            forecast[key][m] += planned[key][m] if key in planned and m in planned[key] else avg
        if len(recent) >= 2 and recent[-2] and (recent[-1] - recent[-2]) / recent[-2] > 0.2:
            open_q.append(f"RISK: {key[2] or key[1]} for {key[0]} grew "
                          f"{100 * (recent[-1] - recent[-2]) / recent[-2]:.0f}% last month.")

    budget = defaultdict(float)
    vendor_budget = defaultdict(float)
    for b in data["budget"]:
        budget[(b["project"], b["cost_type"])] += _num(b["amount"]) or 0.0
        if b.get("vendor"):
            vendor_budget[b["vendor"]] += _num(b["amount"]) or 0.0

    lines = []
    keys = set(actual) | set(forecast)
    for key in sorted(keys):
        p, ct, vendor = key
        act = sum(actual[key].get(m, 0.0) for m in done)
        fc = sum(forecast[key].get(m, 0.0) for m in left)
        latest = actual[key].get(as_of, 0.0)
        last3 = [actual[key].get(m, 0.0) for m in done[-3:]]
        avg3 = sum(last3) / len(last3) if last3 else 0.0
        c = terms.get(key)
        n_left = len(left)
        if c and c.get("end"):
            n_left = len([m for m in left if m <= c["end"]])
        rr_latest, rr_3mo = act + latest * n_left, act + avg3 * n_left
        if c and c.get("type") in ("milestone", "fixed_fee"):
            rr_latest = rr_3mo = act + fc          # lumpy payments: the schedule is the run rate
        if c and c.get("type") == "tm_capped" and _num(c.get("cap", "")):
            rr_latest = min(rr_latest, _num(c["cap"]))
            rr_3mo = min(rr_3mo, _num(c["cap"]))
        lines.append({
            "project": p, "team": proj.get(p, {}).get("team", ""),
            "vertical": proj.get(p, {}).get("vertical", ""),
            "cost_type": ct, "vendor": vendor,
            "actuals_ytd": act, "forecast_remaining": fc, "full_year": act + fc,
            "run_rate_latest": rr_latest,
            "run_rate_3mo": rr_3mo,
            "latest_month": latest,
        })

    def roll(field: str) -> list[dict]:
        groups = defaultdict(lambda: defaultdict(float))
        for ln in lines:
            for k in ("actuals_ytd", "forecast_remaining", "full_year",
                      "run_rate_latest", "run_rate_3mo"):
                groups[ln[field]][k] += ln[k]
        out = []
        for name in sorted(groups):
            g = dict(groups[name])
            if field == "project":
                g["budget"] = sum(v for (bp, _), v in budget.items() if bp == name)
            elif field == "cost_type":
                g["budget"] = sum(v for (_, bct), v in budget.items() if bct == name)
            elif field in ("team", "vertical"):
                g["budget"] = sum(v for (bp, _), v in budget.items()
                                  if proj.get(bp, {}).get(field) == name)
            elif field == "vendor":
                g["budget"] = vendor_budget.get(name)
            else:
                g["budget"] = None
            _variance(g, pct_limit, amt_limit)
            out.append({field: name or "(none)", **g})
        return out

    def budget_lines() -> list[dict]:
        """At the grain the budget is set: project and cost type. Drivers show here."""
        groups = defaultdict(lambda: defaultdict(float))
        for ln in lines:
            for k in ("actuals_ytd", "forecast_remaining", "full_year",
                      "run_rate_latest", "run_rate_3mo"):
                groups[(ln["project"], ln["cost_type"])][k] += ln[k]
        out = []
        for (p, ct) in sorted(set(groups) | set(budget)):
            g = {k: groups[(p, ct)].get(k, 0.0) for k in
                 ("actuals_ytd", "forecast_remaining", "full_year", "run_rate_latest",
                  "run_rate_3mo")}
            g["budget"] = budget.get((p, ct))
            _variance(g, pct_limit, amt_limit)
            out.append({"budget_line": f"{p}: {ct}", "project": p, "cost_type": ct, **g})
        return out

    total = defaultdict(float)
    for ln in lines:
        for k in ("actuals_ytd", "forecast_remaining", "full_year", "run_rate_latest",
                  "run_rate_3mo"):
            total[k] += ln[k]
    total = dict(total)
    total["budget"] = sum(budget.values())
    _variance(total, pct_limit, amt_limit)

    for (bp, bct), v in budget.items():
        if not any(ln["project"] == bp and ln["cost_type"] == bct for ln in lines):
            open_q.append(f"OPEN: {bp} has a {bct} budget of {v:,.0f} but no actuals or "
                          "forecast. Is the spend missing, or the budget unused?")
    for p in proj:
        if not any(bp == p for bp, _ in budget):
            open_q.append(f"OPEN: {p} has no budget in budget.csv.")

    return {
        "currency": s.get("currency", "USD"),
        "fiscal_year": f"{fy[0]} to {fy[-1]}",
        "as_of": as_of, "months_done": len(done), "months_left": len(left),
        "threshold": f"more than {pct_limit:g}% or more than {amt_limit:,.0f}",
        "total": total,
        "by_budget_line": budget_lines(),
        "by_cost_type": roll("cost_type"),
        "by_project": roll("project"),
        "by_team": roll("team"),
        "by_vertical": roll("vertical"),
        "by_vendor": [r for r in roll("vendor") if r["vendor"] != "(none)"],
        "labor_incomplete": loading["uncosted"],
        "lines": lines,
        "loading": loading,
        "open": sorted(set(q for q in open_q if q.startswith("OPEN"))),
        "risks": sorted(set(q for q in open_q if q.startswith("RISK"))),
        "method": (
            "Actuals are summed from actuals.csv for months up to the as-of month. "
            "Forecast for the months left: labor from assignments x rates; subscriptions "
            "and retainers at their monthly amount until the contract ends; milestone and "
            "fixed-fee payments from milestones.csv (or a fixed fee spread over its term); "
            "time and materials, usage, cloud and AI at the average of the last three months "
            "(capped contracts stop at the cap; usage_plan.csv overrides). Full year = "
            "actuals + forecast. Run rate (latest) = actuals + the latest month x months "
            "left; run rate (3-month) uses the last three months' average. Run rates are "
            "projections, not commitments; they stop when a contract ends, never pass a cap, and "
            "for milestone and fixed-fee contracts equal the payment schedule. A row is flagged "
            "when its full-year forecast is over or under budget by more than the percent or the "
            "amount in settings. Team and vertical here are the project's (who owns the spend), "
            "not each person's home team."),
    }


def _variance(g: dict, pct_limit: float, amt_limit: float) -> None:
    b = g.get("budget")
    if not b:
        g["variance"], g["variance_pct"], g["flag"] = None, None, False
        return
    v = g["full_year"] - b
    g["variance"] = v
    g["variance_pct"] = 100 * v / b
    g["flag"] = abs(g["variance_pct"]) > pct_limit or abs(v) > amt_limit


# ------------------------------------------------------------------ output

def _money(v: float | None, cur: str) -> str:
    if v is None:
        return "-"
    sign = "-" if v < 0 else ""
    return f"{sign}{abs(v):,.0f}"


def loading_markdown(r: dict) -> str:
    span = f"Months: {r['months'][0]} to {r['months'][-1]}" if r["months"] else "No assignments."
    out = ["# Resource loading", "", span, ""]
    out += ["## By person (percent of capacity)", "",
            "| Person | Role | Team | " + " | ".join(r["months"]) + " |",
            "| --- | --- | --- | " + " | ".join("---:" for _ in r["months"]) + " |"]
    for p in r["people"]:
        cells = []
        for m in r["months"]:
            v = p["allocation_pct"][m]
            cells.append("-" if v is None else (f"**{v:g}%**" if v > 100 else f"{v:g}%"))
        out.append(f"| {p['person']} | {p['role']} | {p['team']} | " + " | ".join(cells) + " |")
    out += ["", "## By team (percent of capacity)", "",
            "| Team | " + " | ".join(r["months"]) + " |",
            "| --- | " + " | ".join("---:" for _ in r["months"]) + " |"]
    for t, by in r["teams"].items():
        out.append(f"| {t} | " + " | ".join("-" if v is None else f"{v:g}%" for v in by.values())
                   + " |")
    out += ["", "## Labor cost by project", "",
            "| Project | " + " | ".join(r["months"]) + " | Total |",
            "| --- | " + " | ".join("---:" for _ in r["months"]) + " | ---: |"]
    for p, by in r["labor_cost"].items():
        out.append(f"| {p} | " + " | ".join(f"{v:,.0f}" for v in by.values())
                   + f" | {sum(by.values()):,.0f} |")
    out += ["", "## Flags", ""] + ([f"- {f}" for f in r["flags"]] or ["- None"])
    if r["open"]:
        out += ["", "## Open questions", ""] + [f"- {q}" for q in r["open"]]
    out += ["", f"_Method: {r['method']}_", ""]
    return "\n".join(out)


def pack_markdown(c: dict) -> str:
    cur = c["currency"]
    m = lambda v: _money(v, cur)  # noqa: E731

    def table(rows: list[dict], key: str, title: str) -> list[str]:
        t = [f"## {title}", "",
             f"| {key.replace('_', ' ').title()} | Budget | Actuals YTD | Forecast left | Full year "
             "| Variance | Var % | Run rate (latest) | Run rate (3-mo) |",
             "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"]
        for r in rows:
            pct = "-" if r.get("variance_pct") is None else f"{r['variance_pct']:+.1f}%"
            name = r[key] + (" ⚑" if r.get("flag") else "")
            t.append(f"| {name} | {m(r.get('budget'))} | {m(r['actuals_ytd'])} | "
                     f"{m(r['forecast_remaining'])} | {m(r['full_year'])} | "
                     f"{m(r.get('variance'))} | {pct} | {m(r['run_rate_latest'])} | "
                     f"{m(r['run_rate_3mo'])} |")
        return t + [""]

    t = c["total"]
    pct = "-" if t.get("variance_pct") is None else f"{t['variance_pct']:+.1f}%"
    out = [
        "# Monthly cost pack", "",
        f"All amounts in {cur}. Fiscal year {c['fiscal_year']}, actuals through {c['as_of']} "
        f"({c['months_done']} months done, {c['months_left']} left). A variance is flagged "
        f"(⚑) when it is {c['threshold']}, over or under budget.", "",
        "## Totals", "",
        f"- Budget: {m(t['budget'])}",
        f"- Actuals to date: {m(t['actuals_ytd'])}",
        f"- Full-year forecast: {m(t['full_year'])} ({m(t.get('variance'))}, {pct} to budget)",
        f"- Run rate, latest month: {m(t['run_rate_latest'])}",
        f"- Run rate, 3-month average: {m(t['run_rate_3mo'])}", "",
    ]
    if c.get("labor_incomplete"):
        out += [f"**Labor is understated:** no rate for {', '.join(c['labor_incomplete'])}, so "
                "their hours count as zero until the rate is added.", ""]
    out += table(c["by_budget_line"], "budget_line", "By budget line (project and cost type)")
    out += table(c["by_cost_type"], "cost_type", "By cost type")
    out += table(c["by_project"], "project", "By project")
    out += table(c["by_team"], "team", "By team")
    out += table(c["by_vertical"], "vertical", "By vertical")
    if c["by_vendor"]:
        out += table(c["by_vendor"], "vendor", "By vendor")
    if c["risks"]:
        out += ["## Risks to the forecast", ""] + [f"- {q[6:]}" for q in c["risks"]] + [""]
    if c["open"]:
        out += ["## Open questions", ""] + [f"- {q}" for q in c["open"]] + [""]
    out += [f"_Method: {c['method']}_", ""]
    return "\n".join(out)
