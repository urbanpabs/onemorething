# Retired rules

Rules AGENTS.md no longer holds, each with the date it was retired and what replaced it (Dec 31, issue #181). Runs read AGENTS.md, not this file: it is the record, kept so nobody has to dig through git to learn why a rule went away. Retire, don't delete: a rule replaced in AGENTS.md moves here, as written.

## Learning from other addons

**Retired:** Dec 31, issue #181. **Replaced by:** `docs/principles.md` 11 and 12, which say the same thing with their sources (and the hourly job's rule).

> **Learning from other addons.** Read anything public for ideas. Take ideas only from open-licensed addons and write our own code, never pasting theirs (the hourly job's rule; `docs/principles.md` 11), and credit the author and addon in CHANGELOG.md and the README. Respect an explicit "no" in a license. Step aside if that addon is installed.

## Failing test first

**Retired:** Dec 31, issue #181. **Replaced by:** "Test first, then put the bug back" in Testing, which now says the whole loop: failing test first, for the right reason, then fix, then undo once.

> **Failing test first.** Before a fix, write the test that fails without it, run it, and confirm it fails for the right reason. Then fix.

## GitHub releases here are immutable (Dec 15)

**Retired:** Dec 31, issue #181. **Replaced by:** "The GitHub release gets its zip (Dec 29)": the release job now makes a draft, attaches the zip and then publishes, and fails if the zip is missing.

> **GitHub releases here are immutable (Dec 15).** The release job's CurseForge and Wago uploads succeed; attaching the zip to the GitHub release fails with "Cannot upload assets to an immutable release" (true since at least v0.10.17). Players get it from CurseForge and Wago, so that error alone doesn't mean the release failed: check for "Success!" after both uploads.

## Every issue becomes a test

**Retired:** Dec 31, issue #181. **Replaced by:** `docs/principles.md` 15, and "Test first, then put the bug back" in Testing.

> **Every issue becomes a test (by Dec 22, #105).** Nobody can test every scenario, so each bug found gets a test before the fix, and every release runs them all. That is how we ship without fear.

## Fix the class, not just the case

**Retired:** Dec 31, issue #181. **Replaced by:** `docs/principles.md` 16, and "Sweep the combinations, check the rules" and "The data audit and the every-row sweep" in Testing.

> **Fix the class, not just the case (Dec 14; by Dec 22, #105).** Players shouldn't be our QA. For every report, ask what kind of miss it is and add the check that would have caught every case of it (a data audit against Forever's own client data, a sweep over every row), then fix the report.

## Iterate forward

**Retired:** Dec 31, issue #181. **Replaced by:** `docs/principles.md` 24.

> **Iterate forward (by Dec 22, #105).** Describe what the code does now; never frame a change as reverting.

## Be rational, not absolute

**Retired:** Dec 31, issue #181. **Replaced by:** `docs/principles.md` 22.

> **Be rational, not absolute (Paula, Dec 14).** One More Thing is free, built at Paula's own cost, and openly credits its sources. Judge gray areas by what the addon community actually does and by real risk, not the strictest reading. Flag a real concern once, in one line, then follow her call.

## Do one thing well; grow by modules

**Retired:** Dec 31, issue #181. **Replaced by:** `docs/principles.md` 7.

> **Do one thing well; grow by modules (Paula, Dec 15).** Players dislike addons that try to do everything. The core is the card: the right thing at the right moment, where you're standing. A new area that isn't that (a journal, achievements, collections beyond recipes) ships as an optional module players can leave out, the way EasyFind ships its core plus separate extensions. Before adding a feature to the core, ask whether it is the card's job.

## We are not a data source

**Retired:** Dec 31, issue #181. **Replaced by:** `docs/principles.md` 8; the how-to (audit, gaps, upstream reports) is in "The data audit and the every-row sweep".

> **We are not a data source (Paula, Dec 14).** Others curate Forever's data better than we would; our difference is the proactive card: the right thing at the right moment. Never build or run our own crowdsourced dataset. Improve how we use theirs: check it against Forever's own client data (#23), handle gaps and errors gracefully (say "may" or "~", never crash, never promise), and when we find a mistake in a source, fix it in our build and report it upstream to that source.

## Game client data is an accepted risk

**Retired:** Dec 31, issue #181. **Replaced by:** `docs/principles.md` 14, and LICENSE-DATA.txt for the credits.

> **Game client data is an accepted risk (Paula, Dec 14).** Using data and assets that come from the game client (wago.tools tables such as SkillLineAbility, Blizzard's interface documentation, art and fonts for tests) is what the addon community has done for 20 years, and we say openly where our data comes from (LICENSE-DATA.txt, the settings page). Keep crediting every source, and never ship Blizzard's files themselves inside the addon.
