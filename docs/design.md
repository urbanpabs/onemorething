# Design reference: what "crisp" means for our windows

Paula, Jan 2, issue #222, with a screenshot of Books on map Forever v3.0.3: "this addon is spectacular from a user experience we should aspire! i'm not asking for you to copy code but the user experience here is what we need to incorporate -- love how the data is presented; clean, simple interface. It's 'crisp'."

The v1 build spec that applies these is `docs/design-v1.md` (approved Jan 2).

These are patterns, not code. Books on map Forever's code and textures have no license: learn the technique, write our own, copy nothing (AGENTS.md Rules; `docs/principles.md` on other addons).

## The eight patterns

1. **One window, a left rail of sections,** each an icon with its word under it. You always know where you are, and any section is one click away.
2. **A hero strip that answers "what's next?"** A big progress ring, the next goal in words, and a milestone track with the reached steps lit. It motivates, not just informs.
3. **One primary action,** in the accent color. Everything else is quieter.
4. **Search plus two filters, no more.** Filters only hide; counts say what's hidden.
5. **Rows as tiles in a two-column grid:** icon, name, one line of where, then exactly two affordances (map, done). The rest goes in the tooltip.
6. **Sections with a fold and a count.**
7. **A footer with at most two buttons and one hint line,** in place of instructions in every row.
8. **One accent color,** even spacing, one corner radius, and a translucent dark panel that still lets the game show.

## Where each window uses them

- **Overview (#212):** all eight. The rail: Professions, Collections, Characters, Settings.
- **Collections overview (#45):** a Collections section in the same window, brought up on purpose, separate from the card.
- **Welcome page (#224):** the grid of feature tiles (5), the one primary action (3) and the look (8).
- **Card (#214, #219):** stays the light pop-up. It borrows the row rule (5) and the one-hint footer (7), and keeps its click budget (#219).
- **The look itself (#223):** `Skin.lua`, our own textures and one gold-and-dark palette.

## Checks when building a window

- Each pattern it claims is visible in its pictures (AGENTS.md, Pictures before merge), and the fresh reviewer is asked about it.
- Nothing but the primary action uses the accent color.
- No row carries instructions; the footer's hint line does.
- Every use case the window serves fits its click budget (#219).
- Add, never take away (`docs/principles.md` 25): a redesign keeps every row and button reachable.
