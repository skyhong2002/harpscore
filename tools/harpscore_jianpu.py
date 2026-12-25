#!/usr/bin/env python3
"""Install, run and verify the HarpScore Jianpu MuseScore plugin.

The plugin in plugins/HarpScore/ does the conversion inside MuseScore, so the
same code serves the normal window (Plugins menu) and headless batch runs.
This script only wraps the batch path and checks the result:

  python3 tools/harpscore_jianpu.py install
  python3 tools/harpscore_jianpu.py convert staff.mscz numbered.mscz
  python3 tools/harpscore_jianpu.py convert staff.mscz annotated.mscz --pitch-labels
  python3 tools/harpscore_jianpu.py verify staff.mscz numbered.mscz
  python3 tools/harpscore_jianpu.py inspect numbered.mscz audit
  python3 tools/harpscore_jianpu.py inspect staff.mscz audit --rebuild

`convert` copies the plugin into MuseScore's user plugin folder, runs
`mscore IN -o OUT --extension ...`, hides native rest dots the plugin API
cannot reach (J22), prints the plugin's report and runs `verify`.
`verify` compares the playback-relevant native music (pitch, spelling,
duration, ties, user velocity) of every staff; layout-only overlays,
anchor rests and hidden properties are ignored.

Standard library only (Python 3.9+). Tested with MuseScore Studio 4.7.
"""
import argparse
from collections import Counter
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from fractions import Fraction
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PLUGIN_SRC = ROOT / "plugins" / "HarpScore"
PLUGIN_DIR_NAME = "harpscore"          # folder name decides the extension URI
EXTENSION_URI = "musescore://extensions/v1/harpscore/harpscorejianpu.qml"
OVERLAY_RGBA = ("0", "0", "1", "255")  # fingerprint colour #000001
ANCHOR_VOICE = 3


# ------------------------------------------------------------ environment

def default_plugin_root():
    """MuseScore 4's user plugin folder: $HARPSCORE_PLUGIN_ROOT, else the
    folder set in MuseScore's preferences (macOS), else its default
    Documents/MuseScore4/Plugins."""
    if os.environ.get("HARPSCORE_PLUGIN_ROOT"):
        return Path(os.environ["HARPSCORE_PLUGIN_ROOT"]).expanduser()
    if platform.system() == "Darwin":
        try:
            out = subprocess.run(["defaults", "read", "org.musescore.MuseScore4", "application.paths.myPlugins"],
                                 capture_output=True, text=True, timeout=10)
            if out.returncode == 0 and out.stdout.strip():
                return Path(out.stdout.strip())
        except (OSError, subprocess.SubprocessError):
            pass
    return Path.home() / "Documents" / "MuseScore4" / "Plugins"


def find_mscore(explicit=None):
    candidates = [explicit, os.environ.get("MSCORE")]
    system = platform.system()
    if system == "Darwin":
        candidates += sorted(str(p / "Contents/MacOS/mscore")
                             for p in Path("/Applications").glob("MuseScore 4*.app"))
    elif system == "Windows":
        candidates += [r"C:\Program Files\MuseScore 4\bin\MuseScore4.exe"]
    candidates += [shutil.which(n) for n in ("mscore4portable", "musescore4", "mscore", "MuseScore4")]
    for c in candidates:
        if c and Path(c).exists():
            return str(c)
    raise SystemExit("MuseScore 4 not found; pass --mscore or set MSCORE")


def install(plugin_root=None):
    dest = Path(plugin_root or default_plugin_root()) / PLUGIN_DIR_NAME
    return copy_plugin(dest)


def copy_plugin(dest):
    dest.mkdir(parents=True, exist_ok=True)
    for src in PLUGIN_SRC.iterdir():
        if src.suffix in (".qml", ".js", ".md", ".py"):
            shutil.copy2(src, dest / src.name)
    return dest


# ------------------------------------------------------------- mscz access

def read_mscx(path):
    path = Path(path)
    if path.suffix == ".mscx":
        return ET.parse(path).getroot()
    with zipfile.ZipFile(path) as z:
        name = next(n for n in z.namelist() if n.endswith(".mscx") and "/" not in n)
        return ET.fromstring(z.read(name))


def restore_audio_settings(source, entries, root):
    """MuseScore's headless extension export may omit the mixer entirely."""
    name = "audiosettings.json"
    if source.suffix.lower() != ".mscz" or any(i.filename == name for i, _ in entries):
        return False
    with zipfile.ZipFile(source) as original:
        if name not in original.namelist():
            return False
        parts = [p.get("id") for p in root.findall("./Score/Part")]
        if not parts or not all(parts) or parts != [p.get("id") for p in read_mscx(source).findall("./Score/Part")]:
            return False
        for index, (info, data) in enumerate(entries):
            if info.filename != "META-INF/container.xml":
                continue
            container = ET.fromstring(data)
            files = container.find("rootfiles")
            if files is None:
                return False
            if not any(f.get("full-path") == name for f in files):
                ET.SubElement(files, "rootfile", {"full-path": name})
                entries[index] = info, ET.tostring(container, encoding="utf-8", xml_declaration=True)
            entries.append((original.getinfo(name), original.read(name)))
            return True
    return False


def rewrite_mscz(path, transform, source=None):
    """Apply transform(root) to the main .mscx inside an .mscz, in place."""
    path = Path(path)
    with zipfile.ZipFile(path) as z:
        entries = [(i, z.read(i.filename)) for i in z.infolist()]
    index = next(j for j, (i, _) in enumerate(entries) if i.filename.endswith(".mscx") and "/" not in i.filename)
    info, data = entries[index]
    root = ET.fromstring(data)
    changed = transform(root)
    entries[index] = info, ET.tostring(root, encoding="utf-8", xml_declaration=True)
    if source is not None:
        changed["audioSettingsRestored"] = restore_audio_settings(Path(source), entries, root)
    tmp = path.with_suffix(".tmp.mscz")
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as out:
        for info, data in entries:
            out.writestr(info, data)
    tmp.replace(path)
    return changed


def is_transparent(el):
    c = el.find("color")
    return c is not None and c.get("a") == "0"


def hide_rest_dots(root):
    """Hide NoteDots of transparent (overlaid) rests; the API cannot (J22)."""
    count = 0
    for rest in root.iter("Rest"):
        if not is_transparent(rest):
            continue
        for dot in rest.findall("NoteDot"):
            vis = dot.find("visible")
            if vis is None:
                vis = ET.SubElement(dot, "visible")
            if vis.text != "0":
                vis.text = "0"
                count += 1
    return count


def hide_numbered_brackets(root):
    """Hide brackets that span only numbered staves (J14: numbered systems
    start with a plain barline). The plugin API has no bracket access; a
    piano's brace in a mixed score stays."""
    staves = [s for p in root.iter("Part") for s in p.findall("Staff")]
    numbered = [s.findtext("StaffType/invisible") == "1" and s.findtext("StaffType/lines") == "1" for s in staves]
    count = 0
    for i, staff in enumerate(staves):
        for br in staff.findall("bracket"):
            span = int(br.get("span", "1"))
            if all(numbered[i:i + span]) and br.get("visible") != "0":
                br.set("visible", "0")
                count += 1
    return count


def finish_numbered(root, bind_margins=False):
    if bind_margins:
        tag = root.find("./Score/metaTag[@name='jianpuClearanceMargins']")
        if tag is not None and tag.text:
            # Newly imported measures can share a placeholder ID until save.
            # Use the same real-measure ordering as Studio's geometry export.
            records = json.loads(tag.text)
            ids = [m.findtext("eid") for m in played_measures(root.find("./Score/Staff"))]
            counts = Counter(ids)
            bound = {eid: records[str(i)] for i, eid in enumerate(ids, 1)
                     if str(i) in records and eid and counts[eid] == 1}
            if len(bound) != len(records):
                raise ValueError("cannot identify the saved measure for a clearance adjustment")
            tag.text = json.dumps(bound, separators=(",", ":"))

    return {"restDotsHidden": hide_rest_dots(root), "bracketsHidden": hide_numbered_brackets(root)}


# ------------------------------------------------------------------ verify

def _is_overlay(el):
    c = el.find("color")
    return c is not None and tuple(c.get(k) for k in ("r", "g", "b", "a")) == OVERLAY_RGBA


DURATIONS = {"longa": Fraction(4), "breve": Fraction(2), "whole": Fraction(1), "half": Fraction(1, 2),
             "quarter": Fraction(1, 4), "eighth": Fraction(1, 8), "16th": Fraction(1, 16),
             "32nd": Fraction(1, 32), "64th": Fraction(1, 64), "128th": Fraction(1, 128)}
DYNAMIC_DEFAULTS = {"pppppp": "1", "ppppp": "5", "pppp": "10", "ppp": "16", "pp": "33", "p": "49",
                    "mp": "64", "mf": "80", "f": "96", "ff": "112", "fff": "126", "ffff": "127",
                    "fffff": "127", "ffffff": "127"}
# Display-only spanners: overlays and line decorations with no playback role.
IGNORED_SPANNERS = {"TextLine", "Tie"}


def _written(el):
    kind = el.findtext("durationType")
    if kind == "measure":
        return Fraction(el.findtext("duration") or "0")
    base = DURATIONS.get(kind, Fraction(0))
    dots = int(el.findtext("dots") or 0)
    return base * (2 - Fraction(1, 2 ** dots))


def _location(el):
    return tuple(el.findtext(k) or "0" for k in ("measures", "fractions"))


def played_measures(staff):
    """Exclude MuseScore's display copy of a multimeasure rest.

    The underlying measures, including every real rest, remain in the file.
    An ambiguous record must never hide music or make verification pass.
    """
    def signature(item, linked_text=False):
        skip = {"eid", "linkedTo"}
        # Studio may materialize the heading style only on the linked
        # display copy. Keep checking the text, including tails after <sym>.
        if linked_text:
            skip.update(("size", "bold", "italic"))
        return (item.tag, sorted(item.attrib.items()), (item.text or "").strip(),
                [(signature(c), (c.tail or "").strip()) for c in item if c.tag not in skip])

    copied = {"Tempo", "RehearsalMark", "StaffText", "SystemText", "Harmony",
              "InstrumentChange", "Fermata", "location"}
    previous = None
    for measure in staff.findall("Measure"):
        count = measure.findtext("multiMeasureRest")
        if count is None:
            previous = measure
            yield measure
            continue
        if (previous is None or not count.isdecimal() or int(count) < 1
                or measure.find("voice/Rest") is None or measure.find(".//Chord") is not None
                or measure.find(".//Note") is not None or measure.find(".//Dynamic") is not None):
            raise ValueError("unexpected music or invalid multimeasure rest display copy")
        # Studio writes the display measure just after the first real rest.
        # It may duplicate tempo and text with a fresh eid and a linkedTo
        # reference. Only discard a one-to-one match on the real measure.
        originals = list(previous.findall("voice/*"))
        for item in measure.findall("voice/*"):
            if item.tag in {"Rest", "TimeSig", "KeySig", "BarLine", "Clef"}:
                continue
            link = item.findtext("linkedTo")
            linked_text = bool(link) and item.tag == "StaffText"
            match = next((entry for entry in originals if item.tag in copied
                          and (not link or entry.findtext("eid") == link)
                          and signature(entry, linked_text) == signature(item, linked_text)), None)
            if match is None:
                raise ValueError(f"unmatched {item.tag} in multimeasure rest display copy")
            originals.remove(match)
        previous = None


def native_events(root):
    """Per staff: playback-relevant events keyed by absolute position.

    Each voice is walked with real time (location moves, tuplet ratios), so
    a shifted, muted, retimed or re-spelled note is caught even when the
    sequence of notes still looks the same. Overlays (StaffText, TextLine,
    fingerprinted anchor rests) and visibility/colour/offset properties are
    ignored: they are display. Ottavas, hairpins and other spanners, ties
    with their endpoints, dynamics, tempo, articulations, note muting,
    measure lengths and repeats are compared.
    """
    score = root.find("Score")
    result = {}
    for staff in score.findall("Staff"):
        sid = staff.get("id")
        events = []
        for mi, measure in enumerate(played_measures(staff)):
            events.append((mi, "measure", measure.get("len"),
                           tuple(sorted(c.tag for c in measure if c.tag in
                                        ("startRepeat", "endRepeat", "irregular", "breakMultiMeasureRest")))))
            for vi, voice in enumerate(measure.findall("voice")):
                t, ratios = Fraction(0), []
                for el in voice:
                    ratio = Fraction(1)
                    for r in ratios:
                        ratio *= r
                    tag = el.tag
                    if tag == "location":
                        t += Fraction(el.findtext("fractions") or "0")
                    elif tag == "Tuplet":
                        ratios.append(Fraction(int(el.findtext("normalNotes")), int(el.findtext("actualNotes"))))
                        events.append((mi, vi, t, "tuplet", el.findtext("normalNotes"), el.findtext("actualNotes")))
                    elif tag == "endTuplet":
                        ratios.pop()
                    elif tag in ("Chord", "Rest"):
                        dur = _written(el) * ratio
                        if not (tag == "Rest" and vi == ANCHOR_VOICE and _is_overlay(el)):
                            if tag == "Rest":
                                events.append((mi, vi, t, "rest", dur))
                            else:
                                notes = []
                                for n in el.findall("Note"):
                                    ties = sorted(("next" if sp.find("next") is not None else "prev",
                                                   _location(sp.find("next/location") if sp.find("next") is not None
                                                             else sp.find("prev/location")))
                                                  for sp in n.findall("Spanner") if sp.get("type") == "Tie")
                                    notes.append((n.findtext("pitch"), n.findtext("tpc"), n.findtext("tpc2"),
                                                  n.findtext("veloType") or "user", n.findtext("velocity"),
                                                  n.findtext("play") or "1", n.findtext("dead") or "0", tuple(ties)))
                                # Above/Below variants are the same mark drawn on the
                                # other side; MuseScore picks them from layout.
                                arts = tuple(sorted(re.sub(r"(Above|Below)$", "", a.findtext("subtype") or "")
                                                    for a in el.findall("Articulation") + el.findall("Ornament")))
                                graces = tuple(sorted(g.tag for g in el if g.tag in ("acciaccatura", "appoggiatura")))
                                # MuseScore sorts a chord's notes on save; order is not music.
                                events.append((mi, vi, t, "chord", dur, tuple(sorted(notes)), arts, graces,
                                               el.findtext("play") or "1"))
                        t += dur
                    elif tag == "Dynamic":
                        subtype = el.findtext("subtype")
                        velocity = el.findtext("velocity")
                        # MuseScore loads 0/missing as the marking's default.
                        if velocity in (None, "0"):
                            velocity = DYNAMIC_DEFAULTS.get(subtype, velocity)
                        events.append((mi, vi, t, "dynamic", subtype, velocity))
                    elif tag == "Tempo":
                        events.append((mi, vi, t, "tempo", el.findtext("tempo")))
                    elif tag == "Spanner" and el.get("type") not in IGNORED_SPANNERS:
                        body = el.find(el.get("type"))
                        # The start record carries the type, subtype and length
                        # (its "next" location); end records only repeat that,
                        # and MuseScore may write one twice at the score end.
                        if body is None:
                            continue
                        side = "start"
                        detail = (body.findtext("subtype"), body.findtext("veloChange")) if body is not None else ()
                        where = el.find("next/location") if el.find("next") is not None else el.find("prev/location")
                        events.append((mi, vi, t, "spanner", el.get("type"), side, detail,
                                       _location(where) if where is not None else ()))
                    elif tag in ("Jump", "Marker", "KeySig", "TimeSig"):  # clefs are display; pitches are absolute
                        events.append((mi, vi, t, tag, tuple((c.tag, c.text) for c in el
                                                             if c.tag in ("subtype", "concertKey", "sigN", "sigD",
                                                                          "jumpTo", "playUntil",
                                                                          "continueAt", "label"))))
        result[sid] = sorted(events, key=repr)
    return result


def source_bar_ticks(path):
    """Bars whose file length is explicit (len attribute), in ticks."""
    staff = read_mscx(path).find("Score").find("Staff")
    out = {}
    for mi, m in enumerate(played_measures(staff)):
        if m.get("len"):
            out[mi] = int(Fraction(m.get("len")) * 1920)
    return out


def verify(source, converted):
    a, b = native_events(read_mscx(source)), native_events(read_mscx(converted))
    problems = []
    if set(a) != set(b):
        problems.append(f"staff ids differ: {sorted(a)} vs {sorted(b)}")
    for sid in sorted(set(a) & set(b), key=int):
        ea, eb = a[sid], b[sid]
        if ea != eb:
            for i, (x, y) in enumerate(zip(ea, eb)):
                if x != y:
                    problems.append(f"staff {sid} event {i}: {x} != {y}")
                    break
            else:
                problems.append(f"staff {sid}: {len(ea)} vs {len(eb)} events")
    return problems


# ----------------------------------------------------------------- convert

def run_plugin(mscore, src, dst, timeout=600, uri=EXTENSION_URI):
    cmd = [mscore, str(src), "-o", str(dst), "--extension", uri]
    # MuseScore 4.7 sometimes aborts during shutdown after writing the file;
    # judge success by the written file and the plugin report, not the code.
    proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          timeout=timeout, text=True)
    return proc.returncode, proc.stdout


def load_check(mscore, path, timeout=300):
    """None when MuseScore opens the file; otherwise its error message."""
    proc = subprocess.run([mscore, "--score-meta", str(path)], stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, timeout=timeout, text=True)
    if proc.returncode == 0:
        return None
    lines = [l for l in proc.stdout.splitlines() if "rror" in l or "ncomplete" in l]
    return (lines[-1] if lines else f"exit {proc.returncode}")[-300:]


def layout_options(print_layout, systems, moves, gaps):
    """Validate one-shot layout requests before launching MuseScore."""
    options = {}
    if print_layout:
        options["print"] = True
    if systems is not None:
        if not re.fullmatch(r"[1-9]\d*(,[1-9]\d*)*", systems):
            raise ValueError("--systems expects positive counts, e.g. 4,5")
        options["systems"] = list(map(int, systems.split(",")))
    for move in moves:
        if not re.fullmatch(r"[1-9]\d*:[+-]1", move):
            raise ValueError("--move expects SYSTEM:+1 or SYSTEM:-1")
        options.setdefault("moves", []).append(list(map(int, move.split(":"))))
    for gap in gaps:
        if not re.fullmatch(r"[1-9]\d*:[1-9]\d*:\d+(?:\.\d+)?", gap):
            raise ValueError("--gap expects SYSTEM:STAFF:SPACES")
        row, staff, value = gap.split(":")
        if int(staff) < 2 or not 0 < float(value) < float("inf"):
            raise ValueError("--gap needs a preceding staff and a positive distance")
        options.setdefault("gaps", []).append([int(row), int(staff), float(value)])
    return options


def layout_source(src, folder, options):
    # Keep one-shot commands out of the user's original and the plugin install.
    target = Path(folder) / src.name
    def inject(root):
        score = root.find("Score")
        tag = score.find("metaTag[@name='jianpuLayoutRequest']")
        if tag is None:
            tag = ET.Element("metaTag", name="jianpuLayoutRequest")
            score.insert(0, tag)
        tag.text = json.dumps(options)
    if src.suffix == ".mscx":
        root = read_mscx(src)
        inject(root)
        ET.ElementTree(root).write(target, encoding="utf-8", xml_declaration=True)
    else:
        shutil.copyfile(src, target)
        rewrite_mscz(target, inject)
    return target


def strip_pitch_labels(root):
    """Exclude old pitch numbers from the ink used to fit their replacements."""
    # Match restoreDirections() in the plugin before rendering the mask.
    # Only restore placements still matching our last automatic adjustment.
    raw = root.findtext("./Score/metaTag[@name='harpscorePitchCueLayout']")
    if raw:
        saved = json.loads(raw)
        for measure in root.findall("./Score/Staff/Measure"):
            gap = saved["gaps"].get(measure.findtext("eid"))
            spacer = measure.find("vspacerUp")
            if gap and spacer is not None and abs(float(spacer.text) - gap[1]) < 0.001:
                spacer.text = str(gap[0])
            for el in measure.findall("voice/StaffText"):
                entry = saved["text"].get(el.findtext("eid"))
                off = el.find("offset")
                if entry and off is not None and all(abs(float(off.get(k)) - entry[3+i]) < 0.001
                                                     for i, k in enumerate("xy")):
                    off.set("x", str(entry[0]))
                    off.set("y", str(entry[1]))
                    if entry[2] and el.find("autoplace") is not None:
                        el.remove(el.find("autoplace"))
    removed = 0
    for voice in root.findall("./Score/Staff/Measure/voice"):
        for el in voice.findall("StaffText"):
            c = el.find("color")
            if c is not None and tuple(c.get(k) for k in "rgba") == ("1", "0", "2", "255"):
                voice.remove(el)
                removed += 1
    return {"removed": removed}


def pitch_ink(mscore, rasterizer, src, work, plugin_dir):
    """Render a clean staff copy. Keep the score and page masks private."""
    clean = work / ("staff" + src.suffix)
    if src.suffix.lower() == ".mscz":
        shutil.copyfile(src, clean)
        rewrite_mscz(clean, strip_pitch_labels)
    else:
        root = read_mscx(src)
        strip_pitch_labels(root)
        ET.ElementTree(root).write(clean, encoding="utf-8", xml_declaration=True)
    pdf = work / "staff.pdf"
    for cmd in ([mscore, str(clean), "-o", str(pdf)],
                [rasterizer, "-r", "240", "-mono", str(pdf), str(work / "page")]):
        proc = subprocess.run(cmd, capture_output=True, timeout=600)
        if proc.returncode:
            raise ValueError(f"Pitch label render failed ({proc.returncode}): {proc.stderr[-400:]!r}")
    pages = sorted(work.glob("page-*.pbm"), key=lambda p: int(p.stem.split("-")[-1]))
    if not pages:
        raise ValueError("No pages rendered for pitch labels")
    with (plugin_dir / "ink.json").open("w", encoding="ascii") as stream:
        stream.write("[")
        for i, page in enumerate(pages):
            magic, dimensions, data = page.read_bytes().split(b"\n", 2)
            w, h = map(int, dimensions.split())
            if magic != b"P4" or len(data) != ((w+7)//8)*h:
                raise ValueError(f"Invalid monochrome render for page {i+1}")
            if i:
                stream.write(",")
            json.dump({"width": w, "height": h, "bits": data.hex()}, stream)
        stream.write("]")
    shutil.copyfile(Path(__file__).with_name("PitchLabelsFit.qml"), plugin_dir / "PitchLabelsFit.qml")


def convert(src, dst, mscore=None, plugin_root=None, layout=None, *, isolated_dir=None, clearance=None, pitch_labels=False):
    if pitch_labels and (layout or clearance):
        raise ValueError("pitch labels preserve the staff layout and cannot use Jianpu layout options")
    src, dst = Path(src).resolve(), Path(dst).resolve()
    if src == dst:
        raise SystemExit("write to a new file; keep the staff edition as the source")
    plugin_dir = copy_plugin(isolated_dir) if isolated_dir else install(plugin_root)
    report_file = plugin_dir / "last-run.json"
    if report_file.exists() and not pitch_labels:
        report_file.unlink()
    mscore = find_mscore(mscore)
    started = time.time()
    # Write next to the target and replace it only after success, so a failed
    # run never destroys an earlier numbered edition.
    tmp = dst.with_name(dst.stem + ".harpscore-tmp" + dst.suffix)
    if tmp.exists():
        tmp.unlink()
    with tempfile.TemporaryDirectory() as folder:
        source = layout_source(src, folder, layout) if layout else src
        if pitch_labels:
            # A prior run must never leave page data next to the installed plugin.
            with tempfile.TemporaryDirectory(dir=plugin_dir.parent, prefix="hspitch") as private:
                ext = copy_plugin(Path(private))
                rasterizer = shutil.which("pdftoppm")
                name = "harpscorepitchlabels.qml"
                if rasterizer:
                    pitch_ink(mscore, rasterizer, src, Path(folder), ext)
                    name = "pitchlabelsfit.qml"
                uri = f"musescore://extensions/v1/{ext.name}/{name}"
                code, output = run_plugin(mscore, source, tmp, uri=uri)
                if code or not (ext / "last-run.json").is_file():
                    raise ValueError(f"Pitch label conversion failed (exit {code}): {output[-500:]}")
                report = json.loads((ext / "last-run.json").read_text(encoding="utf-8"))
        elif isolated_dir:
            name = "harpscorejianpu.qml"
            if clearance:
                name = "jianpuclearance.qml"
                shutil.copyfile(Path(__file__).with_name("JianpuClearance.qml"), plugin_dir / "JianpuClearance.qml")
                (plugin_dir / "clearance.json").write_text(json.dumps(clearance), encoding="utf-8")
            uri = f"musescore://extensions/v1/{plugin_dir.name}/{name}"
            code, output = run_plugin(mscore, source, tmp, uri=uri)
            if code:
                raise ValueError(f"MuseScore conversion failed (exit {code}): {output[-500:]}")
        else:
            code, output = run_plugin(mscore, source, tmp)
    if not tmp.exists():
        sys.stderr.write(output[-4000:])
        raise SystemExit(f"MuseScore wrote no output (exit {code}); {dst.name} left unchanged")
    if not pitch_labels:
        report = json.loads(report_file.read_text()) if report_file.exists() else {"errors": ["plugin report missing"]}
    if pitch_labels and report.get("mode") != "pitch-labels":
        report.setdefault("errors", []).append("Missing pitch label report")
    if tmp.suffix == ".mscz":
        bind = any(job["kind"] == "margin" for job in clearance or [])
        report.update(rewrite_mscz(tmp, lambda root: {} if pitch_labels else finish_numbered(root, bind), src))
    else:
        report.update(restDotsHidden=0, bracketsHidden=0)
    # The output must open in MuseScore: playback data can match while a
    # bar is structurally broken (MuseScore then refuses the file).
    load_error = load_check(mscore, tmp)
    if load_error:
        report.setdefault("errors", []).append("MuseScore cannot open the output: " + load_error)
    report["verify"] = verify(src, tmp)
    # MuseScore may re-fit an inconsistent bar while loading (file says one
    # length, the time signature another). The plugin reports the lengths it
    # saw; such bars are a property of the source, not a plugin change.
    loaded = report.get("measureTicks") or []
    normalized = sorted(mi for mi, ticks in source_bar_ticks(src).items()
                        if mi < len(loaded) and loaded[mi] != ticks)
    if normalized:
        report["notes"] = [f"bar {mi + 1}: the file stores {source_bar_ticks(src)[mi]} ticks but MuseScore loads "
                           f"{loaded[mi]}; playback in MuseScore already uses the loaded length" for mi in normalized]
        report["verify"] = [p for p in report["verify"]
                            if not any(p.startswith(f"staff ") and f"({mi}, 'measure'," in p for mi in normalized)]
    report["seconds"] = round(time.time() - started, 1)
    if report.get("errors") or report["verify"]:
        report["output"] = f"not written: kept {tmp.name} for inspection"
        return report
    tmp.replace(dst)
    report["output"] = str(dst)
    return report


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("install", help="copy the plugin into MuseScore's plugin folder")
    p.add_argument("--plugin-root")
    p = sub.add_parser("convert", help="headless conversion of harmonica staves to jianpu")
    p.add_argument("source"); p.add_argument("output")
    p.add_argument("--mscore"); p.add_argument("--plugin-root")
    p.add_argument("--pitch-labels", action="store_true", help="keep the staff and add handwritten fixed-C pitch numbers above the notes")
    p.add_argument("--print-layout", action="store_true", help="apply print typography and spacing")
    p.add_argument("--systems", help="systems per page, repeat last count (e.g. 4,5)")
    p.add_argument("--move", action="append", default=[], help="move a system boundary, e.g. 2:+1 or 2:-1")
    p.add_argument("--gap", action="append", default=[], help="minimum staff gap in sp, e.g. 2:3:9.5")
    p = sub.add_parser("verify", help="check that native playback data is unchanged")
    p.add_argument("source"); p.add_argument("output")
    p = sub.add_parser("inspect", help="render and locate collisions on saved Jianpu pages")
    p.add_argument("source", type=Path)
    p.add_argument("output", type=Path, help="new local directory for private render evidence")
    p.add_argument("--mscore")
    p.add_argument("--plugin-root", type=Path, help="plugin directory scanned by MuseScore")
    p.add_argument("--rebuild", action="store_true", help="convert to a new MSCZ, try rendered clearance and compare native events and MIDI")
    args = ap.parse_args(argv)

    if args.cmd == "inspect":
        from jianpu_inspect import inspect_score
        try:
            summary = inspect_score(args.source, args.output, args.rebuild, args.mscore, args.plugin_root)
        except SystemExit as exc:
            ap.error(f"inspection incomplete: {exc}")
        except (OSError, ValueError, TypeError, KeyError, IndexError, StopIteration, ArithmeticError,
                ET.ParseError, zipfile.BadZipFile, subprocess.SubprocessError) as exc:
            ap.error(f"inspection incomplete ({type(exc).__name__}): {exc}")
        print(json.dumps(summary, ensure_ascii=False, indent=2))
        return 1 if summary["musicUnchanged"] is False else 0

    if args.cmd == "install":
        print(install(args.plugin_root))
        return 0
    if args.cmd == "verify":
        try:
            problems = verify(args.source, args.output)
        except ValueError as exc:
            ap.error(str(exc))
        print("native music unchanged" if not problems else "\n".join(problems))
        return 1 if problems else 0
    try:
        layout = layout_options(args.print_layout, args.systems, args.move, args.gap)
        report = convert(args.source, args.output, args.mscore, args.plugin_root, layout, pitch_labels=args.pitch_labels)
    except ValueError as exc:
        ap.error(str(exc))
    print(json.dumps(report, ensure_ascii=False, indent=1))
    return 1 if report.get("errors") or report.get("verify") else 0


if __name__ == "__main__":
    sys.exit(main())
