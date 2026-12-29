# Goals

How we know One More Thing is working, for the whole project and each part.
Each goal names its measure and where it's read today. A goal with no measure yet says "[no measure yet]"; we don't invent one.
The daily factory review judges every recommendation against these goals: which one it moves, and how we'd see it.

## The project
- **Players spend less time on friction, toil and backtracking.** [no measure yet] for steps saved directly.
- **Players find it and keep it.** CurseForge downloads (factory page, "Players" tile). CurseForge comments and Reddit threads, which Paula reads (agents can't load them) and turns into issues.
- **Players trust it.** Player bug issues and "still broken" reports (GitHub issues, factory page journeys). Comments that call out a wrong row: [no measure yet] beyond reading them.

## The card
- **The right thing at the right moment, and nothing wrong.** Escaped bugs per release: bugs players found after a release (factory page, change failure rate and the escaped bug list).
- **Every row it can show is right.** The every-row sweep and the card sweeps pass (`lua tests/harness.lua`).
- **Calm.** [no measure yet]: how often the card pops up, or is closed at once, in real play.
- **Fits on screen in every language.** Font-measured sweeps in every locale pass (harness, `tests/locales.lua`).

## The data
- **Correct.** The data audit against Forever's own client data passes (`data/audit.txt`, the weekly refresh report).
- **Complete.** Gaps listed in `data/audit.txt` (`noSource`, `borderDropped`) go down over time.
- **Players' corrections land.** Each report in `data/seen/reports.txt` is in the data and checked by the harness. Mistakes reported upstream: [no measure yet].

## Releases
- **Small changes, shipped often, safely.** DORA on the factory page: release frequency, lead time for changes, change failure rate, time to restore.
- **Every test, every time.** Test count goes up and every run ends with "NO HIDDEN ERRORS" (harness; factory page tests by day). `luacheck *.lua` passes.
- **Paula's call is easy.** Each package she gets has notes as players see them, who asked, and the suite result. [no measure yet] for how long she spends on one.

## The factory
- **Jobs run without help.** Uptime: runs that worked over all runs, and incidents (factory page, from the #98 run log).
- **Paula answers fewer questions.** Toil lines: questions she had to answer, each with its fix (factory page, Toil panel).
- **Guardrails hold.** Guardrail lines: what a rule blocked, changed or flagged (factory page, from #98).
- **Agents carry the work.** Share of closed issues the agents handled, and spend per job (factory page, business case and engine room).
- **Calls Paula would make.** Of the calls jobs make for her (`"kind":"decision"` lines on #98), the share she keeps: (decisions minus overrides) over decisions, from the `"kind":"override"` lines. Read on the factory page once the kit shows it; until then, count the lines on #98.
- **Issues move fast.** Time from issue to merged (factory page journeys and stage medians). A fix or small feature takes 10 to 15 minutes.
