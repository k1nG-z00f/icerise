"""Build every IceRise model and export it as .glb.

Run headless (no Blender window):
    blender -b --factory-startup -P tools/blender/build_all.py
Options (after a "--"):
    --out DIR          output folder (default: <project>/assets/models)
    --only a,b,c       build only these assets (e.g. --only pistol,crate)
    --save-blend       also save an editable .blend next to each .glb
Example:
    blender -b --factory-startup -P tools/blender/build_all.py -- --only rifle --save-blend
"""
import argparse
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

import common  # noqa: E402
import gear  # noqa: E402
import nature  # noqa: E402
import buildings  # noqa: E402
import props  # noqa: E402
import weapons  # noqa: E402

CATEGORIES = {"weapons": weapons.BUILDERS, "gear": gear.BUILDERS, "props": props.BUILDERS, "nature": nature.BUILDERS, "buildings": buildings.BUILDERS}


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="build_all.py")
    p.add_argument("--out", default=os.path.normpath(os.path.join(HERE, "..", "..", "assets", "models")))
    p.add_argument("--only", default="")
    p.add_argument("--save-blend", action="store_true")
    return p.parse_args(argv)


def main():
    args = parse_args()
    only = {s.strip() for s in args.only.split(",") if s.strip()}
    known = {name for b in CATEGORIES.values() for name in b}
    unknown = only - known
    if unknown:
        print("Unknown asset(s): %s\nKnown: %s" % (", ".join(sorted(unknown)), ", ".join(sorted(known))))
        sys.exit(1)
    built, failed = 0, []
    t0 = time.time()
    for cat, builders in CATEGORIES.items():
        for name, fn in builders.items():
            if only and name not in only:
                continue
            path = os.path.join(args.out, cat, name + ".glb")
            try:
                common.reset()
                fn()
                common.export_glb(path, args.save_blend)
                built += 1
                print("[assets] built %s" % path)
            except Exception as e:  # keep going, report at the end
                failed.append(name)
                print("[assets] FAILED %s: %r" % (name, e))
    print("[assets] %d built, %d failed in %.1fs -> %s" % (built, len(failed), time.time() - t0, args.out))
    if failed:
        print("[assets] failed: " + ", ".join(failed))
        sys.exit(1)


if __name__ == "__main__":
    main()
