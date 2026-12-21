"""Command line: python3 -m tools.kit <command> ...  (run from the kit's root)

    loading <folder> [--out FILE]   resource loading as Markdown
    costs   <folder> [--out FILE]   the monthly cost pack as Markdown
    deck    <outline.md> --out FILE.pptx [--brand brand.json] [--template FILE]
    diagram <outline.md> --out FILE.svg|FILE.pptx [--brand brand.json]
    json    <folder>                the cost pack as JSON, for an agent to read
    issues-fetch <owner/repo> --out <folder>   download issue data from GitHub (read only)
    issues  <folder> [--out FILE]   the flow report as Markdown, with a four-week trend
    factory-fetch <owner/repo> --out <folder> [--settings FILE]   data for the factory page (read only)
    factory <folder> --out <site folder> [--repo-dir DIR]   the factory page: index.html and data.json
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path



def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="python3 -m tools.kit", description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=["loading", "costs", "json", "deck", "diagram",
                                        "issues", "issues-fetch", "factory", "factory-fetch"])
    ap.add_argument("source")
    ap.add_argument("--out")
    ap.add_argument("--brand")
    ap.add_argument("--template")
    ap.add_argument("--layout")
    ap.add_argument("--settings")
    ap.add_argument("--repo-dir")
    a = ap.parse_args(argv)
    try:
        return _run(ap, a)
    except (FileNotFoundError, ValueError, KeyError) as e:
        msg = e.args[0] if e.args else str(e)
        print(f"Error: {msg}", file=sys.stderr)
        return 2


def _run(ap, a) -> int:

    if a.command == "issues-fetch":
        from . import issues
        if not a.out:
            ap.error("--out is required for issues-fetch")
        issues.fetch(a.source, a.out)
        print(f"Wrote {a.out}. Add a settings.json there (see examples/issues/settings.json).")
        return 0
    if a.command == "factory-fetch":
        from . import factory
        if not a.out:
            ap.error("--out is required for factory-fetch")
        settings = json.loads(Path(a.settings).read_text(encoding="utf-8")) if a.settings else {}
        factory.fetch(a.source, a.out, settings)
        if a.settings:
            Path(a.out, "settings.json").write_text(json.dumps(settings), encoding="utf-8")
        print(f"Wrote {a.out}.")
        return 0
    if a.command == "factory":
        from . import factory
        if not a.out:
            ap.error("--out is required for factory")
        r = factory.build(a.source, a.out, repo_dir=a.repo_dir)
        print(f"Wrote {a.out}/index.html and data.json: {r['status']}")
        return 0
    if a.command == "issues":
        from . import issues
        data = issues.load(a.source)
        text = issues.markdown(issues.analyze(data), trend=issues.trend(data))
        if a.out:
            Path(a.out).write_text(text, encoding="utf-8")
        else:
            sys.stdout.write(text)
        return 0
    if a.command in ("loading", "costs", "json"):
        from . import costs   # imported here, so a repo can copy only the modules it uses
        data = costs.load(a.source)
        if a.command == "loading":
            text = costs.loading_markdown(costs.resource_loading(data))
        elif a.command == "costs":
            text = costs.pack_markdown(costs.cost_pack(data))
        else:
            text = json.dumps(costs.cost_pack(data), indent=2, default=str)
        if a.out:
            Path(a.out).write_text(text, encoding="utf-8")
        else:
            sys.stdout.write(text)
        return 0

    if a.brand and not Path(a.brand).exists():
        raise FileNotFoundError(f"Brand file not found: {a.brand}")
    if not Path(a.source).exists():
        raise FileNotFoundError(f"Outline not found: {a.source}")
    brand = json.loads(Path(a.brand).read_text(encoding="utf-8")) if a.brand else {}
    spec = Path(a.source).read_text(encoding="utf-8")
    if not a.out:
        ap.error("--out is required for deck and diagram")
    if a.command == "deck":
        from . import deck
        for w in deck.lint(spec):
            print(f"Check: {w}")
        template = a.template or brand.get("template") or None
        deck.build(spec, a.out, style=brand, template=template, layout=a.layout or brand.get("layout"),
                   base_dir=Path(a.source).parent)
    else:
        from . import diagram
        if a.out.endswith(".svg"):
            Path(a.out).write_text(diagram.to_svg(diagram.parse(spec), brand), encoding="utf-8")
        else:
            from . import deck
            deck.build_diagram_deck(diagram.parse(spec), a.out, style=brand)
    print(f"Wrote {a.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
