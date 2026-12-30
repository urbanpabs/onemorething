#!/usr/bin/env python3
"""Pick the card states a change touches, for review by eye before merge (issue #143).

tools/qa_pictures.sh runs the harness with OMT_RENDER on the change's base and on the change,
then calls this to compare the two sets of dumps (tests/render.lua writes one JSON per card state):

  python3 tools/qa_pictures.py pick BASE_DUMPS HEAD_DUMPS PICKED [--max N]

PICKED gets the JSON of every state to draw: every posting state (post-*, new-*) and every sweep
state that is new or draws differently after the change, one per distinct set of words (many
sweep states differ only by scroll position), up to N (default 60). It also writes
PICKED/lines.md: each picked state's words, and for a changed state what it said before, which
is what the reviewer reads beside the pictures.

  python3 tools/qa_pictures.py settings BASE_CORE HEAD_CORE PICKED

warns about each saved setting the change adds (Core.lua's DEFAULTS) when the change adds no
posting state: a new switch that starts off is in no sweep, so without a posting state that
turns it on, nobody sees it before players do (the v0.10.30 vendor looks line).

  python3 tools/qa_pictures.py page PICKED PICTURES OUT.html

writes one self-contained page (pictures inlined) with the states and their words, to publish
as a private artifact and link from the pull request.
"""
import base64
import html
import json
import os
import re
import shutil
import sys

COLOR = re.compile(r"\|c[0-9a-fA-F]{8}|\|r|\|T[^|]*\|t")


def key(name):
    """A state's name without its sweep number (numbers move when a change adds states)."""
    return re.sub(r"^sweep-\d+-", "sweep-", name)


def load(folder):
    out = {}
    for f in sorted(os.listdir(folder)):
        if f.endswith(".json"):
            with open(os.path.join(folder, f)) as fh:
                out[key(f[:-5])] = (f, json.load(fh))
    return out


def words(d):
    lines = []
    for r in d.get("regions", []):
        t = r.get("text")
        if t:
            t = COLOR.sub("", t).strip()
            if t:
                lines.append(t)
    for tip in d.get("tooltips") or []:
        for ln in (tip.get("lines") if isinstance(tip, dict) else None) or []:
            t = ln.get("text") if isinstance(ln, dict) else ln
            if isinstance(t, str) and COLOR.sub("", t).strip():
                lines.append("(tooltip) " + COLOR.sub("", t).strip())
    return lines


def drawn(d):
    d = dict(d)
    d.pop("name", None)
    return json.dumps(d, sort_keys=True)


def pick(base_dir, head_dir, out, limit=60):
    base, head = load(base_dir), load(head_dir)
    os.makedirs(out, exist_ok=True)
    picked, seen, notes = [], set(), []
    order = sorted(head, key=lambda k: (k.startswith("sweep-"), head[k][0]))
    changed = 0
    for k in order:
        f, d = head[k]
        posting = not k.startswith("sweep-")
        before = base.get(k)
        new = before is None
        differs = new or drawn(before[1]) != drawn(d)
        if not posting and not differs:
            continue
        if not posting:
            changed += 1
        sig = "\n".join(words(d))
        if not posting and sig in seen:
            continue
        if not posting and len([p for p in picked if p[2]]) >= limit:
            continue
        seen.add(sig)
        picked.append((f, d, not posting, new, before))
    with open(os.path.join(out, "lines.md"), "w") as md:
        md.write("# Card states this change touches\n\n%d sweep states draw differently or are new; %d shown "
                 "(one per distinct set of words), plus every posting state.\n\n" % (changed, len([p for p in picked if p[2]])))
        for f, d, sweep, new, before in picked:
            shutil.copy(os.path.join(head_dir, f), os.path.join(out, f))
            label = ("new" if sweep else "new posting state") if new else ("changed" if sweep else "posting state")
            md.write("## %s (%s)\n\n" % (d.get("name") or f[:-5], label))
            md.write("".join("- %s\n" % w for w in words(d)) + "\n")
            if before and sweep:
                was = [w for w in words(before[1]) if w not in words(d)]
                if was:
                    md.write("Before this change it also said:\n\n" + "".join("- %s\n" % w for w in was) + "\n")
    print("qa_pictures: %d sweep states changed, %d picked, %d posting states" % (
        changed, len([p for p in picked if p[2]]), len([p for p in picked if not p[2]])))
    return picked


def defaults(path):
    try:
        with open(path) as fh:
            text = fh.read()
    except OSError:
        return set()
    m = re.search(r"^local DEFAULTS = \{\n(.*?)^\}", text, re.S | re.M)
    return set(re.findall(r"^    (\w+)\s*=", m.group(1), re.M)) if m else set()


def settings(base_core, head_core, picked_dir):
    added = sorted(defaults(head_core) - defaults(base_core))
    with open(os.path.join(picked_dir, "lines.md")) as fh:
        new_posting = "(new posting state)" in fh.read()
    if added and not new_posting:
        msg = ("qa_pictures: WARNING: new settings %s, and no new posting state shows them. Add one in "
               "tests/render.lua that turns them on, or the pictures can't show what they change." % ", ".join(added))
        print(msg)
        with open(os.path.join(picked_dir, "lines.md"), "a") as fh:
            fh.write("\n" + msg + "\n")
    return added


def page(picked_dir, pictures, out):
    with open(os.path.join(picked_dir, "lines.md")) as fh:
        lines = fh.read()
    pngs = []
    for root, _, files in os.walk(pictures):
        pngs += [os.path.join(root, f) for f in sorted(files) if f.endswith(".png")]
    parts = ["<!DOCTYPE html><html><head><meta charset='utf-8'><title>Card pictures for review</title>",
             "<style>body{font:15px system-ui,sans-serif;background:#15171c;color:#e8e6e1;margin:24px;max-width:1100px}"
             "figure{margin:0 0 28px}img{max-width:100%;border-radius:6px}figcaption{color:#b9b4a8;margin:6px 0}"
             "pre{white-space:pre-wrap;background:#1e2128;padding:12px;border-radius:6px}</style></head><body>",
             "<h1>Card pictures for review</h1>"]
    for p in pngs:
        with open(p, "rb") as fh:
            b = base64.b64encode(fh.read()).decode()
        parts.append("<figure><figcaption>%s</figcaption><img alt='%s' src='data:image/png;base64,%s'></figure>"
                     % (html.escape(os.path.basename(p)), html.escape(os.path.basename(p)), b))
    parts.append("<h2>The words on each state</h2><pre>%s</pre></body></html>" % html.escape(lines))
    with open(out, "w") as fh:
        fh.write("".join(parts))
    print("qa_pictures: %s (%d pictures)" % (out, len(pngs)))


def main(argv):
    if len(argv) >= 4 and argv[0] == "pick":
        limit = int(argv[argv.index("--max") + 1]) if "--max" in argv else 60
        pick(argv[1], argv[2], argv[3], limit)
    elif len(argv) >= 4 and argv[0] == "settings":
        settings(argv[1], argv[2], argv[3])
    elif len(argv) >= 4 and argv[0] == "page":
        page(argv[1], argv[2], argv[3])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
