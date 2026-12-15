#!/bin/sh
# Pictures of the card (issue #42): every state of the card text sweep, and the posting images
# for a release (1200x675, for Reddit and the CurseForge gallery).
#
#   tools/posting_images.sh [OUT]       (OUT defaults to $TMPDIR/onemorething-pictures; keep the
#                                        pictures out of the repo, never commit them)
#
# Runs the full test suite with OMT_RENDER set, so the harness writes what each card state draws
# (tests/render.lua), then tools/render_card.py draws them with the game's fonts:
#   OUT/sweep/*.png      every card text sweep state (both styles, full and compact, scrolled)
#   OUT/states/*.png     the posting states (Kaldares and Rime)
#   OUT/post-*.png       the posting images; OUT/new-*.png for what CHANGELOG's Unreleased adds
# Needs lua (5.1), python3 with Pillow and fontTools, git, and network to fetch the fonts and art
# into the cache (OMT_RENDER_CACHE, default ~/.cache/onemorething-render) the first time.
set -e
cd "$(dirname "$0")/.."
OUT=${1:-${TMPDIR:-/tmp}/onemorething-pictures}
DUMPS=$(mktemp -d)
trap 'rm -rf "$DUMPS"' EXIT
if ! OMT_RENDER="$DUMPS" lua tests/harness.lua > "$DUMPS/harness.log" 2>&1; then
  tail -20 "$DUMPS/harness.log"
  echo "posting_images: the test suite failed; no pictures" >&2
  exit 1
fi
grep "RENDER DUMPS PASSED" "$DUMPS/harness.log"
tail -1 "$DUMPS/harness.log"
python3 tools/render_card.py all "$DUMPS" "$OUT" --changelog CHANGELOG.md
