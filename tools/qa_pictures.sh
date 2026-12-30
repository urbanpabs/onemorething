#!/bin/sh
# Pictures of every card state a change touches, for review by eye before merge (issue #143).
#
#   tools/qa_pictures.sh [BASE] [HEAD] [OUT]
#
# BASE defaults to origin/main; HEAD defaults to the files as they are now (committed or not).
# OUT defaults to $TMPDIR/onemorething-qa; keep it out of the repo, never commit the pictures.
#
# A change touches the card when it changes any file the addon loads (the TOC's list, except
# Libs/), the TOC, Media/, data/, tools/make_data.lua or the card's test states (tests/render.lua,
# tests/cardtext.lua). Otherwise this says so and draws nothing.
#
# It runs the suite with OMT_RENDER on BASE and on HEAD, and tools/qa_pictures.py picks every
# posting state plus each sweep state that is new or draws differently (one per distinct set of
# words). tools/render_card.py draws them, and OUT gets:
#   OUT/states/*.png, OUT/sweep/*.png   the pictures
#   OUT/picked/lines.md                 every picked state's words, and what changed ones said before
#   OUT/review.html                     one page with all of it, to publish as a private artifact
# Then a fresh agent reviews them (AGENTS.md, "Pictures before merge").
set -e
cd "$(dirname "$0")/.."
REPO=$(pwd)
BASE=${1:-origin/main}
HEAD=${2:-}
OUT=${3:-${TMPDIR:-/tmp}/onemorething-qa}
WORK=$(mktemp -d)
cleanup() {
  for w in "$WORK/base" "$WORK/head"; do [ -d "$w" ] && git -C "$REPO" worktree remove --force "$w" 2>/dev/null; done
  rm -rf "$WORK"
}
trap cleanup EXIT

if [ -n "$HEAD" ]; then CHANGED=$(git diff --name-only "$BASE" "$HEAD"); else CHANGED=$(git diff --name-only "$BASE"; git ls-files --others --exclude-standard); fi
LOADED=$(grep -v '^#' OneMoreThing.toc | tr -d '\r' | tr '\\' '/' | grep -v '^Libs/' | grep -v '^[[:space:]]*$')
TOUCHES=""
for f in $CHANGED; do
  case "$f" in
    OneMoreThing.toc|Media/*|data/*|tools/make_data.lua|tests/render.lua|tests/cardtext.lua) TOUCHES="$TOUCHES $f" ;;
    *) if echo "$LOADED" | grep -qxF "$f"; then TOUCHES="$TOUCHES $f"; fi ;;
  esac
done
if [ -z "$TOUCHES" ]; then
  echo "qa_pictures: no card change since $BASE; no pictures needed"
  exit 0
fi
echo "qa_pictures: the card may change through:$TOUCHES"

dumps() {  # dumps DIR OUTDIR: the suite's card states in DIR
  mkdir -p "$2"
  if ! (cd "$1" && OMT_RENDER="$2" lua tests/harness.lua > "$2.log" 2>&1); then
    tail -5 "$2.log"
    echo "qa_pictures: the suite failed in $1" >&2
    return 1
  fi
}
git worktree add --detach -q "$WORK/base" "$BASE"
dumps "$WORK/base" "$WORK/base-dumps" || echo "qa_pictures: no base pictures; every state counts as new"
if [ -n "$HEAD" ]; then
  git worktree add --detach -q "$WORK/head" "$HEAD"
  dumps "$WORK/head" "$WORK/head-dumps"
else
  dumps "$REPO" "$WORK/head-dumps"
fi
rm -rf "$OUT"
mkdir -p "$OUT"
python3 tools/qa_pictures.py pick "$WORK/base-dumps" "$WORK/head-dumps" "$OUT/picked" --max "${OMT_QA_MAX:-60}"
if [ -n "$HEAD" ]; then HEADCORE="$WORK/head/Core.lua"; else HEADCORE="$REPO/Core.lua"; fi
python3 tools/qa_pictures.py settings "$WORK/base/Core.lua" "$HEADCORE" "$OUT/picked"
python3 tools/render_card.py render "$OUT/picked" "$OUT"
python3 tools/qa_pictures.py page "$OUT/picked" "$OUT" "$OUT/review.html"
