# Releasing One More Thing

1. Bump `## Version:` in `OneMoreThing.toc`. It is the only place the version lives; the settings page reads it.
2. Add a section to the top of `CHANGELOG.md` for the new version. It becomes the release notes on CurseForge, Wago and GitHub.
3. Run `lua tests/harness.lua` and make sure everything passes.
4. Commit and push to `main`. Wait for CI to pass.
5. Push the tag last, on its own: `git tag v0.7.0 && git push origin v0.7.0`. A tag whose build failed can't be pushed again, so check CI first.

The Release workflow runs the tests, then the BigWigs packager builds the zip and uploads it to:
- **CurseForge**, when `## X-Curse-Project-ID:` is in the TOC and the `CF_API_KEY` secret is set.
- **Wago**, when `## X-Wago-ID:` is in the TOC and the `WAGO_API_TOKEN` secret is set.
- **GitHub Releases**, always.

Secrets live in the repo settings (Settings > Secrets and variables > Actions). Never commit a key or token.
