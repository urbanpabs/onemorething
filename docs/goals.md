# Goals

How we know One More Thing is working, for the whole project and each part.
Each goal names its measure and where it's read today. A goal with no measure yet says "[no measure yet]"; we don't invent one.
The daily factory review judges every recommendation against these goals: which one it moves, and how we'd see it.

**Tripwires (Dec 30, issue #145).** Each goal with a measure says when its number means "stop patching, change the approach": a **Tripwire** (what we'd see) and **then** (what "different" means). A goal without one says "[no tripwire yet]"; we don't invent one. The daily review checks every tripwire first; when one fires, its first recommendation is the different approach, logged as a `"kind":"tripwire"` line (AGENTS.md, the factory page).

## The project
- **Players spend less time on friction, toil and backtracking.** [no measure yet] for steps saved directly.
  - [no tripwire yet]
- **Players find it and keep it.** CurseForge downloads (factory page, "Players" tile). CurseForge comments and Reddit threads, which Paula reads (agents can't load them) and turns into issues.
  - [no tripwire yet]: downloads alone don't say what to change.
- **Players trust it.** Player bug issues and "still broken" reports (GitHub issues, factory page journeys). Comments that call out a wrong row: [no measure yet] beyond reading them.
  - Tripwire: the same "still broken" or wrong-row report from two players after a fix shipped. Then: the fix missed the class; find the kind of miss and add the check that catches it (principle 16) before another fix.

## The card
- **The right thing at the right moment, and nothing wrong.** Escaped bugs per release: bugs players found after a release (factory page, change failure rate and the escaped bug list).
  - Tripwire: an escaped bug in two releases in a row, or any bug found by eye (a picture or a screenshot, `"found":"eye"`). Then: the checks have a gap; add the missing kind of check (a sweep, an audit, a property rule) before the fix.
  - Tripwire: the same area fixed 3 or more times in 14 days (trainer rank rows, Dec 20 to 29). Then: rethink that design and write the rules it must keep as property tests; don't add another fix.
- **Every row it can show is right.** The every-row sweep and the card sweeps pass (`lua tests/harness.lua`).
  - Tripwire: a row bug the sweeps and property tests passed. Then: add that rule to the property tests (`tests/property.lua`) or the every-row sweep, not only a one-case test.
- **Calm.** [no measure yet]: how often the card pops up, or is closed at once, in real play.
  - [no tripwire yet]: the Calm counts (#137) show only in bug reports so far.
- **Fits on screen in every language.** Font-measured sweeps in every locale pass (harness, `tests/locales.lua`).
  - Tripwire: text that runs past its space in game while the font-measured sweeps passed. Then: the fake fonts or layout differ from the game's; fix the measurement, not the string.

## The data
- **Correct.** The data audit against Forever's own client data passes (`data/audit.txt`, the weekly refresh report).
  - Tripwire: two player corrections to the same source in 14 days. Then: check that source's whole kind of data against a second witness, and report it upstream.
- **Complete.** Gaps listed in `data/audit.txt` (`noSource`, `borderDropped`) go down over time.
  - Tripwire: `noSource` or `borderDropped` goes up two weekly refreshes in a row. Then: find what changed in the source or the build before adding rows by hand.
- **Players' corrections land.** Each report in `data/seen/reports.txt` is in the data and checked by the harness. Mistakes reported upstream: [no measure yet].
  - Tripwire: a correction in `data/seen` that the built data disagrees with. Then: the harness already fails; fix the build rule that dropped it, not the one row.

## Releases
- **Small changes, shipped often, safely.** DORA on the factory page: release frequency, lead time for changes, change failure rate, time to restore.
  - Tripwire: change failure rate over 1 in 5 releases in a month, or banked work waiting over 7 days. Then: ship smaller packages; tell Paula once in the package.
- **Every test, every time.** Test count goes up and every run ends with "NO HIDDEN ERRORS" (harness; factory page tests by day). `luacheck *.lua` passes.
  - Tripwire: waiting on checks takes over a quarter of the time from issue to merged. Then: speed up or split the tests (the suite runs in about 3 minutes locally, Dec 31).
  - Tripwire: a rule in AGENTS.md broken again after it was written. Then: the rule isn't working; enforce it with a check in the suite.
- **Paula's call is easy.** Each package she gets has notes as players see them, who asked, and the suite result. [no measure yet] for how long she spends on one.
  - [no tripwire yet]

## The factory
- **Jobs run without help.** Uptime: runs that worked over all runs, and incidents (factory page, from the #98 run log).
  - Tripwire: uptime under 95% for a job over 7 days. Then: fix the job (its prompt, tools or limits), not the runs.
- **Paula answers fewer questions.** Toil lines: questions she had to answer, each with its fix (factory page, Toil panel).
  - Tripwire: the same toil question twice. Then: it becomes a rule, a default or a page signal, the same day.
- **Guardrails hold.** Guardrail lines: what a rule blocked, changed or flagged (factory page, from #98).
  - Tripwire: the same guardrail fires on the same kind of input 3 times in 7 days. Then: the rule or the job's prompt leaves a gap; close it at the source rather than catching it each time.
- **Agents carry the work.** Share of closed issues the agents handled, and spend per job (factory page, business case and engine room).
  - [no tripwire yet]
- **Calls Paula would make.** Of the calls jobs make for her (`"kind":"decision"` lines on #98), the share she keeps: (decisions minus overrides) over decisions, from the `"kind":"override"` lines. Read on the factory page once the kit shows it; until then, count the lines on #98.
  - Tripwire: Paula overrides more than 1 in 5 of the jobs' calls in a week, or the decision eval (`docs/evals/decisions.md`) misses a question. Then: a principle is missing or unclear; fix `docs/principles.md` and add the call to the eval.
- **Our ideas hold up.** Of the hypotheses tested (`"kind":"experiment"` lines on #98, Dec 31, issue #183), the share confirmed, wrong and unclear (factory page Night shift panel, #177, once it shows them; until then, count the lines on #98).
  - [no tripwire yet]: there are no experiment lines to judge by yet.
- **Issues move fast.** Time from issue to merged (factory page journeys and stage medians). A fix or small feature takes 10 to 15 minutes.
  - Tripwire: the median from issue to merged over 30 minutes for a week. Then: find the slow stage on the factory page and fix that stage.
