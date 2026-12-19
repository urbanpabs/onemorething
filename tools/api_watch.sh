#!/bin/sh
# Watch Blizzard's API changes (issue #71): pull the newest WoW Forever client documentation,
# and check every game function and event the addon uses against it.
#
#   tools/api_watch.sh            prints one of:
#     UNCHANGED <build>           the mirror has the build we already check against
#     CLEAN <build>               a new build; nothing we use was removed or limited differently
#                                 (the new docs are copied into data/sources/api, ready to commit)
#     IMPACT <build>              a new build changes something we use; the list follows
#                                 (docs copied too, so the failing check shows it)
#
# The documentation comes from github.com/Ketho/wow-ui-source-forever, which mirrors the live
# client (not the PTR: PTR changes come from the news watch). Needs git, lua and network.
set -e
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
git clone -q --depth 1 https://github.com/Ketho/wow-ui-source-forever "$TMP/src"
NEW=$(sed -n 's/^\([0-9]*\.[0-9]*\.[0-9]*\)\.\([0-9]*\).*/\1 build \2/p' "$TMP/src/version.txt" | head -1)
COMMIT=$(git -C "$TMP/src" log -1 --format='%h, %ad' --date=format:'%b %-d, %Y')
OLD=$(sed -n 's/.*\*\*\([0-9.]* build [0-9]*\)\*\*.*/\1/p' data/sources/api/README.md | head -1)
if [ -n "$NEW" ] && [ "$NEW" = "$OLD" ]; then echo "UNCHANGED $OLD"; exit 0; fi
D=data/sources/api/Blizzard_APIDocumentationGenerated
rm -rf "$D" && cp -r "$TMP/src/Interface/AddOns/Blizzard_APIDocumentationGenerated" "$D"
sed -i "s/\*\*$OLD\*\*/**$NEW**/; s/(commit [^)]*)/(commit $COMMIT)/" data/sources/api/README.md
if lua tests/harness.lua > "$TMP/log" 2>&1; then
  OMT_API_BASELINE=write lua tests/harness.lua > /dev/null 2>&1
  echo "CLEAN $NEW"
else
  echo "IMPACT $NEW"
  sed -n '/changed against tests\/api-baseline.txt/,/^stack traceback/p' "$TMP/log" | grep -v '^stack traceback'
  grep -A12 "doesn't document" "$TMP/log" | head -20 || true
fi
