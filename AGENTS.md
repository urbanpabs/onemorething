# Notes for agents working on One More Thing

One More Thing is a World of Warcraft: Forever addon (client 1.60.1, Interface 16001) by urbanpabs.
When a player arrives near a vendor or trainer with recipes for them (any way of arriving, no resting), it shows a small card of profession recipes they can pick up there. A once-a-second distance check in `ns.Check` drives it.

## Layout
- `OneMoreThing.toc` load order and metadata. The version lives only here.
- `Data.lua` generated built-in data. Never edit by hand; rebuild with `tools/make_data.lua`.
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
