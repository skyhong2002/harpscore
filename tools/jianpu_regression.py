#!/usr/bin/env python3
"""Compare native score events and MuseScore MIDI exports, optionally pairing rendered pages."""
import argparse
import base64
from collections import Counter, defaultdict, deque
from hashlib import sha256
from io import BytesIO
from itertools import zip_longest
import json
from pathlib import Path
import struct
import sys
import xml.etree.ElementTree as ET
import zipfile

from harpscore_jianpu import native_events, read_mscx
from jianpu_collisions import page_files


def _read(stream, count):
    data = stream.read(count)
    if len(data) != count:
        raise ValueError("truncated MIDI")
    return data


def _vlq(stream):
    value = 0
    for _ in range(4):
        byte = _read(stream, 1)[0]
        value = (value << 7) | (byte & 127)
        if byte < 128:
            return value
    raise ValueError("invalid MIDI variable-length value")


def _track_notes(data, track, extra_offs):
    """Decode the performance for diagnostics. Raw MIDI equality is a separate requirement."""
    stream = BytesIO(data)
    tick = 0
    running = None
    active = defaultdict(deque)
    while stream.tell() < len(data):
        tick += _vlq(stream)
        status = _read(stream, 1)[0]
        if status < 0x80:
            if running is None:
                raise ValueError("missing MIDI running status")
            stream.seek(-1, 1)
            status = running
        if status == 0xff:
            running = None
            meta = _read(stream, 1)[0]
            payload = _read(stream, _vlq(stream))
            if meta == 0x2f:
                if payload or stream.tell() != len(data) or any(active.values()):
                    raise ValueError(f"invalid track ending or unfinished MIDI notes in track {track}")
                return
            continue
        if status in (0xf0, 0xf7):
            running = None
            _read(stream, _vlq(stream))
            continue
        if status >= 0xf0:
            raise ValueError("unsupported MIDI system event")
        running = status
        kind, channel = status >> 4, status & 15
        params = _read(stream, 1 if kind in (12, 13) else 2)
        if max(params) > 127:
            raise ValueError("invalid MIDI data byte")
        if kind not in (8, 9):
            continue
        pitch, velocity = params
        pending = active[channel, pitch]
        if kind == 9 and velocity:
            pending.append((tick, velocity))
        else:
            if not pending:
                # MuseScore can emit an additional release on another channel
                # when two piano staves rearticulate a unison. Keep it as data.
                extra_offs.append((track, channel, pitch, tick, velocity))
                continue
            onset, attack = pending.popleft()
            yield track, channel, pitch, onset, tick - onset, attack
    raise ValueError(f"missing MIDI end-of-track in track {track}")


def midi_events(data):
    """Read MuseScore SMF 0/1 with metrical ticks. Keep repeated unisons, including overlaps."""
    source = BytesIO(data)
    if _read(source, 8) != b"MThd\0\0\0\6":
        raise ValueError("invalid MIDI header")
    fmt, tracks, division = struct.unpack(">HHH", _read(source, 6))
    if fmt not in (0, 1) or not tracks or (fmt == 0 and tracks != 1) or not 0 < division < 32768:
        raise ValueError("expected MIDI format 0 or 1 with ticks per quarter note")
    notes, extra_offs = [], []
    for track in range(1, tracks + 1):
        if _read(source, 4) != b"MTrk":
            raise ValueError("missing MIDI track")
        length = int.from_bytes(_read(source, 4), "big")
        notes.extend(_track_notes(_read(source, length), track, extra_offs))
    if source.read(1) or not notes:
        raise ValueError("trailing MIDI data or no played notes")
    return {"format": fmt, "tracks": tracks, "ticksPerQuarter": division,
            "columns": ["track", "channel", "pitch", "onsetTicks", "durationTicks", "velocity"],
            "notes": sorted(notes), "extraNoteOffColumns": ["track", "channel", "pitch", "tick", "velocity"],
            "extraNoteOffs": extra_offs}


def _native(path):
    root = read_mscx(path)
    staff = root.findall("Score/Staff")
    ids = {s.get("id") for s in staff}
    if not staff or not all(ids) or len(ids) != len(staff) or root.find("Score/Staff/Measure/voice/Chord/Note") is None:
        raise ValueError("expected a non-empty native MuseScore score with distinct staff IDs")
    return native_events(root)


def _first_diff(before, after):
    for index, (old, new) in enumerate(zip_longest(before, after)):
        if old != new:
            return {"index": index, "before": old, "after": new}
    return None


def _note_diff(before, after):
    """Report actual missing and added notes. Inserting a note must not shift every later match."""
    old, new = Counter(before), Counter(after)
    result = {}
    for name, changed in (("removed", old - new), ("added", new - old)):
        earliest = min(changed, key=lambda note: (note[3], note), default=None)
        result[name] = {"count": sum(changed.values()), "first": earliest}
    return result


def _pages(folder, score_hash, midi_hash):
    """Require the current renderer's manifest, not a directory of unidentified images."""
    layout = json.loads((folder / "layout.json").read_text(encoding="utf-8"))
    expected = layout["svgSha256"]
    paths = page_files(folder, layout["pages"])
    if (layout["schema"] != 1 or layout["scoreSha256"] != score_hash or not isinstance(expected, dict)
            or {p.name for p in paths} != expected.keys()):
        raise ValueError("render manifest does not match score or SVG pages")
    if layout.get("midiSha256") != midi_hash:
        raise ValueError("MIDI export missing from or inconsistent with layout.json. Use matching --rebuild output")
    return [(p, expected[p.name]) for p in paths]


def _pair_pages(output, before, after):
    """Keep both sides at their own aspect ratio and explicitly show added or removed pages."""
    pairs = []
    with (output / "pages.html").open("x", encoding="utf-8") as html:
        html.write("""<!doctype html><html lang="zh-Hant"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
<title>簡譜前後對照 · Jianpu page comparison</title>
<style>body{font:1rem/1.6 system-ui;color:#122e38;margin:1rem}a{color:#005c71;text-underline-offset:.2em}
nav{display:flex;gap:.75rem;flex-wrap:wrap}section{display:flex;gap:1rem}figure{margin:0;flex:1;min-width:0}
img{width:100%;border:1px solid #777}@media(max-width:45rem){section{display:block}}</style>
<main id="top"><h1>簡譜前後對照 · <span lang="en">Jianpu page comparison</span></h1>
<p>分頁或換行改變時，請按同一小節核對。<span lang="en">Compare the same measures across system and page breaks.</span></p>
<nav aria-label="頁碼 / Pages">""")
        for page in range(1, max(len(before), len(after)) + 1):
            html.write(f'<a href="#p{page}">{page}</a>')
        html.write("</nav>")
        for page, pair in enumerate(zip_longest(before, after), 1):
            record = {"page": page}
            html.write(f'<h2 id="p{page}">第 {page} 頁 · <span lang="en">Page {page}</span></h2><section>')
            for side, label, entry in zip(("Before", "After"), ("修改前", "修改後"), pair):
                html.write(f'<figure><figcaption>{label} · <span lang="en">{side}</span></figcaption>')
                if entry:
                    path, digest = entry
                    data = path.read_bytes()
                    if (sha256(data).hexdigest() != digest
                            or ET.fromstring(data).tag != "{http://www.w3.org/2000/svg}svg"):
                        raise ValueError(f"{side} page {page} does not match render manifest")
                    encoded = base64.b64encode(data).decode("ascii")
                    html.write(f'<img loading="lazy" alt="{label}第 {page} 頁 / {side}, page {page}" '
                               f'src="data:image/svg+xml;base64,{encoded}">')
                else:
                    html.write('<p>此版本沒有這頁。<span lang="en">No page in this edition.</span></p>')
                html.write("</figure>")
                record[side.lower()] = entry[1] if entry else None
            html.write('</section><a href="#top">回頁首 / Back to top</a>')
            pairs.append(record)
        html.write("</main></html>")
    return pairs


def _write(path, obj):
    with path.open("x", encoding="utf-8") as stream:
        json.dump(obj, stream, ensure_ascii=False, default=str, indent=2 if path.name == "regression.json" else None)
        stream.write("\n")


def compare(before, after, before_midi, after_midi, output, before_svg=None, after_svg=None):
    """Save event evidence in a fresh directory. Only the final regression.json records success."""
    if (before_svg is None) != (after_svg is None):
        raise ValueError("supply both SVG directories or neither")
    if Path(before_midi).samefile(after_midi):
        raise ValueError("supply separate MIDI exports of the two scores")
    output = Path(output)
    output.mkdir(parents=True, exist_ok=True, mode=0o700)
    if any(output.iterdir()):
        raise ValueError("use a new, empty output directory")
    report = {"schema": 1, "native": {}, "midi": {}}
    native = report["native"]
    midi = report["midi"]
    scores = []
    exports = []
    events = []
    for side, score, performance in (("before", before, before_midi), ("after", after, after_midi)):
        score, performance = Path(score), Path(performance)
        native_data = _native(score)
        scores.append(native_data)
        raw = performance.read_bytes()
        exports.append(raw)
        decoded = midi_events(raw)
        events.append(decoded)
        native[side] = {"sha256": sha256(score.read_bytes()).hexdigest(),
                        "events": sum(len(staff) for staff in native_data.values())}
        midi[side] = {"sha256": sha256(raw).hexdigest(), "notes": len(decoded["notes"]),
                      "extraNoteOffs": len(decoded["extraNoteOffs"]),
                      "ticksPerQuarter": decoded["ticksPerQuarter"]}
        _write(output / f"{side}-native.json", native_data)
        _write(output / f"{side}-midi.json", decoded)
    native["equal"] = scores[0] == scores[1]
    native["differences"] = {
        staff: _first_diff(scores[0].get(staff, ()), scores[1].get(staff, ()))
        for staff in sorted(scores[0].keys() | scores[1].keys()) if scores[0].get(staff) != scores[1].get(staff)
    }
    midi["byteEqual"] = exports[0] == exports[1]
    midi["notesEqual"] = events[0] == events[1]
    if not midi["byteEqual"]:
        midi["firstByteDifference"] = _first_diff(*exports)
        midi["noteDifferences"] = _note_diff(events[0]["notes"], events[1]["notes"])
        midi["firstExtraNoteOffDifference"] = _first_diff(events[0]["extraNoteOffs"], events[1]["extraNoteOffs"])
    if before_svg is not None:
        report["pages"] = _pair_pages(
            output,
            _pages(Path(before_svg), native["before"]["sha256"], midi["before"]["sha256"]),
            _pages(Path(after_svg), native["after"]["sha256"], midi["after"]["sha256"]),
        )
    report["ok"] = native["equal"] and midi["byteEqual"] and midi["notesEqual"]
    _write(output / "regression.json", report)
    return report


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("before", "after"):
        parser.add_argument(f"--{name}", type=Path, required=True, help="native .mscz or .mscx")
        parser.add_argument(f"--{name}-midi", type=Path, required=True, help="matching MuseScore MIDI export")
        parser.add_argument(f"--{name}-svg", type=Path, help="inspect SVG directory with layout.json")
    parser.add_argument("--output", type=Path, required=True, help="new evidence directory")
    args = parser.parse_args(argv)
    try:
        report = compare(**vars(args))
    except (OSError, ValueError, KeyError, IndexError, TypeError, StopIteration, ZeroDivisionError,
            ET.ParseError, zipfile.BadZipFile) as error:
        parser.error(f"comparison incomplete ({type(error).__name__}): {error}")
    print(json.dumps(report, ensure_ascii=False, default=str))
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
