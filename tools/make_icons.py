#!/usr/bin/env python3
"""Builds data/icons.txt, the icons we know the game has (issue #188).

    python3 tools/make_icons.py        (from the repo root: rewrites data/icons.txt)

The list holds every icon the addon names (Interface\\Icons\\... in its code, the settings' short
words in Options.lua, our own Media files) and every icon a CHANGELOG.md line names with
`[icon: ...]`, plus anything already in the list. Each is checked against the game's own art for
Forever (Gethe/wow-ui-textures, branch "forever", the commit tools/render_card.py pins) or, for our
own Media, against the file in the repo. An icon the game doesn't have stops the build by name,
so a changelog line never names a guess. The suite (ISSUE 188) fails on a changelog icon or an
icon in the code that isn't in the list, and names this command.

The texture list is downloaded into the render cache outside the repo, never into it.
"""
import glob
import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO, "tools"))
import render_card  # noqa: E402  (the pinned texture list and its cache)

OUT = os.path.join(REPO, "data", "icons.txt")
ADDON_MEDIA = "Interface\\AddOns\\OneMoreThing\\"


def norm(path):
    path = path.strip().replace("/", "\\")
    if "\\" not in path:
        path = "Interface\\Icons\\" + path
    return path


def wanted():
    names = {}

    def add(path, where):
        names.setdefault(norm(path).lower(), (norm(path), where))

    for f in sorted(glob.glob(os.path.join(REPO, "*.lua")) + glob.glob(os.path.join(REPO, "Locales", "*.lua"))):
        if os.path.basename(f) in ("Data.lua", "WhatsNewData.lua"):
            continue
        text = open(f, encoding="utf-8").read()
        for m in re.findall(r'Interface\\\\+Icons\\\\+([A-Za-z0-9_]+)', text):
            if not m.endswith("_"):   # (a prefix the code finishes, like ClassIcon_)
                add("Interface\\Icons\\" + m, os.path.basename(f))
        for m in re.findall(r'Interface\\\\+AddOns\\\\+OneMoreThing\\\\+(Media\\\\+[A-Za-z0-9_]+)', text):
            add(ADDON_MEDIA + re.sub(r"\\\\+", r"\\", m), os.path.basename(f))
    options = open(os.path.join(REPO, "Options.lua"), encoding="utf-8").read()
    for m in re.findall(r'\{ "\w+", "[^"]*", "([A-Za-z0-9_]+)" \}', options):
        add("Interface\\Icons\\" + m, "Options.lua (short words)")
    changelog = open(os.path.join(REPO, "CHANGELOG.md"), encoding="utf-8").read()
    for m in re.findall(r'\[icon:\s*([^\]]+?)\s*\]', changelog):
        add(m, "CHANGELOG.md")
    if os.path.exists(OUT):
        for line in open(OUT, encoding="utf-8"):
            line = line.strip()
            if line and not line.startswith("#"):
                add(line, "data/icons.txt")
    return names


def exists(path, index):
    low = path.lower()
    if low.startswith(ADDON_MEDIA.lower()):
        rel = path[len(ADDON_MEDIA):].replace("\\", os.sep)
        return any(os.path.exists(os.path.join(REPO, rel + ext)) for ext in (".tga", ".blp", ".png"))
    if low.startswith("interface\\icons\\"):
        return ("icons/" + low[len("interface\\icons\\"):]) in index
    return low.replace("interface\\", "", 1).replace("\\", "/") in index


def main():
    index = render_card.texture_index()
    if not index:
        sys.exit("make_icons: no texture list to check against (no network?); data/icons.txt left as it was")
    names = wanted()
    missing = [(p, w) for p, w in names.values() if not exists(p, index)]
    for p, w in sorted(missing):
        print("make_icons: the game has no icon %s (named in %s). Pick one it has." % (p, w), file=sys.stderr)
    if missing:
        sys.exit(1)
    lines = [
        "# The icons we know the game has (issue #188): every icon the addon names and every icon",
        "# a CHANGELOG.md line names with [icon: ...]. Each was checked against the game's own art",
        "# for Forever: Gethe/wow-ui-textures, branch forever, commit %s;" % render_card.TEXTURES_SHA,
        "# our own Media against the repo. Never edit by hand; rebuild with: python3 tools/make_icons.py",
    ]
    lines += sorted((p for p, _ in names.values()), key=str.lower)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("make_icons: data/icons.txt has %d icons, all in the game" % len(names))


if __name__ == "__main__":
    main()
