# Checking a new ask or idea

Before building something new, answer these in a few lines. Put the answers in the pull request, or in the package when it's a choice made for Paula.
Use [principles.md](principles.md) and [goals.md](goals.md).

1. **Principles.** Which principles does it serve? Does it break any? Name them by number.
2. **Goal.** Which goal should it move, and how would we see it move? If that goal has no measure yet, say so.
3. **Evidence.** What do we already know?
   - Data: does a source we use have it, and do two witnesses agree? (`data/audit.txt`, the data build)
   - Players: issues, `data/seen` exports and reports, comments Paula pasted.
   - Other addons: does one already do it? If it's installed, we step aside. Check its license before reading its code for ideas.
   - The game: does Forever have the API? (`data/sources/api`, `tests/apicheck.lua`). If only an in-game test can tell, say so.
4. **Hypothesis, tested the cheapest way first (Dec 31, issue #183; principle 27).** Write it in this form: "We believe [change] will [result for the player or the factory]. We'll know because [measure or check]." If the issue has none, the hourly job posts one with its claim, and builds only once it's there (`lua tools/hypothesis.lua <issue text>` says "write" or "build"). Then test it, cheapest first:
   1. a measure from what we already have: the #98 log, `/omt mem`, the suite's report;
   2. a throwaway prototype, or a picture from `tests/render.lua`, for anything a player sees;
   3. an experiment on a branch that's closed unmerged if it fails (the #175 loop).
   Write the result on the issue: confirmed, wrong or unclear, with the numbers or pictures. Wrong means close or rewrite the issue, not build it anyway.
5. **Smallest version.** The smallest change that tests the idea, with its switch, and whether it starts on or off (principle 4). Ship that first; list what's left.
6. **Ask Paula** only when:
   - two principles conflict, or the ask breaks one;
   - it's hard to undo (saved data players would lose, a public name, anything outside the repo);
   - it brings a new data source or an outside service.
   Otherwise make the conservative call, write it down, and keep going.


# The daily factory review

The daily review reads #98 and the factory page, then recommends what to change. It works in this order (Dec 30, issue #145):

1. **Tripwires first.** Check every Tripwire in [goals.md](goals.md) against what the log and the page show. When one fires, the review's first recommendation is that tripwire's "then" (the different approach), not another fix, and it logs `{"at":…,"job":"daily-review","kind":"tripwire","goal":"<the goal>","saw":"<what crossed the line>","change":"<the different approach>"}` on #98.
2. **The decision eval, weekly.** Run [evals/decisions.md](evals/decisions.md) with a fresh agent that has only the three docs files, and log its `"kind":"eval"` line. Each miss is a principle to fix.
3. **Then the rest.** Judge each other recommendation against a goal: which one it moves, and how we'd see it.
