# Releasing One More Thing

1. Bump `## Version:` in `OneMoreThing.toc`. It is the only place the version lives; the settings page reads it.
2. Add a section to the top of `CHANGELOG.md` for the new version. It becomes the release notes on CurseForge, Wago and GitHub.
3. Run `lua tests/harness.lua` and make sure everything passes.
4. **Test in the game before every release** (the mock tests check our assumptions, not Forever itself). Install the build in `_forever_\Interface\AddOns`, restart the game, and check:
   - Teleport into a city, and separately fly into a town: the card pops up by itself, with no `/omt` and no resting.
   - Open a trainer and a vendor, then type `/omt debug`: the first row shows a type (such as `available` or `unavailable`) and recipes are saved.
   - Learn a recipe from the card: it disappears from the card.
   Only release when all three pass.
5. Commit and push to `main`. Wait for CI to pass.
6. That's it: pushing a new `## Version` to `main` releases it. The Release workflow's tag job sees the TOC version isn't released yet, checks CHANGELOG.md has its section, tags it and starts the release job on that tag, which tests, builds and uploads. Pushes that don't change the version release nothing. The release job stops first if the `CURSEFORGE` secret (the CurseForge API token) is missing.
   (Backups: **Actions > Release > Run workflow**, or push a `v*` tag yourself.)

The Release workflow runs the tests, then the BigWigs packager builds the zip and uploads it to:
- **CurseForge**, when `## X-Curse-Project-ID:` is in the TOC and the `CURSEFORGE` secret is set (passed to the packager as CF_API_KEY).
- **Wago**, when `## X-Wago-ID:` is in the TOC and the `WAGO_API_TOKEN` secret is set.
- **GitHub Releases**, always.

The **Check CurseForge key** workflow runs on every push to main and only reads from CurseForge: it shows whether the `CURSEFORGE` secret is set and accepted, without uploading anything.

Secrets live in the repo settings (Settings > Secrets and variables > Actions). Never commit a key or token.
