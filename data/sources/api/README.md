# Blizzard's API documentation for WoW Forever

`Blizzard_APIDocumentationGenerated/` is Blizzard's generated API documentation for the
WoW Forever client, **1.60.1 build 71427**, copied unchanged from
github.com/Ketho/wow-ui-source-forever (commit 28a0b341, Dec 14, 2026), which mirrors the
client's interface code. The same files come out of the game with `/exportinterfacefiles code`.

Only the documentation is kept here. It is used by the tests (`tests/apicheck.lua`, issue #41)
to check that every game function, namespace, enum, event and widget method the addon uses is
one Forever's client has. It is never part of the addon (`.pkgmeta` ignores `data/`).

To update for a new client build: copy the folder again from the mirror (or the in-game export),
update the build and commit above, and run `lua tests/harness.lua`.
