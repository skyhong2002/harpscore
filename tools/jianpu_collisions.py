#!/usr/bin/env python3
"""Find overlapping ink in MuseScore Studio's outlined Jianpu SVG pages.

The companion layout.json identifies marks in the reopened score. Its boxes
only locate paths. A finding requires intersecting ink in the actual SVG.
This is a read-only diagnostic, not a guarantee that a page is legible.
Standard library only, Python 3.9+.
"""

import argparse
from collections import Counter, defaultdict
from functools import cached_property
import hashlib
import json
import math
from pathlib import Path
import re
import xml.etree.ElementTree as ET


# Only check pairs involving numbered notation, plus selected native symbols
# like a tuplet bracket crossing the slur above it on a numbered staff.
CURVES = {"SlurSegment", "TieSegment"}
NATIVE = CURVES | {"Tuplet", "Dynamic", "HairpinSegment"}
CHECK = NATIVE | {"StaffText", "TextLineSegment", "Articulation", "BarLine",
                  "Tempo", "RehearsalMark", "MeasureNumber", "Expression", "Harmony",
                  "Ornament", "TrillSegment", "Fermata", "Lyrics", "OttavaSegment",
                  "VoltaSegment", "SystemText", "Marker", "Jump", "Breath", "Arpeggio",
                  "GlissandoSegment", "TremoloSingleChord"}
NUMBER = re.compile(r"[-+]?(?:\d*\.\d+|\d+\.?\d*)(?:[eE][-+]?\d+)?")
SVG = "{http://www.w3.org/2000/svg}"


def intersect(a, b):
    left, top = max(a[0], b[0]), max(a[1], b[1])
    right, bottom = min(a[2], b[2]), min(a[3], b[3])
    if left < right and top < bottom:
        return left, top, right, bottom


def cubic(p, a, b, q):
    """Flatten a cubic in staff spaces, with more samples where it bends."""
    bend = max(abs(p[i] - 2*a[i] + b[i]) for i in (0, 1))
    bend = max(bend, *(abs(a[i] - 2*b[i] + q[i]) for i in (0, 1)))
    # Linear interpolation error <= max |second derivative| / (8 * n^2).
    count = max(1, math.ceil(math.sqrt(0.75 * bend / 0.003)))
    for i in range(1, count + 1):
        t = i / count
        u = 1 - t
        yield tuple(u**3*p[k] + 3*t*u*u*a[k] + 3*t*t*u*b[k] + t**3*q[k] for k in (0, 1))


def scan_edges(lines, y, even_odd):
    """Horizontal spans inside all glyph contours, preserving counters."""
    crossings = []
    for (x1, y1), (x2, y2) in lines:
        if (y1 <= y) != (y2 <= y):
            x = x1 + (x2 - x1) * (y - y1) / (y2 - y1)
            crossings.append((x, 1 if y2 > y1 else -1))
    winding = 0
    for x, direction in sorted(crossings):
        if winding == 0:
            start = x
        winding = winding ^ 1 if even_odd else winding + direction
        if winding == 0:
            yield start, x


def stroke_edges(p, q, r, square):
    """Outline of a line segment, including its actual stroke width."""
    dx, dy = q[0] - p[0], q[1] - p[1]
    length = math.hypot(dx, dy)
    if not length:
        return []
    dx, dy = r*dx/length, r*dy/length
    x, y = p
    u, v = q
    if square:
        x, y, u, v = x-dx, y-dy, u+dx, v+dy
    rect = [(x-dy, y+dx), (u-dy, v+dx), (u+dy, v-dx), (x+dy, y-dx)]
    return list(zip(rect, rect[1:] + rect[:1]))


def stroke_segments(points, dash):
    """MuseScore's dashed octave lines have a single on/off pair."""
    if not dash or (len(dash) == 2 and not dash[1]):
        yield from zip(points, points[1:])
        return
    if len(dash) != 2 or min(dash) <= 0:
        raise ValueError("Unsupported SVG dash pattern")
    pos = 0
    for a, b in zip(points, points[1:]):
        length = math.dist(a, b)
        if not length:
            continue
        dx, dy = (b[0]-a[0])/length, (b[1]-a[1])/length
        while pos < length:
            end = min(length, pos+dash[0])
            if end > 0:
                start = max(0, pos)
                yield (a[0]+dx*start, a[1]+dy*start), (a[0]+dx*end, a[1]+dy*end)
            pos += sum(dash)
        pos -= length + sum(dash)


class Shape:
    """A visible path or polyline in MuseScore 4's flat SVG format."""

    def __init__(self, el, scale, clips=None):
        self.el = el
        self.kind = el.get("class", "")
        self.overlay = self.kind in {"StaffText", "TextLineSegment"} and (
            el.get("fill") == "#000001" or el.get("stroke") == "#000001")
        self.mark = None
        self.clip = clips[el.get("clip-path")] if "clip-path" in el.attrib else None
        self.fill = el.get("fill") != "none" and float(el.get("fill-opacity", 1)) > 0
        self.stroke = el.get("stroke", "none") != "none" and float(el.get("stroke-opacity", 1)) > 0
        if not (self.fill or self.stroke):
            self.box = None
            return
        sx, b, c, sy, tx, ty = 1, 0, 0, 1, 0, 0
        if "transform" in el.attrib:
            matrix = el.get("transform")
            sx, b, c, sy, tx, ty = map(float, NUMBER.findall(matrix))
            if not matrix.startswith("matrix("):
                raise ValueError("Expected a MuseScore SVG matrix transform")
        unit = math.hypot(sx, b) / scale
        self.radius = float(el.get("stroke-width", 1))*unit/2 if self.stroke else 0
        self.dash = [float(n)*unit for n in NUMBER.findall(el.get("stroke-dasharray", ""))]
        if self.dash and float(el.get("stroke-dashoffset", 0)):
            raise ValueError("Unsupported SVG dash offset")
        path = el.get("d", el.get("points", ""))
        coords = list(map(float, NUMBER.findall(path)))
        if not coords:
            self.box = None
            return
        # Even in an all-numbered score MuseScore can rotate native marks
        # (for example an arpeggio) with an SVG matrix.
        self.points = [((sx*x + c*y + tx)/scale, (b*x + sy*y + ty)/scale)
                       for x, y in zip(coords[::2], coords[1::2])]
        xs, ys = zip(*self.points)
        r = self.radius
        self.box = (min(xs)-r, min(ys)-r, max(xs)+r, max(ys)+r)
        if self.clip:
            self.box = intersect(self.box, self.clip.box)
        self.commands = re.findall("[a-df-zA-DF-Z]", path) if "d" in el.attrib else []
        if self.kind in CHECK and (len(coords) % 2 or
                set(self.commands) - {"M", "L", "C", "Z", "z"}):
            raise ValueError(f"Unsupported MuseScore SVG path for {self.kind}")

    @cached_property
    def outlines(self):
        """Only flatten paths whose broad bounds meet another symbol."""
        contours = []
        if not self.commands:
            contours.append(self.points)
        else:
            points = iter(self.points)
            for cmd in self.commands:
                if cmd == "M":
                    contours.append([next(points)])
                elif cmd == "C":
                    line = contours[-1]
                    line.extend(cubic(line[-1], next(points), next(points), next(points)))
                elif cmd == "L":
                    contours[-1].append(next(points))
                else:
                    contours[-1].append(contours[-1][0])
            if next(points, None) is not None:
                raise ValueError("Unsupported implicit SVG path command")
        fills, strokes, caps = [], [], []
        cap = self.el.get("stroke-linecap")
        for line in contours:
            if self.fill:
                fills.extend(zip(line, line[1:] + line[:1]))
            if self.stroke:
                for p, q in stroke_segments(line, self.dash):
                    strokes.append(stroke_edges(p, q, self.radius, cap == "square"))
                    if cap == "round":
                        caps.extend((p, q))
        return fills, strokes, caps

    def spans(self, y):
        fills, strokes, caps = self.outlines
        even_odd = self.el.get("fill-rule", self.el.get("clip-rule")) == "evenodd"
        spans = list(scan_edges(fills, y, even_odd))
        for edges in strokes:
            spans.extend(scan_edges(edges, y, False))
        for cx, cy in caps:
            if abs(y-cy) < self.radius:
                half = math.sqrt(self.radius**2 - (y-cy)**2)
                spans.append((cx-half, cx+half))
        if self.clip:
            spans = [(max(a, l), min(b, r)) for l, r in self.clip.spans(y) for a, b in spans
                     if b > l and a < r]
        end = -math.inf
        for a, b in sorted(spans):
            if b > end:
                yield max(a, end), b
                end = b

    @property
    def name(self):
        text = self.mark.get("text") if self.mark else None
        if self.kind == "Dynamic" and text:
            for word, letter in (("Mezzo", "m"), ("Forte", "f"), ("Piano", "p")):
                text = text.replace("dynamic" + word, letter)
        return self.kind + (" " + text if text else "")


def ink_overlap(a, b, box):
    """Integrate common filled width on horizontal slices at most .01 sp apart."""
    _, top, _, bottom = box
    rows = max(1, math.ceil((bottom - top) * 100))
    step = (bottom - top) / rows
    area = 0
    hit = None
    for row in range(rows):
        y = top + (row + 0.5) * step
        left, right = list(a.spans(y)), list(b.spans(y))
        for x1, x2 in left:
            for u1, u2 in right:
                start, end = max(x1, u1), min(x2, u2)
                if end > start:
                    area += (end - start) * step
                    if hit is None:
                        hit = ((start + end)/2, y)
    return area, hit


def attach_marks(shapes, marks):
    """Match by local ink bounds, never by SVG paint order.

    A chord label with accidentals in another font produces several paths.
    Each may be a proper subset of the same annotation's layout box.
    """
    by_row = defaultdict(list)
    for mark in marks:
        _, top, _, bottom = mark["box"]
        for row in range(math.floor(top), math.floor(bottom) + 1):
            by_row[mark["kind"], row].append(mark)
    assigned = set()
    for shape in shapes:
        left, top, right, bottom = shape.box
        row = math.floor((top + bottom) / 2)
        candidates = []
        for mark in by_row[shape.kind, row]:
            if shape.kind == "StaffText" and mark["overlay"] != shape.overlay:
                continue
            common = intersect(shape.box, mark["box"])
            if not common:
                continue
            l, t, r, b = common
            coverage = (r-l)*(b-t) / ((right-left)*(bottom-top))
            if coverage < 0.45:
                continue
            mismatch = sum(abs(a-b) for a, b in zip(shape.box, mark["box"]))
            # Several independent dynamics can land at exactly the same
            # coordinates. Assign tied candidates once before reusing them.
            candidates.append((round(mismatch + 4*(1 - coverage), 3), id(mark) in assigned, mark))
        if candidates:
            shape.mark = min(candidates, key=lambda entry: entry[:2])[2]
            assigned.add(id(shape.mark))


def check_pair(a, b, numbered):
    if a.mark and a.mark is b.mark:
        return False
    kinds = {a.kind, b.kind}
    if not (a.overlay or b.overlay):
        if not kinds <= NATIVE or (len(kinds) == 1 and a.kind not in CURVES | {"Dynamic"}):
            return False
        if kinds <= CURVES and not (a.mark and b.mark):
            return False
        if not any(s.mark and s.mark["staff"] in numbered for s in (a, b)):
            return False
    # A shared hook and octave line, or a line crossing a bar, is legitimate.
    if kinds <= {"TextLineSegment", "BarLine"}:
        return False
    return True


def visible_shapes(shapes):
    """Unison ties may be painted twice. Only collapse identical strokes
    at the same staff and tick. Preserve duplicate text and dynamics.
    """
    seen = set()
    for s in shapes:
        if s.kind in CURVES and s.mark and s.mark.get("tick") is not None:
            key = s.mark["staff"], s.mark["tick"], tuple(sorted(s.el.attrib.items()))
            if key in seen:
                continue
            seen.add(key)
        yield s


def locate(point, pair, marks, measures):
    """For unlabelled line segments, suggest only a nearby numbered staff.

    Multiple systems can have the same x. Require a matching measure range
    AND a nearby glyph. Ambiguous staff or system stays unassigned.
    """
    x, y = point
    for shape in pair:
        span = shape.mark
        if span and span.get("isSpan") and span["measure"] in measures:
            system = measures[span["measure"]]["system"]
            for bar in measures.values():
                if system == bar["system"] and bar["left"] <= x < bar["right"]:
                    return dict(span, measure=bar["measure"])
    nearby = []
    for mark in marks:
        if not mark["overlay"] or mark["kind"] != "StaffText":
            continue
        bar = measures.get(mark["measure"])
        if not bar or not bar["left"] <= x < bar["right"]:
            continue
        l, t, r, b = mark["box"]
        distance = math.hypot(max(l-x, 0, x-r), max(t-y, 0, y-b))
        if distance < 5:
            nearby.append((distance, mark))
    if not nearby:
        return {}
    distance, mark = min(nearby, key=lambda entry: entry[0])
    if any(d < distance + 0.5 and (m["staff"], m["measure"]) != (mark["staff"], mark["measure"])
           for d, m in nearby):
        return {}
    return mark


def findings(shapes, numbered, marks, measures):
    active = []
    seen = set()
    for b in sorted(shapes, key=lambda s: (s.box[0], s.box[1], s.kind)):
        active = [a for a in active if a.box[2] > b.box[0]]
        for a in active:
            box = intersect(a.box, b.box)
            if not box or not check_pair(a, b, numbered):
                continue
            pair = frozenset(id(s.mark or s) for s in (a, b))
            if pair in seen:
                continue
            area, point = ink_overlap(a, b, box)
            if not point:
                continue
            seen.add(pair)
            # Prefer the glyph under the collision. The start of a slur may
            # be on a different system, even a different page.
            anchors = [s.mark for s in (a, b) if s.mark and not s.mark.get("isSpan")]
            anchor = next((m for m in anchors if m["overlay"]), anchors[0] if anchors else None)
            estimated = not anchor
            if estimated:
                anchor = locate(point, (a, b), marks, measures)
            reliable = not estimated and area >= 0.003 and all(
                s.mark or s.kind not in {"StaffText", "Dynamic"} for s in (a, b))
            yield a, b, {
                "part": anchor.get("part"), "staff": anchor.get("staff"),
                "system": measures.get(anchor.get("measure"), {}).get("system"),
                "estimated": estimated,
                "measure": anchor.get("measure"), "marks": [a.name, b.name],
                "ticks": [s.mark.get("tick") if s.mark else None for s in (a, b)],
                "staves": [s.mark["staff"] if s.mark else None for s in (a, b)],
                "kind": "/".join(sorted([a.kind, b.kind])),
                "confidence": "high" if reliable else "review",
                "pointSp": [round(v, 4) for v in point],
                "overlapSp2": round(area, 6),
            }
        active.append(b)


def crop_svg(shapes, scale, point, pair, target):
    """Keep nearby geometry only. Never embed a whole page, script or link."""
    x, y = point
    rect = x-7, y-4, x+7, y+4
    view = " ".join(f"{v * scale:.6f}" for v in (rect[0], rect[1], 14, 8))
    root = ET.Element("svg", xmlns=SVG[1:-1], viewBox=view, width="840", height="480")
    ET.SubElement(root, "title").text = "Overlapping ink at centre: " + " / ".join(s.name for s in pair)
    ET.SubElement(root, "rect", x=str(rect[0]*scale), y=str(rect[1]*scale),
                  width=str(14*scale), height=str(8*scale), fill="#ffffff")
    defs = ET.SubElement(root, "defs")
    # Draw the selected pair last. Another coincident dynamic must not
    # hide both highlights. Keep a hint of the lower colour at crossings.
    nearby = [s for s in shapes if s not in pair and intersect(s.box, rect)]
    for i, s in enumerate([*nearby, *pair]):
        el = ET.SubElement(root, s.el.tag[len(SVG):])
        if s.clip:
            clip = ET.SubElement(defs, "clipPath", id=f"mask{i}")
            ET.SubElement(clip, "path", d=s.clip.el.get("d"),
                          **{"clip-rule": s.clip.el.get("clip-rule", "nonzero")})
            el.set("clip-path", f"url(#mask{i})")
        for key in ("d", "points", "transform", "stroke-width", "stroke-linejoin", "stroke-linecap",
                    "stroke-miterlimit", "fill-rule", "stroke-dasharray", "stroke-dashoffset"):
            if key in s.el.attrib:
                el.set(key, s.el.get(key))
        ink = "#b42510" if s is pair[0] else "#0058b0" if s is pair[1] else "#242424"
        el.set("fill", ink if s.fill else "none")
        el.set("stroke", ink if s.stroke else "none")
        if s is pair[1]:
            el.set("opacity", "0.75")
    with target.open("xb") as out:
        ET.ElementTree(root).write(out, encoding="utf-8", xml_declaration=True)


def inspect_page(raw, page, marks, layout, output, suggest=None, check_page=None):
    svg = ET.fromstring(raw)
    if svg.tag != SVG + "svg" or svg.find(SVG + "g") is not None or svg.find(SVG + "text") is not None:
        raise ValueError("Expected a flat, outlined SVG exported by MuseScore Studio")
    x, y, width, height = map(float, svg.get("viewBox", "").split())
    scale = width / layout["pageWidth"]
    if x or y or not (scale > 0 and height > 0 and math.isfinite(scale)):
        raise ValueError("Invalid SVG page geometry")
    shapes = []
    clips = {}
    for mask in svg.findall(SVG + "defs/" + SVG + "clipPath"):
        if len(mask) != 1 or mask[0].tag != SVG + "path" or "transform" in mask[0].attrib:
            raise ValueError("Unsupported SVG clipping path")
        clips[f"url(#{mask.get('id')})"] = Shape(mask[0], scale)
    for el in svg:
        if el.tag not in {SVG + "path", SVG + "polyline"} or not el.get("class"):
            continue
        if not float(el.get("opacity", 1)) or el.get("display") == "none" or el.get("visibility") == "hidden":
            continue
        shape = Shape(el, scale, clips)
        if shape.box:
            shapes.append(shape)
    checked = [s for s in shapes if s.kind in CHECK]
    attach_marks(checked, marks)
    if check_page:
        check_page(page, shapes, marks)
    numbered = {m["staff"] for m in marks if m["overlay"] and m["kind"] == "StaffText"}
    glyphs = [s for s in checked if s.kind == "StaffText" and s.overlay]
    if (numbered or glyphs) and not any(s.mark for s in glyphs):
        raise ValueError(f"Page {page}: no numbered text matched the exported layout")
    issues = []
    measures = {m["measure"]: m for m in layout.get("measures", []) if m["page"] == page}
    distinct = list(visible_shapes(checked))
    for a, b, issue in findings(distinct, numbered, marks, measures):
        if suggest is not None:
            suggest(a, b, issue, shapes, marks, measures)
        path = f"crops/p{page:03d}-{len(issues)+1:04d}.svg"
        crop_svg(shapes, scale, issue["pointSp"], (a, b), output / path)
        issues.append(dict(issue, page=page, crop=path))
    return issues, {
        "page": page, "issues": len(issues), "paths": dict(sorted(Counter(s.kind for s in checked).items())),
        "systemStarts": [s["measure"] for s in layout.get("systems", []) if s["page"] == page],
        "coincidentCurves": len(checked) - len(distinct),
        "unmatchedCurvePaths": sum(s.kind in CURVES and s.mark is None for s in checked),
        "unmatchedDynamicPaths": sum(s.kind == "Dynamic" and s.mark is None for s in checked),
        "unmatchedTupletPaths": sum(s.kind == "Tuplet" and s.mark is None for s in checked),
        "overlayTextPaths": len(glyphs), "unmatchedTextPaths": sum(s.mark is None for s in glyphs),
        "renderer": svg.findtext(SVG + "desc"),
    }


def page_files(folder, count):
    paths = list(folder.glob("*.svg"))
    if count != len(paths) or not paths:
        raise ValueError("Missing or extra SVG pages")
    if count == 1:
        return paths
    result = {}
    for p in paths:
        match = re.fullmatch(r"(.*)-(\d+)", p.stem)
        if not match:
            raise ValueError("Expected page numbers in MuseScore SVG filenames")
        result[int(match[2])] = p
    if set(result) != set(range(1, count + 1)):
        raise ValueError("Expected consecutive SVG pages starting with 1")
    return [result[i] for i in sorted(result)]


def analyze(score, svg_dir, output, suggest=None, check_page=None):
    """Check one complete, hash-bound export and write a new report and crops."""
    score, folder, output = map(Path, (score, svg_dir, output))
    raw = (folder / "layout.json").read_bytes()
    layout = json.loads(raw)
    if layout["schema"] != 1 or layout["scoreSha256"] != hashlib.sha256(score.read_bytes()).hexdigest():
        raise ValueError("Wrong score or incompatible layout.json")
    paths = page_files(folder, layout["pages"])
    if set(layout["svgSha256"]) != {p.name for p in paths}:
        raise ValueError("SVG page list does not match layout.json")
    marks = defaultdict(list)
    for mark in layout["marks"]:
        if not 1 <= mark["page"] <= len(paths) or mark["staff"] < 1 or mark["measure"] < 1:
            raise ValueError("Invalid mark location in layout.json")
        marks[mark["page"]].append(mark)
    if not any(m["kind"] == "StaffText" and m["overlay"] for m in layout["marks"]):
        raise ValueError("No HarpScore Jianpu overlay in the exported layout")
    if output.exists() and any(output.iterdir()):
        raise ValueError("Choose a new or empty report directory")
    (output / "crops").mkdir(parents=True)
    report = {
        "schema": 1, "scoreSha256": layout["scoreSha256"], "layoutSha256": hashlib.sha256(raw).hexdigest(),
        "method": "MuseScore SVG ink intersection, cubic flattening 0.003 sp, scan step <= 0.01 sp",
        "svgSha256": layout["svgSha256"], "pages": len(paths), "coverage": [], "issues": [], "warnings": [],
    }
    for page, path in enumerate(paths, 1):
        data = path.read_bytes()
        if hashlib.sha256(data).hexdigest() != layout["svgSha256"][path.name]:
            raise ValueError(f"Page {page}: SVG hash does not match layout.json")
        issues, coverage = inspect_page(data, page, marks[page], layout, output, suggest, check_page)
        report["issues"].extend(issues)
        report["coverage"].append(coverage)
        if not coverage["overlayTextPaths"]:
            report["warnings"].append(f"Page {page}: no numbered text, check this page manually")
        if coverage["unmatchedTextPaths"]:
            report["warnings"].append(f"Page {page}: check unmatched numbered text paths manually")
        if coverage["unmatchedCurvePaths"]:
            report["warnings"].append(f"Page {page}: check unassigned slurs or ties manually")
        for field, name in (("unmatchedDynamicPaths", "dynamic"), ("unmatchedTupletPaths", "tuplet")):
            if coverage[field]:
                report["warnings"].append(f"Page {page}: check {coverage[field]} unassigned {name} paths manually")
    with (output / "report.json").open("x", encoding="utf-8") as out:
        json.dump(report, out, indent=2, ensure_ascii=False, allow_nan=False)
        out.write("\n")
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--score", type=Path, required=True, help="Saved numbered MSCZ or MSCX")
    parser.add_argument("--svg-dir", type=Path, required=True, help="Matching SVG pages and layout.json")
    parser.add_argument("--output", type=Path, required=True, help="New or empty report directory")
    args = parser.parse_args()
    try:
        report = analyze(args.score, args.svg_dir, args.output)
    except (OSError, ValueError, KeyError, TypeError, ET.ParseError, ArithmeticError) as exc:
        parser.error(str(exc))
    print(f"{report['pages']} pages, {len(report['issues'])} findings, "
          f"{len(report['warnings'])} warnings. Inspect {args.output / 'report.json'}")


if __name__ == "__main__":
    main()
