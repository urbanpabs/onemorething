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
4. **Smallest version.** The smallest change that tests the idea, with its switch, and whether it starts on or off (principle 4). Ship that first; list what's left.
5. **Ask Paula** only when:
   - two principles conflict, or the ask breaks one;
   - it's hard to undo (saved data players would lose, a public name, anything outside the repo);
   - it brings a new data source or an outside service.
   Otherwise make the conservative call, write it down, and keep going.

