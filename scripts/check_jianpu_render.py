#!/usr/bin/env python3
"""Opt-in Studio 4.7.7 acceptance run. Keep the outputs in a private work directory."""
import argparse
import json
from pathlib import Path
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from harpscore_jianpu import rewrite_mscz, verify  # noqa: E402
from jianpu_inspect import inspect_score  # noqa: E402


def shift_continuation(root):
    """Introduce a known collision on the native slur in the synthetic test copy."""
    offset = root.find(".//Slur/SlurSegment[@no='1']/offset")
    if offset is None:
        raise ValueError("expected a second slur segment in the fixture")
    offset.set("x", "0.6")
    offset.set("y", str(float(offset.get("y")) + 0.65))
    return {}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new directory for reports and scores")
    parser.add_argument("--mscore")
    parser.add_argument("--plugin-root", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, mode=0o700)
    fixtures = ROOT / "tests" / "fixtures" / "collisions"

    def check(source, name, rebuild=True):
        target = args.output / name
        summary = inspect_score(source, target, rebuild, args.mscore, args.plugin_root)
        print(name, json.dumps(summary, ensure_ascii=False), flush=True)
        if rebuild and (summary["musicUnchanged"] is not True or summary["issues"]):
            raise ValueError(f"{name}: check music or remaining collisions")
        return target

    for name in ("dense", "ornaments", "reproducible"):
        check(fixtures / (name + ".mscx"), name)
    grace_score = check(fixtures / "graces.mscx", "graces")
    marks = json.loads((grace_score / "svg/layout.json").read_text(encoding="utf-8"))["marks"]
    graces = sorted(m["box"] for m in marks if m["text"] == "1" and m["overlay"] and m["size"] == 7)
    if len(graces) != 2 or graces[0][2] >= graces[1][0]:
        raise ValueError("expected two separate grace digits")
    original = args.output / "reproducible" / "numbered.mscz"
    first = check(original, "rebuild-1")
    second = check(first / "numbered.mscz", "rebuild-2")

    def geometry(directory):
        layout = json.loads((directory / "svg/layout.json").read_text(encoding="utf-8"))
        return [(m["page"], m["staff"], m["measure"], m["kind"], m["text"],
                 tuple(round(v, 3) for v in m["box"])) for m in layout["marks"]]

    if sorted(geometry(first)) != sorted(geometry(second)):
        raise ValueError("geometry drift between rebuilds")
    damaged = args.output / "shifted-slur.mscz"
    shutil.copyfile(original, damaged)
    rewrite_mscz(damaged, shift_continuation)
    if verify(original, damaged):
        raise ValueError("test setup changed the music")
    result = check(damaged, "continuation", False)
    report = json.loads((result / "report/report.json").read_text(encoding="utf-8"))
    if not any((i["page"], i["staff"], i["measure"], i["kind"]) == (1, 1, 3, "SlurSegment/StaffText")
               and (result / "report" / i["crop"]).is_file() for i in report["issues"]):
        raise ValueError("missing or misplaced continuation finding")


if __name__ == "__main__":
    main()
