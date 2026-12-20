"""Propose small corrections from rendered ink. Studio applies them to a fresh copy."""
from collections import Counter, defaultdict
import json
import math
import re

from harpscore_jianpu import played_measures, read_mscx
from jianpu_collisions import intersect


def bars(score):
    return [list(played_measures(staff)) for staff in score.findall("./Score/Staff")]


def staff_text(bar, label):
    matches = [e for e in bar.iter("StaffText") if e.find("text") is not None
               and "".join(e.find("text").itertext()) == label]
    return matches[0] if len(matches) == 1 else None


def automatic_label(source, numbered, label):
    """Only extend a lift that the first conversion made to a default staff text."""
    original, placed = staff_text(source, label), staff_text(numbered, label)
    return (original is not None and placed is not None
            and original.find("offset") is None and original.find("pos") is None
            and original.findtext("autoplace", "1") == "1"
            and original.findtext("placement", "above") == "above"
            and placed.find("offset") is not None)


def label_box(label, shapes):
    ink = [s.box for s in shapes if s.mark is label]
    if ink:
        return tuple(fn(box[k] for box in ink) for k, fn in enumerate((min, min, max, max)))
    return None


def vacant_offset(label, shapes, meter, width):
    # Include native symbols, even those outside the pair detector.
    l, t, r, b = label_box(label, shapes)
    obstacles = [s for s in shapes if s.mark is not label
                 and intersect(s.box, (l-4, t-4, r+4, b+4))]
    # Never jump over unlocated ink or another staff. A meter can
    # already straddle its opening barline or a native measure number.
    foreign = []
    for s in obstacles:
        if s.mark:
            if (s.mark["staff"], s.mark["system"]) == (label["staff"], label["system"]):
                continue
        elif meter and s.kind in {"BarLine", "MeasureNumber"} and intersect((l, t, r, b), s.box):
            continue
        foreign.append(s.box)
    for step in range(1, 61):
        distance = step / 20
        offsets = [(0, -distance)]
        if meter and distance <= 2.4:
            offsets.extend([(-distance, 0), (distance, 0)])
        for dx, dy in offsets:
            box = l+dx-0.17, t+dy-0.17, r+dx+0.17, b+dy+0.17
            swept = min(l, l+dx), t+dy, max(r, r+dx), b
            if any(intersect(swept, obstacle) for obstacle in foreign):
                continue
            if min(box[:2]) > 1 and box[2] < width - 1 and not any(intersect(box, o.box) for o in obstacles):
                return dx, dy
    return None


class PlacementCheck:
    """Inspect the actual reopened location, including native-on-native contacts."""
    def __init__(self, jobs):
        self.pending = [job for job in jobs if job["kind"] != "margin"]

    def check_page(self, page, shapes, marks):
        for job in list(self.pending):
            if job["page"] != page:
                continue
            matches = [m for m in marks if m["kind"] == "StaffText"
                       and m["overlay"] == (job["kind"] == "meter")
                       and all(m[k] == job[k] for k in ("staff", "measure", "tick", "text"))]
            if len(matches) != 1:
                continue
            label = matches[0]
            box = label_box(label, shapes)
            if box and not any(s.mark is not label and intersect(box, s.box) for s in shapes):
                self.pending.remove(job)


def spacing_record(root, name):
    try:
        values = json.loads(root.findtext(f"./Score/metaTag[@name='{name}']", "{}"))
    except (ValueError, RecursionError):
        return {}
    return values if isinstance(values, dict) else {}


def recorded_space(value, expected):
    return (type(expected) in (float, int) and value is not None
            and abs(expected) < 100 and math.isclose(value, expected, abs_tol=0.00005))


class Planner:
    def __init__(self, source, numbered, conversion, original, layout):
        root = read_mscx(source)
        self.source = bars(root)
        self.numbered = bars(read_mscx(numbered))
        self.all_numbered = len(conversion["staves"]) == len(self.source)
        self.jobs = {}
        self.skipped = []
        self.width = layout["pageWidth"]
        self.original = {m["tick"]: m for m in original["measures"]}
        self.margins = spacing_record(root, "jianpuClearanceMargins")
        self.index = 0

    def record(self, key, job):
        previous = self.jobs.get(key)
        if previous and job["kind"] == "margin":
            job["dx"] = max(job["dx"], previous["dx"])
        job["targets"] = (previous["targets"] if previous else []) + [self.index]
        self.jobs[key] = job

    def margin(self, issue, marks, bar):
        index = bar["measure"] - 1
        if not self.all_numbered or not all(0 <= index < len(part) for part in self.source):
            return
        # Allow replay of known automatic margins. The plugin also checks the
        # actual end segment against its record before transferring space.
        original = self.original.get(bar["tick"])
        if not original or original["measure"] != bar["measure"]:
            return
        if any(part[index].find(".//leadingSpace") is not None for part in self.source):
            prior = self.margins.get(original["measureId"])
            if not (isinstance(prior, dict) and
                    recorded_space(original.get("openingSpace"), prior.get("start")) and
                    recorded_space(original.get("closingSpace"), prior.get("end"))):
                return
        glyphs = [m["box"] for m in marks if m["measure"] == bar["measure"]
                  and m["overlay"] and m["kind"] == "StaffText" and "/" not in m["text"]]
        x = issue["pointSp"][0]
        if not glyphs or not 0 <= bar["right"] - x <= 1.25:
            return
        # Move the entire onset grid, never an individual digit or chord name.
        dx = round(max(b[2] for b in glyphs) - x + 0.48, 3)
        if 0 < dx <= 1.5 and min(b[0] for b in glyphs) - dx > bar["left"] + 0.65:
            key = ("margin", bar["tick"])
            self.record(key, dict(kind="margin", barTick=bar["tick"], dx=dx,
                                  page=bar["page"], measure=bar["measure"]))

    def suggest(self, a, b, issue, shapes, marks, measures):
        self.index += 1
        if issue["estimated"] or issue["confidence"] != "high":
            return
        bar = measures.get(issue["measure"])
        if not bar:
            return
        if issue["kind"] == "BarLine/StaffText":
            if any(s.kind == "StaffText" and s.overlay and s.mark and "/" not in s.mark["text"]
                   for s in (a, b)):
                self.margin(issue, marks, bar)
            return
        for shape, other in ((a, b), (b, a)):
            label = shape.mark
            if shape.kind != "StaffText" or not label or label["measure"] != bar["measure"]:
                continue
            if other.mark and (other.mark["staff"] != label["staff"] or
                               other.mark["system"] != label["system"]):
                continue
            text = label["text"]
            octave = other.kind == "TextLineSegment" and other.overlay and other.mark and other.mark.get("octave")
            meter = shape.overlay and re.fullmatch(r"\d+/\d+", text)
            if meter:
                if not (octave or other.kind == "MeasureNumber"):
                    continue
            else:
                if shape.overlay or text not in {"rit.", "pizz."}:
                    continue
                if not (octave or (other.mark and other.kind == "StaffText" and other.overlay and
                                   (other.mark["text"] == "x" or re.fullmatch(r"\d+/\d+", other.mark["text"])))):
                    continue
                staff, index = label["staff"] - 1, bar["measure"] - 1
                if not all(0 <= staff < len(parts) and 0 <= index < len(parts[staff])
                           for parts in (self.source, self.numbered)):
                    continue
                if not automatic_label(self.source[staff][index], self.numbered[staff][index], text):
                    self.skipped.append(f'p. {bar["page"]} · m. {index+1} · check existing {text} position')
                    continue
            offset = vacant_offset(label, shapes, meter, self.width)
            if offset:
                key = label["staff"], label["tick"], text
                self.record(key, dict(kind="meter" if meter else "label", barTick=bar["tick"],
                                      staff=label["staff"], tick=label["tick"], text=text,
                                      dx=offset[0], dy=offset[1], page=bar["page"],
                                      measure=bar["measure"]))


def pair_key(i):
    return (i["page"], i["system"], i["staff"], i["measure"],
            tuple(sorted(zip(i["marks"], map(str, i["ticks"]), map(str, i["staves"])))))


def rejection(old, new, before, after, jobs):
    def positions(layout):
        return [(b["page"], b["system"], b["measure"], b["tick"]) for b in layout["measures"]]

    def identities(layout):
        # The trial may move ink, never remove, reassign or relabel it.
        return Counter(tuple((k, v) for k, v in sorted(mark.items()) if k != "box")
                       for mark in layout["marks"])

    if before["pages"] != after["pages"] or before["systems"] != after["systems"]:
        return "page or system breaks changed"
    if positions(before) != positions(after) or len(old["coverage"]) != len(new["coverage"]):
        return "measure or page coverage changed"
    if identities(before) != identities(after):
        return "visible marks changed"
    if Counter(new["warnings"]) - Counter(old["warnings"]):
        return "new inspection warning"
    for a, b in zip(old["coverage"], new["coverage"]):
        if a["paths"] != b["paths"] or a["overlayTextPaths"] != b["overlayTextPaths"]:
            return "rendered mark count changed"
        if any(b[k] > a[k] for k in a if k.startswith("unmatched")):
            return "reduced mark coverage"
    base = Counter(map(pair_key, old["issues"]))
    trial = Counter(map(pair_key, new["issues"]))
    if trial - base:
        return "new ink intersection"
    if any(pair_key(old["issues"][n-1]) in trial for job in jobs for n in job["targets"]):
        return "target intersection remains"
    # A repeated label can have several contacts at the same tick. Compare
    # the worst with the worst, keeping every occurrence and confidence level.
    def severities(issues):
        groups = defaultdict(list)
        for issue in issues:
            groups[pair_key(issue)].append(issue["overlapSp2"])
        return {key: sorted(values, reverse=True) for key, values in groups.items()}

    original = severities(old["issues"])
    for key, values in severities(new["issues"]).items():
        if any(v > limit + 0.001 for v, limit in zip(values, original[key])):
            return "larger ink intersection"

    def high(issues):
        return Counter(pair_key(i) for i in issues if i["confidence"] == "high")

    if high(new["issues"]) - high(old["issues"]):
        return "higher confidence intersection"
    if not base - trial:
        return "no verified improvement"
    return None
