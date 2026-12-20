import QtQuick
import MuseScore 3.0
import FileIO 3.0

// Read-only companion to the SVG export. MuseScore writes paths without
// staff/measure IDs. Record the page-space anchors in the same invocation.
MuseScore {
    title: "HarpScore: Read Jianpu geometry"
    version: "1.0"
    requiresScore: true
    FileIO {
        id: geometry
        source: decodeURIComponent(Qt.resolvedUrl("layout.json").toString().replace(/^file:\/\//, ""))
    }

    onRun: {
        var sp = curScore.style.value("spatium");
        var data = {schema: 1, spatium: sp, pageWidth: curScore.style.value("pageWidth") * 1200 / sp,
                    pages: curScore.pages.length, marks: [], systems: [], measures: []};
        var parts = [], starts = {}, p, i, j, s;
        for (p = 0; p < curScore.parts.length; p++) {
            var part = curScore.parts[p];
            for (s = part.startTrack / 4; s < part.endTrack / 4; s++)
                parts[s] = String(part.longName || part.partName || "").replace(/<[^>]*>/g, "");
        }
        for (p = 0; p < data.pages; p++) {
            var systems = curScore.pages[p].systems;
            for (i = 0; i < systems.length; i++) {
                var first = systems[i].firstMeasure;
                if (first) starts[first.tick.ticks] = p + 1;
            }
        }

        function record(el, kind, staff, bar, tick, span, octave) {
            if (!el.visible || staff < 0 || !curScore.staves[staff].show) return;
            var b = el.bbox, pos = el.pagePos, x = pos.x + b.x, y = pos.y + b.y;
            if (!(b.width > 0 && b.height > 0)) return;
            var label = kind === "StaffText" || kind === "Dynamic";
            data.marks.push({page: bar.page, system: bar.system, staff: staff + 1,
                             part: parts[staff] || ("Staff " + (staff + 1)),
                             measure: bar.measure, tick: tick, kind: kind, isSpan: span, octave: !!octave,
                             text: label ? String(el.text || "").replace(/<[^>]*>/g, "") : "",
                             font: label ? String(el.fontFace || "") : "", size: label ? el.fontSize : 0,
                             overlay: String(el.color) === "#000001",
                             box: [x, y, x + b.width, y + b.height]});
        }

        var page = 0, number = 0, ties = [], tuplets = {};
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) {
            number++;
            if (starts[m.tick.ticks]) {
                page = starts[m.tick.ticks];
                data.systems.push({page: page, measure: number});
            }
            var bar = {measureId: String(m.eid), page: page, system: data.systems.length, measure: number, tick: m.tick.ticks,
                       left: m.pagePos.x, right: m.pagePos.x + m.bbox.width};
            data.measures.push(bar);
            for (var seg = m.firstSegment; seg; seg = seg.nextInMeasure) {
                if (seg.segmentType === Segment.ChordRest && bar.openingSpace === undefined)
                    bar.openingSpace = seg.leadingSpace;
                if (seg.segmentType === Segment.EndBarLine) bar.closingSpace = seg.leadingSpace;
                var ann = seg.annotations;
                for (j = 0; j < ann.length; j++) {
                    var el = ann[j], kind;
                    if (el.type === Element.STAFF_TEXT) kind = "StaffText";
                    else if (el.type === Element.DYNAMIC) kind = "Dynamic";
                    else continue;
                    record(el, kind, Math.floor(el.track / 4), bar, seg.tick, false);
                }
                if (seg.segmentType !== Segment.ChordRest) continue;
                for (var track = 0; track < curScore.ntracks; track++) {
                    var cr = seg.elementAt(track);
                    if (!cr || (cr.type !== Element.CHORD && cr.type !== Element.REST)) continue;
                    if (cr.tuplet && !tuplets[cr.tuplet.eid]) {
                        record(cr.tuplet, "Tuplet", Math.floor(track / 4), bar, seg.tick, false);
                        tuplets[cr.tuplet.eid] = true;
                    }
                    if (cr.type !== Element.CHORD) continue;
                    for (var n = 0; n < cr.notes.length; n++) {
                        var tie = cr.notes[n].tieForward;
                        if (tie && tie.visible) ties.push(tie);
                    }
                }
            }
        }

        function span(line, kind) {
            if (!line.visible) return;
            var tick = line.spannerTick.ticks, lo = 0, hi = data.measures.length;
            while (lo < hi) {
                var mid = Math.floor((hi + lo) / 2);
                if (data.measures[mid].tick <= tick) lo = mid + 1;
                else hi = mid;
            }
            var start = data.measures[lo - 1], segments = line.spannerSegments;
            if (!start || !start.system) return;
            for (var k = 0; k < segments.length; k++) {
                var row = data.systems[start.system - 1 + k];
                if (!row) break;
                var at = k === 0 ? start : data.measures[row.measure - 1];
                record(segments[k], kind, Math.floor(line.track / 4), at, tick, true,
                       kind === "TextLineSegment" && String(line.beginText).indexOf("⑧") >= 0);
            }
        }
        ties.forEach(function (tie) { span(tie, "TieSegment"); });
        var lines = curScore.spanners;
        for (i = 0; i < lines.length; i++) {
            var line = lines[i];
            if (line.type === Element.SLUR) span(line, "SlurSegment");
            else if (line.type === Element.TEXTLINE) span(line, "TextLineSegment");
            else if (line.type === Element.HAIRPIN) span(line, "HairpinSegment");
        }
        geometry.write(JSON.stringify(data));
    }
}
