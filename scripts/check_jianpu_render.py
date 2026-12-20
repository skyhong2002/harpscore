#!/usr/bin/env python3
"""Opt-in Studio 4.7.7 acceptance run. Keep the outputs in a private work directory."""
import argparse
import json
from pathlib import Path
import shutil
import sys
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from harpscore_jianpu import (convert, default_plugin_root, find_mscore, read_mscx,  # noqa: E402
                              rewrite_mscz, verify)
from jianpu_inspect import inspect_score, run  # noqa: E402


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

    for name in ("dense", "ornaments", "reproducible", "fermatas"):
        check(fixtures / (name + ".mscx"), name)
    def check_octave(directory, segments):
        layout = json.loads((directory / "svg/layout.json").read_text(encoding="utf-8"))
        lines = [m for m in layout["marks"] if m["kind"] == "TextLineSegment"]
        end = layout["measures"][-1]
        digits = [m["box"] for m in layout["marks"] if m["kind"] == "StaffText" and m["measure"] == end["measure"]]
        if (len(lines) != segments or not digits or lines[-1]["measure"] != end["measure"]
                or not max(b[2] for b in digits) < lines[-1]["box"][2] <= end["right"]):
            raise ValueError("missing or truncated octave line over a final fermata")

    check_octave(args.output / "fermatas", 1)
    # Start the octave on the last attack of the previous system. Leave
    # just one held dyad under the continuation in the final measure.
    crossing = ET.parse(fixtures / "fermatas.mscx")
    opening, ending = crossing.findall("Score/Staff/Measure")
    opening.insert(0, ET.fromstring("<LayoutBreak><subtype>line</subtype></LayoutBreak>"))
    opening.findall("voice/Chord")[-1].append(ET.fromstring("<Note><pitch>69</pitch><tpc>17</tpc></Note>"))
    voice = ending.find("voice")
    voice.remove(voice.find("Fermata"))
    voice.remove(voice.find("Chord"))
    voice.find("Chord/durationType").text = "whole"
    example = args.output / "final-continuation.mscx"
    crossing.write(example, encoding="utf-8", xml_declaration=True)
    continued = check(example, "final-continuation")
    check_octave(continued, 2)
    check_octave(check(continued / "numbered.mscz", "final-rebuild"), 2)

    grace_score = check(fixtures / "graces.mscx", "graces")
    marks = json.loads((grace_score / "svg/layout.json").read_text(encoding="utf-8"))["marks"]
    graces = sorted(m["box"] for m in marks if m["text"] == "1" and m["overlay"] and m["size"] == 7)
    if len(graces) != 2 or graces[0][2] >= graces[1][0]:
        raise ValueError("expected two separate grace digits")
    # Open and save first so Studio actually creates the display copy and
    # links its annotations. The source XML contains just the real measures.
    rests = args.output / "rests.mscz"
    run(find_mscore(args.mscore), (fixtures / "rests.mscx").resolve(), "-o", rests.resolve())
    display = read_mscx(rests).find(".//multiMeasureRest/..")
    if display is None or any(display.find("voice/" + tag) is None for tag in ("Tempo", "RehearsalMark")):
        raise ValueError("Studio did not create the annotated multimeasure rest")
    check(rests, "rests")
    original = args.output / "reproducible" / "numbered.mscz"
    first = check(original, "rebuild-1")
    second = check(first / "numbered.mscz", "rebuild-2")

    def geometry(directory):
        layout = json.loads((directory / "svg/layout.json").read_text(encoding="utf-8"))
        return [(m["page"], m["staff"], m["measure"], m["kind"], m["text"],
                 tuple(round(v, 3) for v in m["box"])) for m in layout["marks"]]

    if not (sorted(geometry(original.parent)) == sorted(geometry(first)) == sorted(geometry(second))):
        raise ValueError("geometry drift between rebuilds")

    # A meter touches the octave glyph on the first beat. A plain inspection
    # must still report the contact on the saved first conversion.
    cleared = check(fixtures / "clearance.mscx", "clearance")
    plan = json.loads((cleared / "clearance.json").read_text(encoding="utf-8"))
    if plan["cleared"] != 1 or plan["jobs"][0]["kind"] != "meter":
        raise ValueError("expected one verified meter correction")
    initial = check(cleared / "initial/numbered.mscz", "clearance-initial", False)
    issue = json.loads((initial / "report/report.json").read_text(encoding="utf-8"))["issues"][0]
    if (issue["page"], issue["staff"], issue["measure"], issue["kind"]) != (1, 1, 1, "StaffText/TextLineSegment"):
        raise ValueError("wrong location for the initial meter contact")
    # The underlying quintet conversion can recenter continuation dashes
    # on the first rebuild. Within each render pair only the meter may move,
    # and the two successive rebuilds must agree on every mark.
    previous = cleared
    for number in range(3):
        if number:
            previous = check(previous / "numbered.mscz", f"clearance-{number}")
        before = sorted(geometry(previous / "initial"))
        after = sorted(geometry(previous))
        changed = [m[4] for m, n in zip(before, after) if m != n]
        if len(before) != len(after) or changed != ["4/4"]:
            raise ValueError("expected only the meter to move during clearance")
        if [m for m in after if m[4] == "4/4"] != [m for m in geometry(cleared) if m[4] == "4/4"]:
            raise ValueError("meter drift after rebuilding")
        if number == 2 and after != sorted(geometry(args.output / "clearance-1")):
            raise ValueError("geometry drift between successive quintet rebuilds")

    marked = ET.parse(fixtures / "clearance.mscx")
    voice = marked.find("Score/Staff/Measure/voice")
    label = ET.fromstring("<StaffText><text>rit.</text></StaffText>")
    voice.insert(1, label)
    marked_path = args.output / "marked.mscx"
    marked.write(marked_path, encoding="utf-8", xml_declaration=True)
    lifted = check(marked_path, "marked")
    fixes = json.loads((lifted / "clearance.json").read_text(encoding="utf-8"))
    if fixes["cleared"] != 3 or {job["kind"] for job in fixes["jobs"]} != {"meter", "label"}:
        raise ValueError("expected the automatic text and meter to clear all three contacts")
    ET.SubElement(label, "autoplace").text = "0"
    ET.SubElement(label, "offset", x="1.25", y="-5.5")
    manual_path = args.output / "manual.mscx"
    marked.write(manual_path, encoding="utf-8", xml_declaration=True)
    manual = check(manual_path, "manual")
    for stage in (manual, check(manual / "numbered.mscz", "manual-repeat")):
        labels = read_mscx(stage / "numbered.mscz").findall(".//StaffText")
        text, = [el for el in labels if el.findtext("text") == "rit."]
        if tuple(float(text.find("offset").get(axis)) for axis in "xy") != (1.25, -5.5):
            raise ValueError("manual text position changed")

    # A whole-measure rest is centred by Studio. Rebalancing the margins
    # cannot clear its zero. Reject the entire trial, even the meter fix.
    partial = ET.parse(fixtures / "clearance.mscx")
    for voice in partial.findall("Score/Staff/Measure/voice")[1:]:
        voice.remove(voice.find("Chord"))
        voice.append(ET.fromstring("<Rest><durationType>measure</durationType><duration>1/1</duration></Rest>"))
    rests_input = args.output / "centred.mscx"
    partial.write(rests_input, encoding="utf-8", xml_declaration=True)
    kept = args.output / "centred"
    result = inspect_score(rests_input, kept, True, args.mscore, args.plugin_root)
    if (not result["musicUnchanged"] or result["issues"] != 5 or result["clearance"]["cleared"]
            or result["clearance"]["rejected"] != "target intersection remains"
            or (kept / "initial").exists() or (kept / "trial").exists()):
        raise ValueError("partial clearance should retain the complete first conversion")

    # Exercise the plugin's margin operation independently of detection. A
    # new measure prepended to each staff must not inherit the old record.
    def prepend(root):
        for staff in root.findall("Score/Staff"):
            bar = ET.fromstring(
                "<Measure><voice><TimeSig><sigN>4</sigN><sigD>4</sigD></TimeSig>"
                "<Chord><durationType>whole</durationType><Note><pitch>60</pitch>"
                "<tpc>14</tpc></Note></Chord></voice></Measure>")
            staff.insert(list(staff).index(staff.find("Measure")), bar)
        return {}

    def spaces(folder):
        bars = json.loads((folder / "layout.json").read_text(encoding="utf-8"))["measures"]
        return [(b["openingSpace"], b["closingSpace"]) for b in bars]

    before, after = [], []
    for index, dx in enumerate((0.48, 0.80)):
        score = args.output / f"margin-{index}.mscz"
        plan = [dict(kind="margin", measure=1, barTick=0, dx=dx)]
        with tempfile.TemporaryDirectory(dir=args.plugin_root or default_plugin_root(), prefix="hsaudit") as tmp:
            result = convert(fixtures / "clearance.mscx", score, args.mscore,
                             isolated_dir=Path(tmp), clearance=plan)
        if result.get("clearanceApplied") != 1 or result["errors"] or result["verify"]:
            raise ValueError("failed to prepare a saved automatic margin")
        rewrite_mscz(score, prepend)
        checked = check(score, f"inserted-{index}")
        before.append(spaces(checked / "before-svg"))
        after.append(spaces(checked / "svg"))
    if (len(before[0]) != 2 or before[0][1] == before[1][1] or
            len(after[0]) != 2 or after[0] != after[1]):
        raise ValueError("automatic margins did not converge after insertion")

    def change_notes(score):
        # Add two octaves and a sharp to every member of the second triplet.
        for chord in score.findall("Score/Staff/Measure/voice/Chord")[3:6]:
            chord.find("Note/pitch").text = "109"
            chord.find("Note/tpc").text = "21"
        return {}

    edited = args.output / "changed-notes.mscz"
    shutil.copyfile(original, edited)
    rewrite_mscz(edited, change_notes)
    changed = check(edited, "changed-notes")
    def second_height(path):
        return float(read_mscx(path).findall(".//Tuplet")[1].find("p1").get("y"))
    if second_height(changed / "numbered.mscz") >= second_height(edited):
        raise ValueError("previously raised bracket did not clear the new high notes")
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
