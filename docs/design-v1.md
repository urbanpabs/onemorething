# Design v1: the build spec

Paula approved this on Jan 2, 2027: "these menus are clean that's it -- we are ready for v1", then "i'm ready for you to go!"

- **The system:** `docs/design-system/` (README.md for principles and components, tokens.json for every color and size). Its live page: https://claude.ai/artifact/Y1RFA3ckiSzwhzAofbhKt3
- **The prototype, the picture to match:** https://claude.ai/artifact/7AYQXejX4Fx2WCz47JngiH (four windows: the card, the overview, settings, welcome). Both links are Paula's private pages; agents work from the words here and in `docs/design-system/`, and the live session checks the pictures against the prototype.
- `docs/design.md` stays: the patterns learned from Books on map. This file is how they become v1.

## Rules for every v1 build

1. **Restyle, don't rebuild.** Every feature the addon has today keeps its code and its saved value; v1 changes how it looks and where it sits. The reuse list below names them. A build that writes a second version of one of them is wrong.
2. **Tokens, not numbers.** Colors and sizes come from one Lua table that mirrors `docs/design-system/tokens.json` (in `Skin.lua`, #223). A test fails when the two differ, or when a window file writes a hex color of its own.
3. **Two themes.** Forever (the game's gold dialog edge, warm dark brown) and Modern (flatter, cooler). The setting is `theme`; Forever is the default. Never call it Classic: that is another game.
4. **Icons carry the signal, words on hover.** Tabs, categories and sources are icons. Every icon has a tooltip and a screen-reader name. Color never works alone.
5. **Pictures before merge.** Each build renders its window (`OMT_RENDER`, `tools/render_card.py`) in both themes and puts them beside the matching prototype window in the pull request. Each build's issue carries `needs-paula`: Paula looks at the pictures and says go.
6. **Add, never take away** (`docs/principles.md` 25). Every row, button and setting stays reachable, with the click budget (#219).

## What we already have (reuse list)

- Character portraits: `ns.PortraitIcon` (race and gender, class icon, silhouette, new race art by `ns.ArtExists`) and `ns.LiveFace` (your own face, setting `liveFace`), Card.lua, #75, #151, #163.
- Profession icons: `PROF_ICON` and `db.profIcons`, Card.lua.
- Skill colors on rows, the gray rule (#203), waypoints and "Waypoints to all", the row menu on right-click (`rowMenu`, #205), the fade-out (#204), the combat tuck, compact and tabbed card layouts (`compact`, `cardTabs`).
- New looks (Looks.lua), Worth selling prices, food for alts, Collections (Collections.lua), Calm (Calm.lua), What's new (WhatsNew.lua), the welcome window (Welcome.lua), the settings page and minimap button (Options.lua).
- Translations: every new word through `ns.T`, in all four languages.

## The windows, in build order

Each is its own issue. The paused pull requests (#216, #217, #218, #227, #228) are starting points: keep what fits this spec, drop the rest.

1. **Skin (#223, PR #227).** The tokens table, both themes, the window frame, tabs, panels, buttons, the medallion and the skull. Everything else builds on it, so it goes first.
2. **The card (#214, PR #217).**
   - Character tabs are portraits (reuse list) with a count badge and a class-color stripe.
   - Under them, the character banner: portrait, name, "Level 12 Dwarf Warrior", spec, faction crest, two or three good-to-know chips (profession ranks, hearth, rested), over the home zone's picture (the game's own zone art where the client has it; the start zone by race).
   - Groups are medallions with a count: the gold pin for here now, coins for worth selling, a letter for your alts.
   - Mob drops get danger skulls (below).
   - Footer: one hint line, "Waypoints to all" and "Later".
3. **The overview (#212, PR #216).**
   - A left rail: Professions, Collections, Characters, Settings.
   - Professions are icon tabs with a bar and the rank; the picked one's name shows at the right.
   - The hero: a ring, the next step in words, the milestones 75 to 300, one Waypoint button, and the profession's own art faint behind it, never over words or numbers.
   - Search plus two filters, then two-column tiles.
   - Collections: an account bar and a have/don't-have icon grid per character.
   - Characters: a hero card each, with the banner above, and the next thing to do.
4. **Settings (#213, PR #218).** Icon tabs (Recipes, Interface, Sound, Auctions, Alts, Alerts) with the open one's name beside them, the "which character" strip, one straight column of controls, sub-options indented and dimmed when their parent is off, segmented choices, one help line per panel, Defaults, and "Preview the card".
5. **Welcome (#224, PR #228).** The hero with drifting motes (none with reduced motion), eight feature cards, the three commands, the theme choice, Settings and "Let's go".

## Danger skulls (Paula, Jan 2: "better to err on side of caution we don't want folks mad they got killed going for loot")

On a mob drop, the mob's level against the character's:

| Mob level minus yours | Skulls |
|---|---|
| 3 or more below | none |
| -2 to +2 | 1 gold |
| +3 or +4 | 2 gold |
| +5 or more | 3 red |

A range of levels counts its top. The tooltip says it in words ("Well above you: bring a friend"). Mob levels come from ForeverDB's creature data into `Data.lua` (`tools/make_data.lua`); a mob with no known level shows no skulls, never a guess. Tested at each boundary.

## Measures

- Every window: a picture per theme, the click budget (#219), and no text cut off in any of the four languages.
- The tokens test (rule 2).
- The factory logs each window's build like any other issue, so the time from go to merged shows per window.
