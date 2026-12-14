# Notes for agents working on One More Thing

One More Thing is a World of Warcraft: Forever addon (client 1.60.1, Interface 16001) by urbanpabs.
When a player arrives near a vendor or trainer with recipes for them (any way of arriving, no resting), it shows a small card of profession recipes they can pick up there. A once-a-second distance check in `ns.Check` drives it.

## Layout
- `OneMoreThing.toc` load order and metadata. The version lives only here.
- `Data.lua` generated built-in data. Never edit by hand; rebuild with `tools/make_data.lua`. ForeverDB's source is public at github.com/foreverfraddons/forever-db (clone it and point FOREVERDB and FOREVERDB_FULL at its folders); check it for a newer version before each release.
- `Core.lua` saved settings, known-recipe detection, merchant and trainer scans, `ns.Errands`, waypoints, events, `/omt`.
- `Card.lua` the card, the small reminder pill and tooltips.
- `Options.lua` the settings page and minimap button (LibDBIcon).
- `Welcome.lua` the first-login getting-started window.
- `Libs/` embedded libraries (LibStub, CallbackHandler, LibDataBroker, LibDBIcon). Keep their licenses.
- `tests/harness.lua` mock WoW client. Run `lua tests/harness.lua` from the repo root before every commit.

## Rules
- Forever has "secret" values: guard anything read from tooltips or unit APIs with `issecretvalue` (see `Secret` in Core.lua).
- Do not touch protected UI from addon code, and keep frames out of Blizzard's layout code, to avoid taint.
- A new file or a TOC change needs a full client restart in game; editing existing files only needs `/reload`.
- License is GPL-3.0 because of ForeverDB data. Never use data from Blackthornes (all rights reserved).
- User-facing text: plain, warm, short. US English. No em dashes.
- Every change that players see gets a line in CHANGELOG.md.
- Releases: follow RELEASING.md. Never commit API keys or tokens.

## Shipping (Paula, Dec 14: keep it one simple path)
Paula decides when to release; everything else is the agent's job, done in one go.
- **"Ship it" or "push banked updates" ships everything that's ready.** Merge every open pull request of ours that is green, include anything already on main that isn't released, bump `## Version` once, push, and confirm the release ran. One release, never one per fix, and never a second "ship it" for work found along the way.
- **Nothing waits half done.** Never leave a merged change unreleased without saying so. At the start of a live session, check for open pull requests and for commits on main since the last tag, and tell Paula in one line what is waiting.
- **One owner per change.** Before starting work, check open pull requests and recent commits; if a change in flight touches the same thing, build on it instead of starting a parallel one.
- **A fix that turns up a root cause goes in the same pull request**, not a new one, unless the first one has already shipped.
- **Never merge Data.lua by hand.** After merging main into a branch, rebuild it from the merged `tools/make_data.lua` and the same ForeverDB version.
- **Branches clean themselves up** (GitHub deletes them on merge). Don't push to a branch whose pull request is already merged.
- The scheduled hourly job only opens pull requests. Paula's "ship it" in a live session releases them with everything else.

## Testing (what Dec 12, 2026 taught us)
Every bug a player or Paula finds in game should have been caught here. When one gets through, fix the test world too, not just the code.
- **Failing test first.** Before a fix, write the test that fails without it, run it, and confirm it fails for the right reason. Then fix.
- **The fake game is strict.** Unknown frame fields are nil, as in the real game, and only methods listed in `NOOP` are callable no-ops. Add a method there only when the real client has it. Never go back to "anything returns a function": that hid a real bug.
- **No hidden errors.** The addon's error guard (`ns.Guard`) keeps errors quiet in game. The harness collects them and fails the run if any happened. Don't clear `db.errors` to make a run pass.
- **Teach the fake game every surprise.** When the real client behaves differently from the mock (training Journeyman replaces the Apprentice spell, other addons redraw item tooltips, master trainers refuse low-skill students), model that behavior in the harness and keep it.
- **Old saved data.** `tests/fixtures/saved-*.lua` hold OneMoreThingDB the way older versions left it. When a release changes what's saved, add a fixture in the old shape and assert the card still works on it.
- **Settings follow the card.** Any setting change must update an open card at once; the harness checks this through the settings page.
- **Data sources, best first** (measured against players' exports, Dec 12, 2026): what players saw (`data/seen`) > ForeverDB.net's addon (trainer skills, and its flags for recipes not in Forever) > Fatedfr's ForeverDB (NPCs, places, vendor lists, drops) > RecipeFinder (Forever's new trainer recipes; an older copy of ForeverDB.net's data) > where a recipe turns yellow (skill fallback). No source alone gets trainer skills right: Forever re-tuned many, so exports matter most.
- **Two witnesses.** A vendor recipe needs ForeverDB and ForeverDB.net to agree, or a player export (ForeverDB.net only keeps a few vendors for widely sold items: its silence there isn't evidence). Trainer skills are marked confirmed only when both agree or a player saw them; others show "~".
- **Weekly data refresh.** `.github/workflows/data-refresh.yml` (Mondays, or run it by hand) clones ForeverDB fresh, rebuilds from `data/sources` and `data/seen`, runs the tests, and opens a pull request with `tools/data_report.lua`'s plain report. It never releases: Paula says ship. Update `data/sources` when ForeverDB.net's addon or RecipeFinder publish new data (see its README).
- **What players saw beats the data.** `data/seen/*.txt` are `/omt export`s from players (no names). `tools/make_data.lua` applies them, and the harness checks the built-in data agrees with every one. Add new exports there and rebuild.
- **Built-in data is a guess.** Rows from the data (a skill of 0, a trainer who turns you away) can be wrong. Prefer what the player's own scans saw, and turn in-game screenshots of trainers and vendors into tests.
- **Text with fixed room has a budget.** Lines that must fit a fixed space (the settings credit line, `ns.CREDITS_MAX`) have a length the harness checks. When you lengthen on-screen text, check its budget or add one.
- **What tests can't see.** Layout and truncation need Paula's screenshots. Ask for one after any visual change before shipping.
- **"Still broken" after a release:** first check the version that's actually loaded: `/run print(C_AddOns.GetAddOnMetadata("OneMoreThing","Version"))`. CurseForge can lag behind.

- **Sweep the combinations, check the rules.** One example test only proves the case you thought of. For the card and the settings page, the harness tries every combination (sections present, rows per section, which headings are folded, Show all and every scroll position; every setting that's ticked, open or installed, and 0 to 5 professions) and checks rules that must always hold: no heading without something under it, nothing lost when it all fits, a steady height while scrolling, every line inside its column, the right column above the buttons. A new card or settings feature adds its states to the sweep and its rules to the checks.
- **Put the bug back.** After a fix, undo it once and watch the test fail, so you know the test can see it.
