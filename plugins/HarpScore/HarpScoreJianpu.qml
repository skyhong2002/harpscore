import QtQuick
import MuseScore 3.0
import FileIO 3.0
import "jianpu-core.js" as Core

// HarpScore: convert harmonica staves to numbered notation, or rebuild the
// overlay after editing notes. Native notes keep pitch, duration, ties and
// velocity for playback; everything visible is a fingerprinted overlay that
// this plugin can delete and regenerate at any time.
//
// Runs in the normal window (Plugins menu) or headless:
//   mscore in.mscz -o out.mscz --extension \
//     "musescore://extensions/v1/harpscore/harpscorejianpu.qml"
MuseScore {
    id: root
    title: "HarpScore Jianpu: Convert / Rebuild"
    version: "0.3.4"
    description: "Convert harmonica staves to fixed-C numbered notation (jianpu) or rebuild the overlay after edits. Other staves stay unchanged."
    categoryCode: "composing-arranging-tools"
    requiresScore: true
    thumbnailName: ""

    // Fingerprint colour: renders black, identifies HarpScore overlays.
    readonly property string overlayColor: "#000001"

    function localPath(url, windows) {
        // file:/// has an empty host. Keep both slashes in //server/share.
        var path = url.toString().replace(/^file:/, "");
        var file = decodeURIComponent(path.replace(/^\/\/\//, "/"));
        return windows ? file.replace(/^\/([A-Za-z]:)/, "$1") : file;
    }
    FileIO { id: reportFile; source: root.localPath(Qt.resolvedUrl("last-run.json"), Qt.platform.os === "windows") }
    FileIO { id: requestFile; source: root.localPath(Qt.resolvedUrl("last-layout.txt"), Qt.platform.os === "windows") }
    // Layout values only, for reopening the dialog after a review. No score or part names.
    // write() reports a read-only or blocked file by returning false.
    function saveRequest(text) {
        try { return !!requestFile.write(text); } catch (e) { return false; }
    }
    function savedRequest() {
        try { return requestFile.exists() ? String(requestFile.read()).trim() : ""; } catch (e) { return ""; }
    }

    property var report: ({version: "0.3.4", staves: [], warnings: [], errors: []})
    property var profile: Core.DEFAULT_PROFILE
    property bool printLayout: false
    property bool layoutDialog: false
    property bool spacingOnly: false
    property bool curvesOnly: false
    property bool partSpacingOnly: false
    property bool chordTypographyOnly: false
    property bool octaveDotsOnly: false

    function warn(msg) { report.warnings.push(msg); console.log("HarpScore: " + msg); }

    function isOverlay(el) {
        return el && String(el.color) === overlayColor;
    }

    function isStaccatoText(el) {
        return el.type === Element.STAFF_TEXT && isOverlay(el)
                && plainText(el.text) === "x" && Math.abs(el.fontSize - 8) < 0.08;
    }

    function frac(ticks) { return fractionFromTicks(ticks); }

    function plainText(t) { return String(t || "").replace(/<[^>]*>/g, ""); }

    // ---------------------------------------------------------------- read

    function durationParts(nominal) {
        var bases = [3840, 1920, 960, 480, 240, 120, 60, 30];
        var names = ["breve", "whole", "half", "quarter", "eighth", "16th", "32nd", "64th"];
        for (var i = 0; i < bases.length; i++)
            for (var dots = 0; dots <= 3; dots++)
                if (Math.round(bases[i] * (2 - Math.pow(0.5, dots))) === nominal)
                    return {type: names[i], dots: dots};
        return {type: "unknown", dots: 0};
    }

    // Running dynamic per staff, for notes whose velocity is an offset.
    property var currentDynamic: 80

    function effectiveVelocity(n) {
        if (n.veloType == NoteValueType.USER_VAL) return n.userVelocity > 0 ? n.userVelocity : null;
        if (!n.userVelocity) return null;  // plain dynamic: no explicit strength
        return Math.round(currentDynamic * (1 + n.userVelocity / 100));
    }

    function hasAccent(chord) {
        var arts = chord.articulations;
        for (var i = 0; i < arts.length; i++)
            if (/accent|marcato/i.test(arts[i].subtypeName())) return true;
        return false;
    }

    function noteData(notes, offset) {
        var out = [];
        for (var i = 0; i < notes.length; i++)
            // tpc1 is the concert spelling; tpc follows the Concert Pitch
            // toggle and would misname transposing parts.
            out.push({pitch: notes[i].pitch + offset, tpc: notes[i].tpc1, tieIn: !!notes[i].tieBack});
        return out;
    }

    function readEvent(staff, seg, mTick, el) {
        var nominal = el.duration.ticks;
        var parts = durationParts(nominal);
        var ev = {tick: seg.tick - mTick, dur: el.globalDuration.ticks, nominal: nominal,
                  type: parts.type, dots: parts.dots, rest: el.type === Element.REST,
                  tuplet: !!el.tuplet, notes: [], tieIn: false, tieOut: false, velocity: null,
                  accent: false, graces: []};
        if (el.type === Element.CHORD) {
            var offset = staff.pitchOffset(frac(seg.tick)); // active ottavas
            ev.notes = noteData(el.notes, offset);
            for (var i = 0; i < el.notes.length; i++) {
                var n = el.notes[i];
                if (n.tieBack) ev.tieIn = true;
                if (n.tieForward) ev.tieOut = true;
                var vel = effectiveVelocity(n);
                if (vel !== null) ev.velocity = Math.max(ev.velocity || 0, vel);
            }
            ev.accent = hasAccent(el);
            var graces = el.graceNotesBefore || [];
            for (var g = 0; g < graces.length; g++) ev.graces.push({notes: noteData(graces[g].notes, offset)});
        }
        return ev;
    }

    // Events of every voice. Voice 1 drives chord parts (the other voices
    // are reeds of the same attack); melody and bass parts number all voices.
    function readMeasure(staff, staffIdx, measure, role) {
        var mTick = measure.tick.ticks;
        var sig = measure.timesigNominal;
        var m = {tick: mTick, len: measure.ticks.ticks, num: sig.numerator, den: sig.denominator,
                 events: [], voices: [[], [], [], []]};
        var track = staffIdx * 4;
        for (var seg = measure.firstSegment; seg; seg = seg.nextInMeasure) {
            if (seg.segmentType !== Segment.ChordRest) continue;
            var ann = seg.annotations;
            for (var a = 0; a < ann.length; a++)
                if (ann[a].type === Element.DYNAMIC && Math.floor(ann[a].track / 4) === staffIdx && ann[a].velocity > 0)
                    currentDynamic = ann[a].velocity;
            for (var v = 0; v < (role === "chord" ? 1 : 4); v++) {
                var el = seg.elementAt(track + v);
                if (!el || (el.type !== Element.CHORD && el.type !== Element.REST)) continue;
                if (v > 0 && el.type === Element.REST && isOverlay(el)) continue;  // our anchors
                m.voices[v].push(readEvent(staff, seg, mTick, el));
            }
        }
        m.events = m.voices[0];
        return m;
    }

    // --------------------------------------------------------------- clear

    function clearOverlays(staffIdx) {
        var removed = 0, first = staffIdx * 4, last = first + 3;
        var doomed = [];
        for (var seg = curScore.firstSegment(); seg; seg = seg.next) {
            var ann = seg.annotations;
            for (var i = 0; i < ann.length; i++)
                if (ann[i].track >= first && ann[i].track <= last && (isOverlay(ann[i]) ||
                        (ann[i].type === Element.STAFF_TEXT && String(ann[i].color) === Core.PITCH_LABEL_COLOR)))
                    doomed.push(ann[i]);
            if (seg.segmentType === Segment.ChordRest)
                for (var v = 1; v < 4; v++) {
                    var r = seg.elementAt(first + v);
                    if (r && r.type === Element.REST && isOverlay(r)) doomed.push(r);
                }
        }
        var sp = curScore.spanners;
        for (var j = 0; j < sp.length; j++)
            if (sp[j].type === Element.TEXTLINE && sp[j].track >= first && sp[j].track <= last
                    && String(sp[j].lineColor) === overlayColor) doomed.push(sp[j]);
        for (var k = 0; k < doomed.length; k++) {
            if (String(doomed[k].color) !== Core.PITCH_LABEL_COLOR) removed++;
            removeElement(doomed[k]);
        }
        return removed;
    }

    // -------------------------------------------------------------- anchors

    // A segment at exactly `tick` for this staff. In order:
    //  1. this staff's own voice-1 chord/rest;
    //  2. any other staff's chord/rest at that tick: segments are shared by
    //     the whole score, so the text can attach there for this staff;
    //  3. an invisible HarpScore rest in a voice this staff leaves empty.
    function cursorAt(cursor, staffIdx, tick) {
        cursor.staffIdx = staffIdx;
        cursor.voice = 0;
        cursor.rewindToTick(tick);
        if (cursor.segment && cursor.tick === tick) return true;
        for (var s = 0; s < curScore.nstaves; s++) {
            for (var v = 0; v < 4; v++) {
                cursor.staffIdx = s;
                cursor.voice = v;
                cursor.rewindToTick(tick);
                if (cursor.segment && cursor.tick === tick && cursor.element) {
                    cursor.staffIdx = staffIdx;  // keeps the segment
                    cursor.voice = 0;
                    return true;
                }
            }
        }
        cursor.staffIdx = staffIdx;
        return ensureAnchor(cursor, staffIdx, tick);
    }

    // Per staff: the voice used for anchor rests, or -1 if every voice holds
    // the user's music (never overwrite it).
    property var anchorVoiceFor: ({})
    property var fermataBars: ({})

    function freeAnchorVoice(staffIdx) {
        for (var v = 3; v >= 1; v--) {
            var track = staffIdx * 4 + v, free = true;
            for (var seg = curScore.firstSegment(); seg && free; seg = seg.next) {
                if (seg.segmentType !== Segment.ChordRest) continue;
                var el = seg.elementAt(track);
                if (el && !(el.type === Element.REST && isOverlay(el))) free = false;
            }
            if (free) return v;
        }
        return -1;
    }

    function anchorElementCovering(staffIdx, voice, tick) {
        var track = staffIdx * 4 + voice;
        var m = curScore.tick2measure(frac(tick));
        for (var seg = m.firstSegment; seg && seg.tick <= tick; seg = seg.nextInMeasure) {
            if (seg.segmentType !== Segment.ChordRest) continue;
            var el = seg.elementAt(track);
            if (el && tick < seg.tick + el.globalDuration.ticks) return {seg: seg, el: el};
        }
        return null;
    }

    function largestPowerTicks(ticks) {
        var p = 1920;
        while (p > ticks && p > 30) p /= 2;
        return p;
    }

    function ensureAnchor(cursor, staffIdx, tick) {
        var voice = anchorVoiceFor[staffIdx];
        var m = curScore.tick2measure(frac(tick));
        // Irregular bars (actual length != time signature): adding rests can
        // make MuseScore re-fit the bar, which would change playback.
        if (voice < 0 || m.ticks.ticks !== durationOfSig(m) || hasFermata(m)) return false;
        for (var guard = 0; guard < 16; guard++) {
            cursor.staffIdx = staffIdx;
            cursor.voice = voice;
            cursor.rewindToTick(tick);
            if (cursor.segment && cursor.tick === tick && cursor.element) return true;
            var hit = anchorElementCovering(staffIdx, voice, tick);
            if (hit) {
                cursor.rewindToTick(hit.seg.tick);
                if (cursor.tick !== hit.seg.tick) break;
                cursor.setDuration(largestPowerTicks(tick - hit.seg.tick), 1920);
                cursor.addRest();
            } else {
                // Empty voice here: start at the bar so MuseScore fills it.
                cursor.voice = 0;
                cursor.rewindToTick(m.tick.ticks);
                if (cursor.tick !== m.tick.ticks) break;
                cursor.voice = voice;
                cursor.setDuration(largestPowerTicks(Math.max(30, tick - m.tick.ticks || m.ticks.ticks)), 1920);
                cursor.addRest();
            }
            markAnchorRests(staffIdx, voice, m);
        }
        return false;
    }

    function hasFermata(measure) {
        var tick = measure.tick.ticks;
        if (fermataBars[tick] !== undefined) return fermataBars[tick];
        // MuseScore restores the tempo at the next active segment after a
        // fermata. A generated rest and its visible text can end that pause
        // early, including when the fermata is on a different staff.
        for (var seg = measure.firstSegment; seg; seg = seg.nextInMeasure) {
            var annotations = seg.annotations;
            for (var i = 0; i < annotations.length; i++) {
                if (annotations[i].type === Element.FERMATA) {
                    fermataBars[tick] = true;
                    return true;
                }
            }
        }
        fermataBars[tick] = false;
        return false;
    }

    // No segment and no safe anchor rest at `tick` (irregular bar, every
    // voice in use, a value that cannot be split): attach to the bar's last
    // chord/rest before it and place by time after layout (placeFloating).
    // The music is not touched.
    property var floatingTexts: []

    function floatAnchor(cursor, staffIdx, tick) {
        var m = curScore.tick2measure(frac(tick)), prev = null, next = null;
        for (var seg = m.firstSegment; seg; seg = seg.nextInMeasure) {
            if (seg.segmentType !== Segment.ChordRest) continue;
            if (seg.tick <= tick) prev = seg; else if (!next) next = seg;
        }
        if (!prev || !cursorAt(cursor, staffIdx, prev.tick)) return null;
        return {tick: tick, prev: cursor.segment, prevTick: prev.tick, next: next, measure: m,
                nextTick: next ? next.tick : m.tick.ticks + m.ticks.ticks};
    }

    // Page x of a floating mark's time between its two neighbours.
    function floatDx(f) {
        var px = f.prev.pagePos.x;
        var nx = f.next ? f.next.pagePos.x : f.measure.pagePos.x + f.measure.bbox.width;
        var span = f.nextTick - f.prevTick;
        return span > 0 ? (nx - px) * (f.tick - f.prevTick) / span : 0;
    }

    function placeFloating() {
        if (!floatingTexts.length) return;
        for (var pass = 0; pass < 2; pass++) {
            floatingTexts.forEach(function (f) { f.el.offset = Qt.point(f.x + floatDx(f), f.el.offset.y); });
            curScore.doLayout(frac(0), frac(-1));
        }
    }

    function durationOfSig(measure) {
        var sig = measure.timesigNominal;
        return Math.round(1920 * sig.numerator / sig.denominator);
    }

    function markAnchorRests(staffIdx, voice, measure) {
        var track = staffIdx * 4 + voice;
        for (var seg = measure.firstSegment; seg; seg = seg.nextInMeasure) {
            if (seg.segmentType !== Segment.ChordRest) continue;
            var r = seg.elementAt(track);
            if (r && r.type === Element.REST && !isOverlay(r)) {
                r.color = overlayColor;
                r.visible = false;
            }
        }
    }

    // --------------------------------------------------------------- write

    function addText(cursor, item) {
        var t = newElement(Element.STAFF_TEXT);
        t.text = item.text;
        cursor.add(t);
        t.fontFace = item.family;
        t.fontSize = item.size;
        t.sizeSpatiumDependent = false;
        t.fontStyle = item.bold ? 1 : 0;
        t.align = Align.HCENTER | (item.baseline ? Align.BASELINE : Align.VCENTER);
        t.autoplace = false;
        t.placement = Placement.ABOVE;
        t.offset = Qt.point(item.x, item.y);
        t.color = overlayColor;
        if (item.kind === "chordName" && /[♯♭]/.test(item.text))
            t.text = Core.chordSymbolMarkup(item.text);
        return t;
    }

    function addLine(cursor, staffIdx, startTick, length, y, kind) {
        var fl = null;
        if (!cursorAt(cursor, staffIdx, startTick)) {
            fl = floatAnchor(cursor, staffIdx, startTick);
            if (!fl) { warn("staff " + (staffIdx + 1) + ": no position for a " + (kind || "underline") + " at tick " + startTick + ", skipped"); return null; }
        }
        // Exact rational positions: inside tuplets a segment's integer tick
        // is rounded, and a spanner anchored off its segment corrupts the bar
        // ("incomplete measure"). Start and end come from real segments.
        var start = cursor.segment.fraction;
        var endTick = startTick + Math.max(1, length);
        var end = exactPosition(staffIdx, endTick) || fractionFromTicks(endTick);
        // A segment anchor at the score end adds a MIDI tempo reset to
        // a final fermata in Studio 4.7. Use a measure anchor in that case
        // and align the visible range to the actual dyad after layout.
        var last = curScore.lastMeasure, byBar = null;
        if (kind === "octave" && last && endTick === last.tick.ticks + last.ticks.ticks && hasFermata(last)) {
            var finalEvent = null;
            for (var seg = last.firstSegment; seg; seg = seg.nextInMeasure)
                if (seg.segmentType === Segment.ChordRest) finalEvent = seg;
            if (finalEvent && Array.prototype.some.call(finalEvent.annotations, function (a) {
                return a.type === Element.FERMATA;
            })) byBar = cursor.segment;
        }
        var len = fracSub(end, start);
        if (len.n <= 0) len = {n: 1, d: 1920};
        var tl = newElement(Element.TEXTLINE);
        tl.spannerTick = fraction(start.numerator, start.denominator);
        tl.spannerTicks = fraction(len.n, len.d);
        if (byBar) tl.anchor = 1; // Spanner::Anchor::MEASURE in Studio 4.7
        cursor.add(tl);
        tl.lineWidth = 0.11;
        tl.lineColor = overlayColor;
        tl.autoplace = false;
        if (kind === "octave") {
            // J20: "⑧" with a dashed line and an end hook over the range.
            tl.beginText = "⑧";
            tl.lineStyle = LineType.DASHED;
            tl.endHookType = HookType.HOOK_90;
            tl.endHookHeight = 0.6;
            tl.lineWidth = 0.08;
        }
        tl.offset = Qt.point(0.6, y);
        createdLines.push({line: tl, y: y, staffIdx: staffIdx, kind: kind || "underline", float: fl,
                           startTick: startTick, endTick: endTick, byBar: byBar});
        return tl;
    }

    function gcd(a, b) { a = Math.abs(a); b = Math.abs(b); while (b) { var t = b; b = a % b; a = t; } return a || 1; }

    function fracSub(a, b) {
        var n = a.numerator * b.denominator - b.numerator * a.denominator, d = a.denominator * b.denominator;
        var g = gcd(n, d);
        return {n: n / g, d: d / g};
    }

    // The exact Fraction of a chord/rest segment at this integer tick, from
    // this staff or any other; null if none (the position is not a note).
    function exactPosition(staffIdx, tick) {
        // At or past the score's end there is no segment; MuseScore 4.7's
        // Cursor.rewindToTick dereferences a null segment there and crashes.
        var last = curScore.lastMeasure;
        if (last && tick >= last.tick.ticks + last.ticks.ticks) return null;
        var c = curScore.newCursor();
        for (var s = 0; s < curScore.nstaves; s++) {
            var st = (staffIdx + s) % curScore.nstaves;
            for (var v = 0; v < 4; v++) {
                c.staffIdx = st; c.voice = v;
                c.rewindToTick(tick);
                if (c.segment && c.tick === tick && c.element) return c.segment.fraction;
            }
        }
        return null;
    }

    property var createdLines: []
    property var createdTies: []
    property var numberedChords: []

    function digitRef(segment, staffIdx) {
        var ann = segment.annotations, first = staffIdx * 4;
        for (var a = 0; a < ann.length; a++)
            if (ann[a].type === Element.STAFF_TEXT && isOverlay(ann[a]) && ann[a].track >= first
                    && ann[a].track < first + 4 && /^[0-7xX–]$/.test(plainText(ann[a].text)))
                return ann[a];
        return null;
    }

    // Line segments exist only after layout. Underlines never cross a beat,
    // so each has one segment; ⑧ lines may span bars and systems.
    //
    // Target height: setting an offset through the API marks it "changed",
    // and the next layout rebases it (even flipping placement) from a
    // different base. So measure the real position against the digits and
    // correct it, then check the residual.
    // Kinds that occupy horizontal space in a row and must not touch (J03):
    // digits, rests, x/X, dashes, dots, accidentals; chord names in their lane.
    readonly property var spacedKinds: ({digit: true, rest: true, rhythm: true, dash: true, durationDot: true,
                                          accidental: true, grace: true, graceAccidental: true, chordName: true})
    property var createdTexts: []
    // Every overlay text and its staff/measure, for the dynamics lane.
    property var inkTexts: []
    // Chord-name baseline under x/X: 3.1 in the compact quartet-and-larger
    // spacing (layouts/summer Quartet/Quintet numbered), 4.4 otherwise.
    property real chordNameY: 4.4
    property var numberedDynamics: []
    property var timeSigTexts: []
    property var numberedStaffSet: ({})

    property var irregularBars: ({})
    // The planner emits each accidental immediately before its own digit.
    // Keep that association even for stacked notes and multiple voices.
    property var accidentalPairs: []
    function separateAccidentals() {
        if (!accidentalPairs.length) return;
        curScore.doLayout(frac(0), frac(-1));
        var moved = 0;
        accidentalPairs.forEach(function (p) {
            var dx = Core.accidentalShift(inkBox(p.mark), inkBox(p.digit), p.label);
            if (dx < 0.005) return;
            p.mark.offset = Qt.point(p.mark.offset.x - dx, p.mark.offset.y);
            moved++;
        });
        report.accidentalsChecked = accidentalPairs.length;
        report.accidentalsSeparated = moved;
    }

    // J01a. Grace digits and their accidentals share the main segment.
    // The normal spacing pass can widen that column but cannot separate
    // its members. Measure the actual 7 pt digits before allocating bars.
    function separateGraces() {
        var groups = {}, moved = 0;
        inkTexts.forEach(function (c) {
            if (c.kind !== "grace" || c.tick !== c.el.parent.tick || Math.abs(c.el.fontSize - 7) > 0.08) return;
            groups[c.key + ":" + c.tick] = {edge: Infinity, notes: []};
        });
        var keys = Object.keys(groups);
        if (!keys.length) return;
        curScore.doLayout(frac(0), frac(-1));
        inkTexts.forEach(function (c) {
            var g = groups[c.key + ":" + c.tick];
            if (!g) return;
            if (c.kind === "graceAccidental") g.pending = c.el;
            else if (c.kind === "grace") {
                g.notes.push(g.pending ? [g.pending, c.el] : [c.el]);
                g.pending = null;
            } else if (c.kind === "graceOctaveDot" && g.notes.length)
                g.notes[g.notes.length - 1].push(c.el);
            else if (c.kind === "digit" || c.kind === "accidental" || c.kind === "rhythm")
                g.edge = Math.min(g.edge, inkBox(c.el).l);
        });
        keys.forEach(function (key) {
            var g = groups[key], edge = g.edge;
            if (!isFinite(edge)) return;
            for (var i = g.notes.length - 1; i >= 0; i--) {
                var note = g.notes[i], l = Infinity, r = -Infinity;
                note.forEach(function (el) {
                    var b = inkBox(el);
                    l = Math.min(l, b.l);
                    r = Math.max(r, b.r);
                });
                var dx = Math.min(0, edge - 0.18 - r);
                edge = l + dx;
                if (dx > -0.005) continue;
                note.forEach(function (el) { el.offset = Qt.point(el.offset.x + dx, el.offset.y); });
                moved++;
            }
        });
        if (moved) curScore.doLayout(frac(0), frac(-1));
        report.gracesSeparated = moved;
    }

    function measureWidthDemands() {
        var columns = {}, numbered = {}, overlay = [];
        function add(el, seg) {
            if (!el || !el.visible) return;
            var box = inkBox(el);
            if (!(box.r > box.l)) return;
            var barTick = seg.parent.tick.ticks;
            var bar = columns[barTick] || (columns[barTick] = {});
            var column = bar[seg.tick] || (bar[seg.tick] = {l: box.l, r: box.r});
            column.l = Math.min(column.l, box.l);
            column.r = Math.max(column.r, box.r);
        }
        for (var seg = curScore.firstSegment(); seg; seg = seg.next) {
            for (var i = 0; i < seg.annotations.length; i++) {
                var label = seg.annotations[i];
                if (label.type !== Element.STAFF_TEXT || !isOverlay(label) || !label.visible) continue;
                numbered[Math.floor(label.track / 4)] = true;
                if (!/^\d+\/\d+/.test(plainText(label.text))) overlay.push({el: label, seg: seg});
            }
        }
        if (!overlay.length) return null;
        overlay.forEach(function (item) { add(item.el, item.seg); });
        var nativeTracks = [];
        for (var staff = 0; staff < curScore.nstaves; staff++) {
            if (numbered[staff] || !curScore.staves[staff].show) continue;
            for (var voice = 0; voice < 4; voice++) nativeTracks.push(staff * 4 + voice);
        }
        if (nativeTracks.length) {
            for (var seg = curScore.firstSegment(); seg; seg = seg.next) {
                if (seg.segmentType !== Segment.ChordRest) continue;
                nativeTracks.forEach(function (track) {
                    var item = seg.elementAt(track);
                    if (!item || !item.visible) return;
                    if (item.type === Element.REST) add(item, seg);
                    if (item.type !== Element.CHORD) return;
                    for (var n = 0; n < item.notes.length; n++) {
                        add(item.notes[n], seg);
                        add(item.notes[n].accidental, seg);
                    }
                });
                for (var i = 0; i < seg.annotations.length; i++) {
                    var mark = seg.annotations[i];
                    if (mark.type === Element.HARMONY && !numbered[Math.floor(mark.track / 4)]) add(mark, seg);
                }
            }
        }
        // Leave breathing room at the start of each group of short notes.
        // Count coincident underlines (including stacked levels) just once.
        var groups = {};
        if (printLayout) {
            var lines = curScore.spanners;
            for (var j = 0; j < lines.length; j++) {
                var line = lines[j];
                if (line.type === Element.TEXTLINE && String(line.lineColor) === overlayColor
                        && !line.beginText) groups[line.spannerTick.ticks] = true;
            }
        }
        var demands = {};
        Object.keys(columns).forEach(function (tick) {
            var bar = columns[tick];
            // Reserve both barline margins, plus a gap for every column.
            demands[tick] = Object.keys(bar).reduce(function (width, at) {
                return width + bar[at].r - bar[at].l + 0.65 + (groups[at] ? 0.85 : 0);
            }, 4);
        });
        return demands;
    }

    function systemKey(system) {
        var first = system.firstMeasure, last = system.lastMeasure;
        return first && last ? first.tick.ticks + ":" + last.tick.ticks : "";
    }
    function systemKeys() { return Array.prototype.map.call(curScore.systems, systemKey); }

    // Restore the pre-allocation width before measuring natural line breaks.
    function restoreMeasureWidths() {
        var prior = curScore.metaTag("jianpuAutoStretch"), saved = {};
        try { saved = JSON.parse(prior || "{}") || {}; } catch (e) {}
        // hideNative resets the opening column. Remove only the matching
        // automatic compensation at the other end before measuring again.
        var margins = {}, marginTag = "jianpuBarlineSpacing";
        if (!spacingOnly && curScore.metaTag(marginTag)) {
            try { margins = JSON.parse(curScore.metaTag(marginTag)) || {}; } catch (e) {}
            curScore.setMetaTag(marginTag, "");
        }
        // The inspector's extra margins follow the measure across insertions.
        // Remove their tick-only compatibility entries before looking them up.
        var byId = {}, clearanceTag = "jianpuClearanceMargins";
        if (!spacingOnly && curScore.metaTag(clearanceTag)) {
            try { byId = JSON.parse(curScore.metaTag(clearanceTag)) || {}; } catch (e) {}
            curScore.setMetaTag(clearanceTag, "");
            Object.keys(byId).forEach(function (id) {
                var record = byId[id];
                // An older plugin can rewrite only the tick-based table.
                // In that case its newer record supersedes the stale ID.
                if (record && margins[record.tick] === record.end) delete margins[record.tick];
                else delete byId[id];
            });
        }
        for (var bar = curScore.firstMeasure; bar; bar = bar.nextMeasure) {
            var old = saved[bar.tick.ticks];
            if (old && Math.abs(bar.userStretch - old[1]) < 0.00005) bar.userStretch = old[0];
            var record = byId[String(bar.eid)];
            var amount = record ? record.end : margins[bar.tick.ticks];
            if (typeof amount !== "number" || !isFinite(amount)) continue;
            for (var seg = bar.firstSegment; seg; seg = seg.nextInMeasure) {
                if (seg.segmentType === Segment.EndBarLine && Math.abs(seg.leadingSpace - amount) < 0.00005)
                    seg.leadingSpace = 0;
            }
        }
    }

    // J03a: parts that share a tick also share its horizontal column.
    function balanceMeasureWidths() {
        var tag = "jianpuAutoStretch", prior = curScore.metaTag(tag);
        if (spacingOnly) restoreMeasureWidths();
        curScore.doLayout(frac(0), frac(-1));

        var demands = measureWidthDemands();
        if (!demands) {
            report.measureWidthsAdjusted = 0;
            return;
        }

        var original = systemKeys(), changed = [];
        for (var i = 0; i < curScore.systems.length; i++) {
            var system = curScore.systems[i];
            var end = system.lastMeasure;
            if (!end) continue;
            var bars = [];
            for (var m = system.firstMeasure; m && m.tick.ticks <= end.tick.ticks; m = m.nextMeasure)
                bars.push(m);
            // The generated multimeasure-rest box has no numbered columns.
            if (bars.some(function (m) { return m.isMMRestStart || !!m.mmRest; })) continue;
            var specs = bars.map(function (m) {
                return {ink: demands[m.tick.ticks], width: m.bbox.width, stretch: m.userStretch};
            });
            var stretches = Core.measureStretchPlan(specs, printLayout), edits = [];
            bars.forEach(function (m, index) {
                var next = stretches[index], base = specs[index].stretch;
                if (!(Math.abs(next - base) > 0.00005)) return;
                m.userStretch = next;
                edits.push({measure: m, base: base, next: next});
            });
            if (edits.length) changed.push({key: original[i], edits: edits});
        }
        function restore(row) {
            row.edits.forEach(function (edit) { edit.measure.userStretch = edit.base; });
        }
        if (changed.length) {
            curScore.doLayout(frac(0), frac(-1));
            var keys = systemKeys();
            if (keys.join("|") !== original.join("|")) {
                changed = changed.filter(function (row) {
                    if (keys.indexOf(row.key) >= 0) return true;
                    restore(row);
                    return false;
                });
                curScore.doLayout(frac(0), frac(-1));
                if (systemKeys().join("|") !== original.join("|")) {
                    changed.forEach(restore);
                    changed = [];
                    curScore.doLayout(frac(0), frac(-1));
                }
            }
        }
        // Keep the original stretch so a rebuild does not compound the
        // allocation. Treat any subsequently changed stretch as the new base.
        var applied = {}, count = 0;
        changed.forEach(function (row) {
            row.edits.forEach(function (edit) {
                applied[edit.measure.tick.ticks] = [edit.base, edit.next];
                count++;
            });
        });
        if (count || prior) curScore.setMetaTag(tag, count ? JSON.stringify(applied) : "");
        report.measureWidthsAdjusted = count;
    }

    // J03b. Operate on shared segment positions, never individual overlay
    // offsets. Recheck line breaks after every pass and keep the last fit.
    function alignQuarterBeats() {
        if (Object.keys(numberedStaffSet).length !== curScore.nstaves) return;
        var tag = "jianpuAutoStretch", applied = {}, floated = {};
        try { applied = JSON.parse(curScore.metaTag(tag) || "{}") || {}; } catch (e) {}
        floatingTexts.forEach(function (f) { floated[f.measure.tick.ticks] = true; });
        var groups = [], bars = [], runs = 0;
        // Measure the normal digit axis once. It includes the current
        // typeface's side bearings and the score's spatium.
        var axis = profile.anchorX;
        for (var n = 0; n < inkTexts.length; n++) {
            var item = inkTexts[n];
            if (item.kind !== "digit" || item.el.fontSize !== 12) continue;
            var glyph = inkBox(item.el);
            axis = (glyph.l + glyph.r) / 2 - item.el.parent.pagePos.x;
            break;
        }
        function reduceStep(group, ratio) {
            group.bars.forEach(function (b) {
                b.m.userStretch = b.previous + ratio * (b.m.userStretch - b.previous);
                b.cols.forEach(function (seg, j) {
                    seg.leadingSpace = b.before[j] + ratio * (seg.leadingSpace - b.before[j]);
                });
            });
        }
        var original = systemKeys();
        for (var i = 0; i < curScore.systems.length; i++) {
            var system = curScore.systems[i], last = system.lastMeasure, byMeter = {}, total = 0;
            if (!last) continue;
            for (var m = system.firstMeasure; m && m.tick.ticks <= last.tick.ticks; m = m.nextMeasure) {
                total++;
                if (floated[m.tick.ticks] || m.mmRest || m.isMMRestStart || m.timesigNominal.denominator !== 4 ||
                        m.ticks.ticks !== m.timesigNominal.numerator * 480) continue;
                var cols = [], ticks = [];
                for (var seg = m.firstSegment; seg; seg = seg.nextInMeasure) {
                    if (seg.segmentType !== Segment.ChordRest) continue;
                    cols.push(seg);
                    ticks.push(seg.tick - m.tick.ticks);
                }
                var irregular = irregularBars[m.tick.ticks];
                if (irregular !== undefined && irregular < m.ticks.ticks - 480) continue;
                var bar = {m: m, cols: cols, stretch: m.userStretch};
                if (irregular === undefined && Core.quarterGrid(ticks, m.ticks.ticks, m.timesigNominal.denominator)) {
                    (byMeter[cols.length] = byMeter[cols.length] || []).push(bar);
                } else {
                    var run = Core.regularRun(ticks, m.ticks.ticks);
                    if (!run) continue;
                    groups.push({row: i, bars: [bar], run: run, meters: byMeter, beats: m.timesigNominal.numerator});
                    runs++;
                }
                bars.push(bar);
            }
            Object.keys(byMeter).forEach(function (key) {
                groups.push({row: i, bars: byMeter[key], uniform: byMeter[key].length === total});
            });
        }
        if (!bars.length) return;
        var rounds = 0, skipped = 0;
        for (var pass = 0; groups.length && pass < 14; pass++) {
            var worst = 0;
            groups.forEach(function (g) {
                var width = g.bars.reduce(function (v, b) { return v + b.m.bbox.width; }, 0) / g.bars.length;
                g.bars.forEach(function (b) {
                    var x = b.m.pagePos.x;
                    var gaps = b.cols.map(function (seg) {
                        var next = seg.pagePos.x + axis;
                        var gap = next - x;
                        x = next;
                        return gap;
                    });
                    gaps.push(b.m.pagePos.x + b.m.bbox.width - x);
                    b.before = b.cols.map(function (seg) { return seg.leadingSpace; });
                    b.previous = b.m.userStretch;
                    var peers = g.run && g.meters[g.beats];
                    var beat = peers && peers.length >= 2 ?
                        peers.reduce(function (sum, peer) { return sum + peer.m.bbox.width; }, 0) / peers.length / g.beats : 0;
                    var change = g.run ? {stretch: b.previous, leading: Core.runCorrection(gaps, g.run, beat)}
                                       : Core.quarterCorrection(gaps, width, b.previous, g.uniform);
                    if (!change) return;
                    b.m.userStretch = change.stretch;
                    b.cols.forEach(function (seg, j) {
                        worst = Math.max(worst, Math.abs(change.leading[j]));
                        seg.leadingSpace = Math.min(8, Math.max(-2.6, b.before[j] + change.leading[j]));
                    });
                });
            });
            curScore.doLayout(frac(0), frac(-1));
            var keys = systemKeys();
            // One automatic break can shift every later system. Only
            // reduce the step on either side of the first changed break.
            for (var retry = 0; retry < 4 && keys.join("|") !== original.join("|"); retry++) {
                var row = original.findIndex(function (key, index) { return key !== keys[index]; });
                groups = groups.filter(function (g) {
                    if (g.row !== row && g.row !== row + 1) return true;
                    reduceStep(g, retry < 2 ? 0.5 : 0);
                    if (retry < 2) return true;
                    if (!g.run) skipped += g.bars.length;
                    return false;
                });
                curScore.doLayout(frac(0), frac(-1));
                keys = systemKeys();
            }
            if (keys.join("|") !== original.join("|")) {
                groups.forEach(function (g) { reduceStep(g, 0); });
                skipped = bars.length - runs;
                curScore.doLayout(frac(0), frac(-1));
                break;
            }
            rounds++;
            if (worst < 0.015 && pass > 0) break;
        }
        bars.forEach(function (b) {
            var tick = b.m.tick.ticks;
            if (b.m.userStretch !== b.stretch)
                applied[tick] = [applied[tick] ? applied[tick][0] : b.stretch, b.m.userStretch];
        });
        curScore.setMetaTag(tag, JSON.stringify(applied));
        report.regularRuns = runs;
        report.quarterBars = bars.length - runs;
        report.quarterRounds = rounds;
        report.quarterBarsLimitedByBreaks = skipped;
    }

    // Native spacing follows durations, so dense runs (32nd/64th notes,
    // septuplets) put 12 pt digits on top of each other. After layout, find
    // neighbours in the same row whose ink overlaps or nearly touches and
    // add leading space to the later segment; repeat until clear.
    function spreadCrowdedText() {
        var gap = 0.35, added = 0, rounds = 0;
        for (var pass = 0; pass < 5; pass++) {
            curScore.doLayout(frac(0), frac(-1));
            // One box per segment and row: the digit with its accidental,
            // dots and dashes, so a sharp counts as part of its digit.
            var rows = {};
            createdTexts.forEach(function (c) {
                var t = c.text, b = t.bbox;
                var base = Math.round((t.pagePos.y - t.offset.y) * 2) / 2;
                var key = c.staffIdx + ":" + c.lane + ":" + base;
                var row = rows[key] = rows[key] || {};
                var id = c.seg.tick + "";
                var box = row[id] = row[id] || {left: 1e9, right: -1e9, seg: c.seg};
                box.left = Math.min(box.left, t.pagePos.x + b.x);
                box.right = Math.max(box.right, t.pagePos.x + b.x + b.width);
            });
            var need = {};
            accidentalPairs.forEach(function (pair) {
                var seg = pair.mark.parent;
                if (seg.tick !== seg.parent.tick.ticks) return;
                var shortfall = seg.parent.pagePos.x + 0.4 - inkBox(pair.mark).l;
                if (shortfall > 0.02 && (!need[seg.tick] || need[seg.tick].by < shortfall))
                    need[seg.tick] = {seg: seg, by: shortfall};
            });
            for (var k in rows) {
                var boxes = [];
                for (var id in rows[k]) boxes.push(rows[k][id]);
                // Rows at the same page height on other pages or systems
                // share this key: walk in time order and treat a jump back
                // to the left as the start of another system.
                boxes.sort(function (p, q) { return p.seg.tick - q.seg.tick; });
                for (var i = 1; i < boxes.length; i++) {
                    if (boxes[i].seg.pagePos.x < boxes[i - 1].seg.pagePos.x) continue;
                    var eighth = boxes[i].seg.tick - boxes[i - 1].seg.tick === Core.TICKS_PER_QUARTER / 2;
                    var overlap = boxes[i - 1].right + (eighth ? 0.54 : gap) - boxes[i].left;
                    if (overlap > 0.02) {
                        var tk = boxes[i].seg.tick;
                        if (!need[tk] || need[tk].by < overlap) need[tk] = {seg: boxes[i].seg, by: overlap};
                    }
                }
            }
            var keys = report.plannedEnds && systemKeys().join("|"), edits = Object.keys(need);
            if (!edits.length) break;
            for (var tk in need) {
                need[tk].base = need[tk].seg.leadingSpace;
                need[tk].seg.leadingSpace += Math.min(need[tk].by, 3);
            }
            if (keys) {
                curScore.doLayout(frac(0), frac(-1));
                if (systemKeys().join("|") !== keys) {
                    edits.forEach(function (t) { need[t].seg.leadingSpace = need[t].base; });
                    warn("crowding correction limited by requested system breaks");
                    break;
                }
            }
            added += edits.length;
            rounds++;
        }
        report.spacingAdjustments = added;
        report.spacingRounds = rounds;
    }

    // J03d. Transfer space between the opening column and end barline,
    // keeping the onset grid and the total allocation of each bar intact.
    function balanceBarlineMargins() {
        if (Object.keys(numberedStaffSet).length !== curScore.nstaves) return;
        var limits = {}, edits = [], original = systemKeys().join("|");
        createdTexts.forEach(function (c) {
            if (!c.text.visible) return;
            var tick = c.seg.parent.tick.ticks, box = inkBox(c.text);
            var row = limits[tick] || (limits[tick] = {l: Infinity, r: -Infinity});
            row.l = Math.min(row.l, box.l);
            row.r = Math.max(row.r, box.r);
        });
        floatingTexts.forEach(function (f) { delete limits[f.measure.tick.ticks]; });
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) {
            var edges = limits[m.tick.ticks];
            if (!edges || m.mmRest || m.isMMRestStart) continue;
            var start = null, end = null;
            for (var seg = m.firstSegment; seg; seg = seg.nextInMeasure) {
                if (seg.segmentType === Segment.ChordRest && !start) start = seg;
                if (seg.segmentType === Segment.EndBarLine) end = seg;
            }
            if (!start || !end || end.leadingSpace !== 0) continue;
            var right = m.pagePos.x + m.bbox.width - edges.r;
            var dx = Core.barlineShift(edges.l - m.pagePos.x, right);
            if (Math.abs(dx) < 0.02) continue;
            edits.push({tick: m.tick.ticks, start: start, end: end, base: start.leadingSpace,
                        clearance: Math.min(-dx, 0.55 - right)});
            start.leadingSpace += dx;
            end.leadingSpace = -dx;
        }
        if (!edits.length) return;
        curScore.doLayout(frac(0), frac(-1));
        if (systemKeys().join("|") !== original) {
            // Full centring can change a distant break. Retry only the
            // narrow right margins, at most halfway to the opposite margin.
            edits = edits.filter(function (e) {
                var spare = e.clearance > 0.02 ? e.clearance : 0;
                e.start.leadingSpace = e.base - spare;
                e.end.leadingSpace = spare;
                return spare > 0;
            });
            curScore.doLayout(frac(0), frac(-1));
            if (!edits.length) return;
            if (systemKeys().join("|") !== original) {
                edits.forEach(function (e) { e.start.leadingSpace = e.base; e.end.leadingSpace = 0; });
                curScore.doLayout(frac(0), frac(-1));
                return;
            }
        }
        var applied = {};
        edits.forEach(function (e) { applied[e.tick] = e.end.leadingSpace; });
        curScore.setMetaTag("jianpuBarlineSpacing", JSON.stringify(applied));
        report.barlinesBalanced = edits.length;
    }

    // Digit anchor height for each system a line crosses: this staff's
    // digits in the line's range, in time order; a jump back to the left is
    // the next system. Null where a system has no digit.
    function segmentBases(c, count) {
        var a = c.line.spannerTick.ticks, e = a + c.line.spannerTicks.ticks;
        var refs = inkTexts.filter(function (t) {
            if (t.kind !== "digit" && t.kind !== "rest" && t.kind !== "dash") return false;
            if (Number(t.key.split(":")[0]) !== c.staffIdx) return false;
            var tk = t.el.parent.tick;
            return tk >= a && tk < e;
        }).sort(function (p, q) { return p.el.parent.tick - q.el.parent.tick; });
        var bases = [], lastX = null, g = -1;
        refs.forEach(function (t) {
            var x = t.el.pagePos.x;
            if (lastX === null || x < lastX) { g++; if (g < count) bases[g] = t.el.pagePos.y - t.el.offset.y; }
            lastX = x;
        });
        for (var i = 0; i < count; i++) if (bases[i] === undefined) bases[i] = null;
        return bases;
    }

    // An isolated last bar keeps its natural width. A complete phrase
    // spanning several bars gets ordinary horizontal justification.
    function justifyLongEnding() {
        var systems = curScore.systems;
        for (var i = systems.length - 1; i >= 0; i--) {
            var first = systems[i].firstMeasure, last = systems[i].lastMeasure;
            if (!first || !last) continue;
            var count = 0;
            for (var bar = first; bar && bar.tick.ticks <= last.tick.ticks; bar = bar.nextMeasure)
                count++;
            if (count >= 4) {
                curScore.style.setValue("lastSystemFillLimit", 0.35);
                curScore.doLayout(frac(0), frac(-1));
            }
            return;
        }
    }

    function finishLines() {
        separateAccidentals();
        separateGraces();
        balanceMeasureWidths();
        justifyLongEnding();
        alignQuarterBeats();
        spreadCrowdedText();
        curScore.doLayout(frac(0), frac(-1));
        balanceBarlineMargins();
        placeFloating();
        var worst = 0, missing = 0, worstBy = {};
        // Correct twice (the first correction is rebased by the next
        // layout, most for ⑧ lines), then measure.
        for (var pass = 0; pass < 3; pass++) {
            createdLines.forEach(function (c) {
                var start = c.line.startElement;
                if (!start || !start.parent) return;
                var ref = digitRef(c.byBar || start.parent, c.staffIdx);
                if (!ref) { if (pass === 0) missing++; return; }
                var base = ref.pagePos.y - ref.offset.y;
                var segs = c.line.spannerSegments;
                if (!segs.length) return;
                // Measured on the first segment (same system as the digit);
                // later segments of a ⑧ line sit in other systems and get
                // the same correction relative to their own default place.
                var delta = (base + c.y) - segs[0].pagePos.y;
                // Later segments of a ⑧ line sit in other systems: each is
                // measured against its own system's digits when it has any.
                var bases = segs.length > 1 ? segmentBases(c, segs.length) : [base];
                if (pass < 2) {
                    for (var i = 0; i < segs.length; i++) {
                        var s = segs[i];
                        var di = i === 0 || bases[i] === null ? delta : (bases[i] + c.y) - s.pagePos.y;
                        // A line whose start had no segment begins at an
                        // earlier one; move its start to the right time and
                        // keep its end.
                        var fdx = i === 0 && c.float ? floatDx(c.float) : 0;
                        if (i === 0 && c.byBar) fdx += c.byBar.pagePos.x - c.byBar.parent.pagePos.x;
                        if (pass === 0) {
                            s.autoplace = false;
                            if (c.kind === "underline") s.userOff2 = Qt.point((i === segs.length - 1 ? 2.36 : 0) - fdx, 0);
                            else if (i === segs.length - 1) s.userOff2 = Qt.point(1.6 - fdx, 0);
                            else if (fdx) s.userOff2 = Qt.point(-fdx, 0);
                        }
                        if (c.byBar && i === segs.length - 1) {
                            var right = inkBox(curScore.lastMeasure).r - 0.5;
                            s.userOff2 = Qt.point(s.userOff2.x + right - inkBox(s).r, s.userOff2.y);
                        }
                        if (Math.abs(di) > 0.005 || pass === 0 || c.byBar)
                            s.offset = Qt.point((c.kind === "underline" ? 0.6 : 0) + fdx, s.offset.y + di);
                    }
                } else {
                    worst = Math.max(worst, Math.abs(delta));
                    worstBy[c.kind] = Math.max(worstBy[c.kind] || 0, Math.abs(delta));
                }
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        // Ties: shallow arcs just above the digits (J21), prototype end offsets.
        createdTies.forEach(function (tie) {
            var segs = tie.spannerSegments;
            for (var i = 0; i < segs.length; i++) {
                segs[i].autoplace = false;
                segs[i].slurUoff1 = Qt.point(0, -1.6);
                segs[i].slurUoff4 = Qt.point(0, -1.6);
            }
        });
        curScore.doLayout(frac(0), frac(-1));
        fitUnderlines();
        clearDigitUnderlines();
        separateOctaveDots(false);
        centreArticulations();
        clearTuplets();
        raiseOctaveLines();
        placeChordNames();
        placeDynamics();
        placeHairpins();
        placeTrills();
        placeTimeSignatures();
        raiseSystemMarks();
        separateNumberedStaves();
        clearNumberedCurves(true);
        report.lineResidual = worst;
        report.lineResidualByKind = worstBy;
        if (missing) warn(missing + " lines had no digit anchor and kept their default height");
        if (worst > 0.05) warn("line height residual " + worst.toFixed(3) + " sp");
    }

    // Dynamics hang just under their own staff's lowest ink at that spot
    // (digits, low octave dots, underlines), so they stay with their part
    // in the compact numbered spacing (J32, J32a). On a Chord staff they sit
    // beside the chord name instead, left of it, or right where the left
    // side is taken (J10, D130). Measured after layout; offsets get rebased.
    function inkBox(t) {
        var tb = t.bbox;
        return {l: t.pagePos.x + tb.x, r: t.pagePos.x + tb.x + tb.width,
                t: t.pagePos.y + tb.y, b: t.pagePos.y + tb.y + tb.height};
    }

    function numberedUnderlines(use) {
        var spans = curScore.spanners;
        for (var i = 0; i < spans.length; i++) {
            var line = spans[i], start = line.startElement;
            if (line.type !== Element.TEXTLINE || !line.visible || String(line.lineColor) !== overlayColor
                    || line.beginText || !start || !start.parent || !start.parent.parent) continue;
            var segments = line.spannerSegments;
            if (segments.length !== 1) continue;
            use(Math.floor(line.track / 4) + ":" + start.parent.parent.tick.ticks, segments[0]);
        }
    }

    // Adjacent levels move together. Lowering only the line that touches
    // a numeral could otherwise bring two rhythm lines together.
    function clearDigitUnderlines() {
        curScore.doLayout(frac(0), frac(-1));
        var digits = {}, byBar = {}, shifted = 0, gap = 0.17;
        for (var seg = curScore.firstSegment(); seg; seg = seg.next) {
            for (var i = 0; i < seg.annotations.length; i++) {
                var el = seg.annotations[i];
                if (el.type !== Element.STAFF_TEXT || !el.visible || !isOverlay(el)
                        || !/^[0-7]$/.test(plainText(el.text)) || Math.abs(el.fontSize - 7) < 0.08) continue;
                var key = Math.floor(el.track / 4) + ":" + seg.parent.tick.ticks;
                (digits[key] = digits[key] || []).push(inkBox(el));
            }
        }
        numberedUnderlines(function (key, segment) {
            if (!digits[key]) return;
            var box = inkBox(segment), deficit = 0;
            digits[key].forEach(function (digit) {
                if (digit.r <= box.l || digit.l >= box.r) return;
                if ((digit.t + digit.b) / 2 >= box.t) return;   // another voice below the line
                deficit = Math.max(deficit, digit.b + gap - box.t);
            });
            (byBar[key] = byBar[key] || []).push({el: segment, box: box, deficit: deficit, used: false});
        });
        Object.keys(byBar).forEach(function (key) {
            var lines = byBar[key];
            lines.forEach(function (first) {
                if (first.used) return;
                var cluster = [first], extra = first.deficit;
                first.used = true;
                for (var i = 0; i < cluster.length; i++) {
                    var a = cluster[i].box;
                    lines.forEach(function (line) {
                        var b = line.box;
                        if (line.used || a.r <= b.l || b.r <= a.l || Math.abs(a.t - b.t) > 1.2) return;
                        line.used = true;
                        cluster.push(line);
                        extra = Math.max(extra, line.deficit);
                    });
                }
                if (extra < 0.01) return;
                cluster.forEach(function (line) {
                    line.el.offset = Qt.point(line.el.offset.x, line.el.offset.y + extra);
                    shifted++;
                });
            });
        });
        if (shifted) curScore.doLayout(frac(0), frac(-1));
        report.rhythmLinesSeparated = shifted;
    }

    function separateOctaveDots(updateExistingMarks) {
        curScore.doLayout(frac(0), frac(-1));
        var underlines = {}, changed = 0, inspected = 0, centred = 0, adjustedRows = [];
        var gap = 0.24, dotGap = 0.16;
        numberedUnderlines(function (key, segment) {
            (underlines[key] = underlines[key] || []).push(inkBox(segment));
        });

        function move(el, x, y) {
            if (Math.abs(x) < 0.005 && Math.abs(y) < 0.005) return false;
            el.offset = Qt.point(el.offset.x + x, el.offset.y + y);
            return true;
        }
        function middle(b) { return (b.t + b.b) / 2; }
        function centre(b) { return (b.l + b.r) / 2; }
        function overlap(a, b) { return a.l < b.r && a.r > b.l; }
        function placeColumn(notes, dots, lines, accidentals) {
            notes.sort(function (a, b) { return middle(a.box) - middle(b.box); });
            // Keep the bottom digit aligned with its rhythm lines. Stack
            // the other digits and their pitch dots on that same ink axis.
            var axis = centre(notes[notes.length - 1].box);
            var gaps = notes.map(function () { return []; });
            gaps.push([]);
            dots.forEach(function (dot) {
                var i = 0;
                while (i < notes.length && middle(dot.box) > middle(notes[i].box)) i++;
                gaps[i].push(dot);
            });
            var shifts = notes.map(function () { return 0; });
            function height(list) {
                return list.reduce(function (sum, dot) { return sum + dot.box.b - dot.box.t; }, 0)
                        + Math.max(0, list.length - 1) * dotGap;
            }
            for (var i = 1; i < notes.length; i++) {
                if (!gaps[i].length) continue;
                var needed = height(gaps[i]) + 2 * gap - (notes[i].box.t - notes[i - 1].box.b);
                if (needed > 0.005)
                    for (var k = 0; k < i; k++) shifts[k] -= needed;
            }
            accidentals.forEach(function (mark) {
                var note = notes.findIndex(function (n) {
                    var scale = n.el.fontSize / 12;
                    return !n.grace && mark.offset.x < n.el.offset.x && mark.offset.x > n.el.offset.x - 2.5
                            && Math.abs(mark.offset.y - n.el.offset.y + 1.25 * scale) < 0.12;
                });
                if (note >= 0) move(mark, axis - centre(notes[note].box), shifts[note]);
            });
            notes.forEach(function (note, index) {
                var dx = axis - centre(note.box);
                move(note.el, dx, shifts[index]);
                if (Math.abs(dx) >= 0.005) centred++;
            });
            gaps.forEach(function (list, index) {
                if (!list.length) return;
                list.sort(function (a, b) { return middle(a.box) - middle(b.box); });
                var top;
                if (index === 0) {
                    top = notes[0].box.t + shifts[0] - gap - height(list);
                } else if (index === notes.length) {
                    var last = notes[index - 1];
                    var bottom = last.box.b;
                    if (!last.grace) lines.forEach(function (line) {
                        var x = centre(last.box);
                        if (line.l < x && line.r > x && line.t >= middle(last.box) && line.b < last.box.b + 2.5)
                            bottom = Math.max(bottom, line.b);
                    });
                    top = bottom + gap;
                } else {
                    var a = notes[index - 1].box.b + shifts[index - 1];
                    var b = notes[index].box.t + shifts[index];
                    top = (a + b - height(list)) / 2;
                }
                list.forEach(function (dot) {
                    if (move(dot.el, axis - centre(dot.box), top - dot.box.t)) changed++;
                    inspected++;
                    top += dot.box.b - dot.box.t + dotGap;
                });
            });
        }

        for (var seg = curScore.firstSegment(); seg; seg = seg.next) {
            var rows = {};
            for (var i = 0; i < seg.annotations.length; i++) {
                var el = seg.annotations[i];
                if (!el.visible) continue;
                var label = el.type === Element.STAFF_TEXT && isOverlay(el) ? plainText(el.text) : "";
                var isDigit = /^[1-7]$/.test(label);
                if (!isDigit && !/^[•♭♯♮𝄪𝄫]$/u.test(label) && el.type !== Element.DYNAMIC) continue;
                var staff = Math.floor(el.track / 4);
                var row = rows[staff] || (rows[staff] = {notes: [], dots: [], accidentals: [], marks: []});
                if (isDigit) row.notes.push({el: el, box: inkBox(el), label: label, grace: Math.abs(el.fontSize - 7) < 0.08});
                else if (label === "•") row.dots.push(el);
                else if (label && label !== "x") row.accidentals.push(el);
                else row.marks.push(el);
            }
            Object.keys(rows).forEach(function (staff) {
                var row = rows[staff];
                if (!row.notes.length) return;
                var columns = [];
                row.notes.forEach(function (note) {
                    var c = columns.find(function (column) {
                        // Each grace note is a separate attack, even if two
                        // narrow digits at one tick are less than 0.7 sp apart.
                        return !note.grace && !column.grace && Math.abs(column.x - centre(note.box)) < 0.7;
                    });
                    if (!c) {
                        c = {x: centre(note.box), grace: note.grace, notes: [], dots: []};
                        columns.push(c);
                    }
                    note.column = c;
                    c.notes.push(note);
                });
                row.dots.forEach(function (dot) {
                    var box = inkBox(dot), best = null, cost = Infinity;
                    row.notes.forEach(function (note) {
                        var scale = note.el.fontSize / 12;
                        if (Math.abs(dot.fontSize - (note.grace ? 3.5 : 5 * scale)) > 0.08) return;
                        var x = note.grace ? 0.25 : Core.OCTAVE_DOT_X[note.label] * scale;
                        var error = Math.abs(dot.offset.x - note.el.offset.x - x);
                        var distance = error * 4 + Math.abs(middle(box) - middle(note.box));
                        if (error < 0.65 && distance < cost) { cost = distance; best = note; }
                    });
                    if (best) best.column.dots.push({el: dot, box: box});
                });
                var key = staff + ":" + seg.parent.tick.ticks, before = changed;
                columns.forEach(function (c) {
                    if (c.dots.length || c.notes.length > 1)
                        placeColumn(c.notes, c.dots, underlines[key] || [], row.accidentals);
                });
                if (!updateExistingMarks || changed === before) return;
                adjustedRows.push(row);
            });
        }
        if (changed || centred) curScore.doLayout(frac(0), frac(-1));
        var movedMarks = 0;
        adjustedRows.forEach(function (row) {
            var dots = row.dots.map(inkBox);
            row.marks.forEach(function (mark) {
                var box = inkBox(mark), dy = 0;
                dots.forEach(function (dot) {
                    if (!overlap(box, dot) || box.t > dot.b + gap || box.b < dot.t - gap) return;
                    dy = Math.max(dy, dot.b + gap - box.t);
                });
                if (move(mark, 0, dy)) movedMarks++;
            });
        });
        if (movedMarks) curScore.doLayout(frac(0), frac(-1));
        report.octaveDotsChecked = inspected;
        report.octaveDotsMoved = changed;
        report.stackedDigitsCentred = centred;
    }

    function besideChordName(d, names, row) {
        var el = d.el, tick = el.parent.tick, b = inkBox(el);
        // Reconstruct the original anchor on pass two, even if we placed
        // this mark well to the left of its chord symbol on the first pass.
        var base = {l: b.l - el.offset.x, r: b.r - el.offset.x, t: b.t, b: b.b};
        var symbols = names.map(function (n) {
            var box = inkBox(n.el);
            box.tick = n.tick;
            return box;
        });
        var peers = row.peers.filter(function (p) { return p !== d; }).map(function (p) { return p.slot; });
        var target = Core.chordDynamicSlot(base, tick, symbols, inkBox(d.measure), row.ink, peers);
        if (!target) return false;
        target.tick = tick;
        d.slot = target;
        el.offset = Qt.point(el.offset.x + target.l - b.l, el.offset.y + target.t - b.t);
        return true;
    }

    // A changed offset in a numbered score is the user's correction.
    // MuseScore assigns IDs to imported XML only on first save. For that
    // one transition, accept an exact track/tick AND offset match.
    function chordDynamicKey(el) {
        return el.eid && el.eid !== "//////////P_//////////P" ? el.eid : el.track + ":" + el.parent.tick;
    }

    function manualChordDynamic(el, saved) {
        // Reset to automatic placement in Studio releases a previous manual lock.
        if (el.autoplace && !el.offset.x && !el.offset.y) return false;
        var old = saved[chordDynamicKey(el)] || saved[el.track + ":" + el.parent.tick];
        if (!old) return !el.autoplace;
        return !Array.isArray(old) || old.length !== 2 || el.autoplace || el.placement !== Placement.BELOW ||
                Math.abs(old[0] - el.offset.x) > 0.0001 || Math.abs(old[1] - el.offset.y) > 0.0001;
    }

    // Include overhanging symbols on either side, never a bar at the
    // same staff height on a different system or page.
    function chordRowInk(d, byKey) {
        var bar = inkBox(d.measure), ink = byKey[d.key];
        var prefix = Math.floor(d.el.track / 4) + ":";
        var prev = d.measure.prevMeasure, next = d.measure.nextMeasure;
        if (prev && Math.abs(inkBox(prev).r - bar.l) < 0.1)
            ink = ink.concat(byKey[prefix + prev.tick.ticks] || []);
        if (next && Math.abs(inkBox(next).l - bar.r) < 0.1)
            ink = ink.concat(byKey[prefix + next.tick.ticks] || []);
        return ink.filter(function (el) { return el.visible; }).map(inkBox);
    }

    function mezzoDynamic(el) {
        return String(el.text).indexOf("<sym>dynamicMezzo</sym>") >= 0 || /^(mf|mp)$/.test(plainText(el.text));
    }

    // Chord names start at a fixed baseline under x/X, which a sixteenth's
    // second underline (or a third) reaches. Measure each name against the
    // Chord row's own ink above it and lower it just enough to keep a small
    // gap (J10: close to x/X and the underlines, but clear of them).
    function placeChordNames() {
        var gap = 0.4, ink = {}, names = [], moved = 0;
        var mezzo = {};
        numberedDynamics.forEach(function (d) {
            if (d.chord && mezzoDynamic(d.el)) mezzo[d.key + ":" + d.el.parent.tick] = true;
        });
        inkTexts.forEach(function (c) {
            if (c.kind === "chordName") names.push(c);
            else (ink[c.key] = ink[c.key] || []).push(c.el);
        });
        createdLines.forEach(function (c) {
            var start = c.line.startElement;
            if (c.kind !== "underline" || !start || !start.parent) return;
            var key = c.staffIdx + ":" + start.parent.parent.tick.ticks;
            var segs = c.line.spannerSegments;
            for (var i = 0; i < segs.length; i++) (ink[key] = ink[key] || []).push(segs[i]);
        });
        if (!names.length) return;
        for (var pass = 0; pass < 2; pass++) {
            names.forEach(function (n) {
                var nb = inkBox(n.el), lowest = null;
                (ink[n.key] || []).forEach(function (t) {
                    if (!t.visible) return;
                    var ib = inkBox(t);
                    if (ib.l > nb.r + 0.1 || ib.r < nb.l - 0.1) return;
                    if (ib.b > nb.b || ib.b < nb.t - 4) return;   // below it, or another system
                    if (lowest === null || ib.b > lowest) lowest = ib.b;
                });
                if (lowest === null) return;
                var delta = lowest + (mezzo[n.key + ":" + n.el.parent.tick] ? 0.8 : gap) - nb.t;
                if (delta <= 0.01) return;
                n.el.offset = Qt.point(n.el.offset.x, n.el.offset.y + delta);
                if (pass === 0) moved++;
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        report.chordNamesLowered = moved;
    }

    function placeDynamics() {
        var gap = 0.3, byKey = {}, names = {}, placed = 0, alone = 0, beside = 0;
        inkTexts.forEach(function (c) {
            (byKey[c.key] = byKey[c.key] || []).push(c.el);
            if (c.kind === "chordName") (names[c.key] = names[c.key] || []).push(c);
        });
        createdLines.forEach(function (c) {
            var start = c.line.startElement;
            if (c.kind !== "underline" || !start || !start.parent) return;
            var key = c.staffIdx + ":" + start.parent.parent.tick.ticks;
            var segs = c.line.spannerSegments;
            for (var i = 0; i < segs.length; i++) (byKey[key] = byKey[key] || []).push(segs[i]);
        });
        for (var pass = 0; pass < 2; pass++) {
            var rows = {};
            numberedDynamics.forEach(function (d) {
                if (!d.chord || !names[d.key] || !d.el.visible) return;
                if (!rows[d.key]) rows[d.key] = {ink: chordRowInk(d, byKey), peers: []};
                d.order = rows[d.key].peers.length;
                rows[d.key].peers.push(d);
                d.slot = inkBox(d.el);
                d.slot.tick = d.el.parent.tick;
                if (!d.manual) {
                    d.slot.l -= d.el.offset.x;
                    d.slot.r -= d.el.offset.x;
                }
            });
            numberedDynamics.forEach(function (d) {
                if (d.manual || !d.el.visible) return;
                var row = rows[d.key];
                if (row) {
                    if (besideChordName(d, names[d.key], row)) {
                        if (pass === 1) beside++;
                        return;
                    }
                    // Keep the usual below-ink fallback at the original
                    // onset. Both sides may be full in a dense bar.
                    if (pass === 1) warn("Chord dynamic on staff " + (Math.floor(d.el.track / 4) + 1)
                                         + " at tick " + d.el.parent.tick + ": check clearance below symbols");
                }
                var el = d.el, b = el.bbox;
                var x = el.pagePos.x + b.x, dx = Math.max(row ? -el.offset.x : 0, d.measure.pagePos.x + 0.6 - x);
                var left = x + dx - 0.3, right = x + dx + b.width + 0.3;
                var lowest = null;
                (byKey[d.key] || []).forEach(function (t) {
                    var tb = t.bbox, tl = t.pagePos.x + tb.x;
                    var sameBeat = t.type === Element.STAFF_TEXT && t.parent.tick === el.parent.tick;
                    if (!t.visible || (!sameBeat && (tl > right || tl + tb.width < left))) return;
                    var bottom = t.pagePos.y + tb.y + tb.height;
                    if (lowest === null || bottom > lowest) lowest = bottom;
                });
                if (lowest === null) { if (pass === 1) alone++; return; }
                var clearance = mezzoDynamic(el) ? 0.87 : gap;
                var delta = lowest + clearance - (el.pagePos.y + b.y);
                if (row) {
                    row.peers.forEach(function (p) {
                        var slot = p.slot;
                        if (p === d || slot.l > right || slot.r < left || (!p.manual && p.order >= d.order)) return;
                        if (slot.t < lowest + clearance + b.height + 0.2) lowest = Math.max(lowest, slot.b);
                    });
                    var y = lowest + clearance;
                    delta = y - (el.pagePos.y + b.y);
                    d.slot = {l: x + dx, r: x + dx + b.width, t: y, b: y + b.height, tick: el.parent.tick};
                }
                if (Math.abs(dx) > 0.01 || Math.abs(delta) > 0.01) el.offset = Qt.point(el.offset.x + dx, el.offset.y + delta);
                if (pass === 1) placed++;
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        report.dynamicsPlaced = placed;
        report.dynamicsWithoutInk = alone;
        report.dynamicsBesideChordNames = beside;
        var saved = {}, kept = 0;
        numberedDynamics.forEach(function (d) {
            if (!d.chord || !d.el.visible) return;
            if (d.manual) kept++;
            saved[chordDynamicKey(d.el)] = d.manual ? "manual" : [d.el.offset.x, d.el.offset.y];
        });
        report.chordDynamicsPreserved = kept;
        if (kept) warn("Preserved " + kept + " manually positioned or untracked Chord dynamics. Check the rendering. "
                     + "For automatic layout of older editions, convert a copy of the original staff score.");
        if (Object.keys(saved).length || curScore.metaTag("jianpuChordDynamics"))
            curScore.setMetaTag("jianpuChordDynamics", JSON.stringify(saved));
    }

    // Undo our last trim before a new layout can split or join the segments.
    // The hairpin's EID survives measure insertion, unlike its start tick.
    // A user-edited coordinate supersedes its saved automatic value.
    function restoreHairpinTrims() {
        var tag = "jianpuHairpinTrims", saved = {};
        if (!curScore.metaTag(tag)) return;
        var sp = curScore.spanners;
        try { saved = JSON.parse(curScore.metaTag(tag)) || {}; } catch (e) {}
        for (var i = 0; i < sp.length; i++) {
            var h = sp[i];
            if (h.type !== Element.HAIRPIN) continue;
            var old = saved[h.eid];
            if (!old) continue;
            var segs = h.spannerSegments;
            for (var k = 0; k < old.length; k++) {
                var item = old[k], part = segs[item[4] ? segs.length - 1 : 0];
                // When a line splits, MuseScore can reuse the previous end
                // segment in the middle. Recognize it by both saved offsets.
                var original = segs[item[5]];
                if (item[4] && original && item[5] < segs.length - 1 &&
                        Math.abs(original.offset.x - item[2]) < 0.0001 &&
                        Math.abs(original.userOff2.x - item[3]) < 0.0001) part = original;
                if (!part) continue;
                if (Math.abs(part.offset.x - item[2]) < 0.0001 && item[0] !== item[2])
                    part.offset = Qt.point(item[0], part.offset.y);
                if (Math.abs(part.userOff2.x - item[3]) < 0.0001)
                    part.userOff2 = Qt.point(item[1], part.userOff2.y);
            }
        }
        curScore.setMetaTag(tag, "");
    }

    // Hairpins (J32): MuseScore places them for the hidden five-line staff,
    // through the octave dots and underlines. Hang each system's segment
    // just under its own staff's lowest ink over the hairpin's time range.
    function placeHairpins() {
        var hairpins = [], sp = curScore.spanners, gap = 0.35, moved = 0;
        for (var i = 0; i < sp.length; i++)
            if (sp[i].type === Element.HAIRPIN && numberedStaffSet[Math.floor(sp[i].track / 4)] && sp[i].visible)
                hairpins.push(sp[i]);
        if (!hairpins.length) return;
        var inks = [];
        inkTexts.forEach(function (c) { inks.push({staffIdx: Number(c.key.split(":")[0]), el: c.el, tick: c.el.parent.tick}); });
        createdLines.forEach(function (c) {
            if (c.kind !== "underline") return;
            var segs = c.line.spannerSegments;
            for (var k = 0; k < segs.length; k++) inks.push({staffIdx: c.staffIdx, el: segs[k], tick: c.startTick});
        });
        hairpins.forEach(function (h) {
            var segs = h.spannerSegments;
            for (var k = 0; k < segs.length; k++) segs[k].autoplace = false;
        });
        curScore.doLayout(frac(0), frac(-1));
        for (var pass = 0; pass < 2; pass++) {
            hairpins.forEach(function (h) {
                var staffIdx = Math.floor(h.track / 4), a = h.spannerTick.ticks, e = a + h.spannerTicks.ticks;
                var segs = h.spannerSegments;
                for (var k = 0; k < segs.length; k++) {
                    var lb = inkBox(segs[k]), lowest = null;
                    inks.forEach(function (o) {
                        if (o.staffIdx !== staffIdx || o.tick < a || o.tick > e || !o.el.visible) return;
                        var b = inkBox(o.el);
                        if (b.r < lb.l || b.l > lb.r) return;
                        if (Math.abs(b.b - lb.t) > 8) return;   // another system
                        if (lowest === null || b.b > lowest) lowest = b.b;
                    });
                    if (lowest === null) continue;
                    var delta = (lowest + gap) - lb.t;
                    if (Math.abs(delta) < 0.01) continue;
                    segs[k].offset = Qt.point(segs[k].offset.x, segs[k].offset.y + delta);
                    if (pass === 0) moved++;
                }
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        var dynamics = {}, trimmed = 0, trims = {};
        numberedDynamics.forEach(function (d) {
            if (d.el.visible) dynamics[Math.floor(d.el.track / 4) + ":" + d.el.parent.tick] = inkBox(d.el);
        });
        hairpins.forEach(function (h) {
            var segs = h.spannerSegments, key = Math.floor(h.track / 4) + ":", tick = h.spannerTick.ticks;
            for (var j = 0; j < segs.length; j++) {
                var part = segs[j], box = inkBox(part);
                var start = j === 0 && dynamics[key + tick];
                var end = j === segs.length - 1 && dynamics[key + (tick + h.spannerTicks.ticks)];
                // An endpoint on the next system has unrelated page coordinates.
                if (end && (end.r < box.l || end.t > box.b + 1 || end.b < box.t - 1)) end = null;
                if (!start && !end) continue;
                var trim = Core.hairpinTrim(box, start, end, 0.7);
                if (!trim) { warn("short hairpin at tick " + tick + " needs clearance"); continue; }
                if (trim.left + trim.right < 0.01) continue;
                var x = part.offset.x, dx = part.userOff2.x, id = h.eid;
                part.offset = Qt.point(x + trim.left, part.offset.y);
                part.userOff2 = Qt.point(dx - trim.left - trim.right, part.userOff2.y);
                (trims[id] = trims[id] || []).push([x, dx, part.offset.x, part.userOff2.x, j > 0, j]);
                trimmed++;
            }
        });
        if (trimmed) {
            curScore.setMetaTag("jianpuHairpinTrims", JSON.stringify(trims));
            curScore.doLayout(frac(0), frac(-1));
        }
        report.hairpinsTrimmed = trimmed;
        report.hairpinSegmentsPlaced = moved;
    }

    // Trill lines sit above their notes: over a numbered staff, above the
    // digits, stacks, articulations, ties and ⑧ lines in their time range.
    function placeTrills() {
        var trills = [], sp = curScore.spanners, gap = 0.3, moved = 0;
        for (var i = 0; i < sp.length; i++)
            if (sp[i].type === Element.TRILL && numberedStaffSet[Math.floor(sp[i].track / 4)] && sp[i].visible)
                trills.push(sp[i]);
        if (!trills.length) return;
        var inks = [];
        inkTexts.forEach(function (c) { inks.push({staffIdx: Number(c.key.split(":")[0]), el: c.el, tick: c.el.parent.tick}); });
        numberedChords.forEach(function (c) {
            var t = c.chord.parent.tick;
            if (c.staccato) inks.push({staffIdx: c.staffIdx, el: c.staccato, tick: t});
            for (var j = 0; j < c.chord.articulations.length; j++) inks.push({staffIdx: c.staffIdx, el: c.chord.articulations[j], tick: t});
        });
        createdLines.forEach(function (c) {
            if (c.kind !== "octave") return;
            var segs = c.line.spannerSegments;
            for (var k = 0; k < segs.length; k++) inks.push({staffIdx: c.staffIdx, el: segs[k], tick: c.startTick, span: true});
        });
        createdTies.forEach(function (t) {
            var segs = t.spannerSegments;
            for (var k = 0; k < segs.length; k++) inks.push({staffIdx: Math.floor(t.track / 4), el: segs[k], tick: t.spannerTick.ticks, span: true});
        });
        trills.forEach(function (h) {
            var segs = h.spannerSegments;
            for (var k = 0; k < segs.length; k++) segs[k].autoplace = false;
        });
        curScore.doLayout(frac(0), frac(-1));
        for (var pass = 0; pass < 2; pass++) {
            trills.forEach(function (h) {
                var staffIdx = Math.floor(h.track / 4), a = h.spannerTick.ticks, e = a + h.spannerTicks.ticks;
                var segs = h.spannerSegments;
                for (var k = 0; k < segs.length; k++) {
                    var lb = inkBox(segs[k]), top = null;
                    inks.forEach(function (o) {
                        if (o.staffIdx !== staffIdx || !o.el.visible) return;
                        if (!o.span && (o.tick < a || o.tick > e)) return;
                        var b = inkBox(o.el);
                        if (b.r < lb.l || b.l > lb.r) return;
                        if (Math.abs(b.t - lb.b) > 9) return;   // another system
                        if (top === null || b.t < top) top = b.t;
                    });
                    if (top === null) continue;
                    var delta = (top - gap) - lb.b;
                    if (Math.abs(delta) < 0.01) continue;
                    segs[k].offset = Qt.point(segs[k].offset.x, segs[k].offset.y + delta);
                    if (pass === 0) moved++;
                }
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        report.trillSegmentsPlaced = moved;
    }

    // Measure actual ink on each rendered system. An up spacer belongs to
    // the lower staff on that system only, so dense passages do not expand
    // the corresponding staff gap throughout the piece.
    function separateNumberedStaves() {
        curScore.doLayout(frac(0), frac(-1));
        var systems = Array.prototype.filter.call(curScore.systems, function (s) { return !!s.firstMeasure; });
        var boxes = systems.map(function () { return {}; });
        var ends = systems.map(function (system) {
            var last = system.lastMeasure;
            return last.tick.ticks + last.ticks.ticks;
        });
        function systemAt(tick) {
            var lo = 0, hi = systems.length;
            while (lo < hi) {
                var mid = Math.floor((lo + hi) / 2);
                if (ends[mid] <= tick)
                    lo = mid + 1;
                else hi = mid;
            }
            return lo;
        }
        function add(index, staff, el) {
            if (!boxes[index] || !numberedStaffSet[staff] || !el || !el.visible) return;
            var box = inkBox(el);
            if (box.r > box.l && box.b > box.t)
                (boxes[index][staff] = boxes[index][staff] || []).push(box);
        }
        inkTexts.forEach(function (c) {
            add(systemAt(c.el.parent.tick), Number(c.key.split(":")[0]), c.el);
        });
        numberedDynamics.forEach(function (d) {
            add(systemAt(d.el.parent.tick), Number(d.key.split(":")[0]), d.el);
        });
        numberedChords.forEach(function (c) {
            var index = systemAt(c.chord.parent.tick);
            add(index, c.staffIdx, c.staccato);
            add(index, c.staffIdx, c.chord.tuplet);
            for (var i = 0; i < c.chord.articulations.length; i++) add(index, c.staffIdx, c.chord.articulations[i]);
        });
        var upperOctaves = {};
        createdLines.forEach(function (c) {
            if (c.kind !== "octave" || c.staffIdx !== 0) return;
            var first = systemAt(c.startTick), segs = c.line.spannerSegments;
            for (var j = 0; j < segs.length; j++)
                (upperOctaves[first + j] = upperOctaves[first + j] || []).push(inkBox(segs[j]));
        });
        var lines = createdLines.map(function (c) { return c.line; }).concat(createdTies);
        for (var i = 0; i < curScore.spanners.length; i++) {
            var line = curScore.spanners[i];
            if (line.type === Element.HAIRPIN || line.type === Element.TRILL || line.type === Element.SLUR) lines.push(line);
        }
        lines.forEach(function (line) {
            var index = systemAt(line.spannerTick.ticks), staff = Math.floor(line.track / 4);
            var segments = line.spannerSegments;
            for (var i = 0; i < segments.length; i++) add(index + i, staff, segments[i]);
        });
        var inserted = 0, cursor = curScore.newCursor();
        systems.forEach(function (system, index) {
            // An octave line lifted above tuplets can meet the preceding
            // system's Chord labels. Reserve only that local gap (J13b).
            var prev = systems[index - 1], last = curScore.nstaves - 1;
            if (prev && upperOctaves[index] && boxes[index - 1][last] &&
                    system.firstMeasure.pagePos.y > prev.firstMeasure.pagePos.y) {
                var need = 0;
                upperOctaves[index].forEach(function (line) {
                    boxes[index - 1][last].forEach(function (b) {
                        if (b.r > line.l && b.l < line.r) need = Math.max(need, b.b + 0.4 - line.t);
                    });
                });
                if (need >= 0.1) {
                    var distance = system.firstMeasure.pagePos.y - prev.firstMeasure.pagePos.y
                            - (prev.bbox(last).y - prev.bbox(0).y);
                    var spacer = staffSpacer(system, 0, cursor);
                    if (spacer) {
                        spacer.space = Math.max(spacer.space, distance + need);
                        inserted++;
                    }
                }
            }
            for (var staff = 1; staff < curScore.nstaves; staff++) {
                var upper = boxes[index][staff - 1], lower = boxes[index][staff];
                if (!upper || !lower) continue;
                var extra = 0;
                upper.forEach(function (a) {
                    lower.forEach(function (b) {
                        if (b.r + 0.15 < a.l || b.l - 0.15 > a.r) return;
                        extra = Math.max(extra, a.b + 0.6 - b.t);
                    });
                });
                if (extra < 0.1) continue;
                if (widenNumberedStaffGap(system, staff, extra, cursor)) inserted++;
            }
        });
        report.systemStaffGapsAdjusted = inserted;
        if (inserted) curScore.doLayout(frac(0), frac(-1));
    }

    function staffSpacer(system, staff, cursor) {
        var measure = system.firstMeasure;
        var spacer = measure.vspacerUp(staff);
        if (!spacer) {
            cursor.staffIdx = staff;
            cursor.voice = 0;
            cursor.rewindToTick(measure.tick.ticks);
            if (!cursor.segment || cursor.tick !== measure.tick.ticks) return false;
            spacer = newElement(Element.SPACER);
            cursor.add(spacer);
        }
        return spacer;
    }

    function widenNumberedStaffGap(system, staff, extra, cursor) {
        var spacer = staffSpacer(system, staff, cursor);
        if (!spacer) return false;
        var gap = system.bbox(staff).y - system.bbox(staff - 1).y;
        spacer.space = Math.max(spacer.space, gap + Math.ceil(extra * 10) / 10);
        return spacer;
    }

    // J08a: staccato, accent and similar marks centred over their digit,
    // not over the hidden native notehead, and stacked above the digit's
    // own overlay (octave dots, accidentals) with a small gap.
    // J20: the ⑧ mark and its dashed line stay clear of what sits on the
    // digits under them (accents, staccato x, high octave dots). Measure
    // the first segment's ink against everything under it on that staff
    // and raise the whole line where they would touch.
    function measureNumberBox(bar, staff) {
        var el = bar && typeof bar.measureNumber === "function" && bar.measureNumber(staff);
        return el && el.visible && el.bbox.width > 0 ? inkBox(el) : null;
    }

    // Include explicit mid-system numbers as well as the default one at
    // the start of a row. A fresh System is required after doLayout().
    function systemNumbers(system, staff) {
        var result = [];
        if (system) {
            var last = system.lastMeasure.tick.ticks;
            for (var bar = system.firstMeasure; bar; bar = bar.nextMeasure) {
                var box = measureNumberBox(bar, staff);
                if (box) result.push({tick: bar.tick.ticks, box: box});
                if (bar.tick.ticks >= last) break;
            }
        }
        return result;
    }

    function raiseOctaveLines() {
        var gap = 0.4, raised = 0, tops = {};
        function add(staff, el, tick) {
            if (el && el.visible) (tops[staff] = tops[staff] || []).push({el: el, tick: tick});
        }
        numberedChords.forEach(function (c) {
            var tick = c.chord.parent.tick;
            add(c.staffIdx, c.staccato, tick);
            add(c.staffIdx, c.chord.tuplet, tick);
            for (var i = 0; i < c.chord.articulations.length; i++) add(c.staffIdx, c.chord.articulations[i], tick);
        });
        inkTexts.forEach(function (c) {
            if (c.kind !== "chordName") add(Number(c.key.split(":")[0]), c.el, c.el.parent.tick);
        });
        for (var pass = 0; pass < 2; pass++) {
            // Layout replaces System wrappers. Read fresh measures each pass.
            var systems = musicSystems();
            var starts = systems.map(function (s) { return s.firstMeasure.tick.ticks; });
            createdLines.forEach(function (c) {
                if (c.kind !== "octave") return;
                var first = starts.findIndex(function (tick) { return tick > c.startTick; });
                first = first < 0 ? starts.length - 1 : first - 1;
                var segs = c.line.spannerSegments;
                for (var i = 0; i < segs.length; i++) {
                    var lower = Math.max(c.startTick, starts[first + i]);
                    var upper = Math.min(c.endTick, starts[first + i + 1] || Infinity);
                    var lb = inkBox(segs[i]), top = null, firstRight = -Infinity;
                    (tops[c.staffIdx] || []).forEach(function (item) {
                        if (item.tick < lower || item.tick >= upper) return;
                        var b = inkBox(item.el);
                        if (item.tick !== lower && (b.r < lb.l || b.l > lb.r)) return;
                        if (item.tick === lower && item.el.type === Element.STAFF_TEXT &&
                                /^[0-7–]$/.test(plainText(item.el.text)))
                            firstRight = Math.max(firstRight, (b.l + b.r) / 2);
                        if (top === null || b.t < top) top = b.t;
                    });
                    if (top === null) continue;
                    var delta = Math.min(0, top - gap - lb.b), dx = 0;
                    // Trim only the lead-in of a continuation. Keep its end
                    // fixed and cover at least the centre of the first note.
                    // Leave the initial ⑧ at its anchor. Raising the whole
                    // symbol to dodge a number can obscure the preceding row.
                    if (i) {
                        systemNumbers(systems[first + i], c.staffIdx).forEach(function (entry) {
                            var number = entry.box;
                            if (lb.t + delta >= number.b + 0.2 || lb.b + delta <= number.t - 0.2 ||
                                    lb.l + dx >= number.r + 0.2 || lb.r <= number.l) return;
                            if (entry.tick === lower && number.r + 0.2 <= firstRight && number.r + 1.2 < lb.r)
                                dx = number.r + 0.2 - lb.l;
                            else
                                delta = Math.min(delta, number.t - 0.25 - lb.b);
                        });
                    }
                    if (delta >= -0.005 && dx < 0.005) continue;
                    if (dx) segs[i].userOff2 = Qt.point(segs[i].userOff2.x - dx, segs[i].userOff2.y);
                    segs[i].offset = Qt.point(segs[i].offset.x + dx, segs[i].offset.y + delta);
                    if (pass === 0 && delta < -0.005) raised++;
                    if (dx) report.octaveStartsTrimmed = (report.octaveStartsTrimmed || 0) + 1;
                }
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        report.octaveLinesRaised = raised;
    }

    // Marks on a numbered chord that a meter label, tempo or rehearsal
    // mark above must clear, keyed by staff and bar: the staccato x,
    // articulations and the tuplet bracket raised over the digits (J23).
    function chordMarkObstacles() {
        var out = [], seen = [];
        numberedChords.forEach(function (c) {
            var bar = c.chord.parent ? c.chord.parent.parent : null;
            if (!bar) return;
            var key = c.staffIdx + ":" + bar.tick.ticks;
            if (c.staccato) out.push({key: key, el: c.staccato});
            for (var j = 0; j < c.chord.articulations.length; j++)
                out.push({key: key, el: c.chord.articulations[j]});
            var t = c.chord.tuplet;
            if (t && t.visible && seen.indexOf(t) < 0) { seen.push(t); out.push({key: key, el: t}); }
        });
        return out;
    }

    // J23a. Tuplet coordinates are local to the measure. Move the
    // complete bracket and its number, then let the slur pass clear it.
    function clearTuplets() {
        var rows = {}, seen = {}, tuplets = [], count = 0;
        // A moved bracket can belong to this plugin or to the engraver.
        // Only adjust a nonzero bracket again if all four offsets still
        // match the last automatic placement (allow Studio save rounding).
        var prior = {}, saved = {};
        try { prior = JSON.parse(curScore.metaTag("jianpuTuplets") || "{}") || {}; } catch (e) {}
        function endpoints(t) { return [t.p1.x, t.p1.y, t.p2.x, t.p2.y]; }
        inkTexts.forEach(function (c) {
            if (c.kind === "digit" || c.kind === "rest" || c.kind === "accidental" ||
                    c.kind === "octaveDot" || c.kind === "grace" ||
                    c.kind === "graceAccidental" || c.kind === "graceOctaveDot")
                (rows[c.key] = rows[c.key] || []).push(c.el);
        });
        numberedChords.forEach(function (c) {
            if (!c.chord.tuplet) return;
            var key = c.staffIdx + ":" + c.chord.parent.parent.tick.ticks;
            var row = rows[key] = rows[key] || [];
            if (c.staccato) row.push(c.staccato);
            for (var i = 0; i < c.chord.articulations.length; i++)
                if (c.chord.articulations[i].visible) row.push(c.chord.articulations[i]);
        });
        numberedChords.forEach(function (c) {
            var t = c.chord.tuplet;
            if (!t || !t.visible) return;
            var row = c.staffIdx + ":" + c.chord.parent.parent.tick.ticks, box = inkBox(t);
            // MuseScore may return a different JS wrapper for each member.
            var key = row + ":" + box.l + ":" + box.r;
            if (seen[key] || !rows[row]) return;
            seen[key] = true;
            // On the first import from plain XML Studio may not have assigned
            // EIDs yet. Use the first chord's track and tick until first save.
            var at = c.chord.track + ":" + c.chord.parent.tick;
            var id = t.eid && t.eid !== "//////////P_//////////P" ? t.eid : at;
            var previous = prior[id] || prior[at], points = endpoints(t);
            var automatic = Array.isArray(previous) && previous.length === 4 &&
                    points.every(function (x, i) {
                        return typeof previous[i] === "number" && Math.abs(x - previous[i]) < 0.0001;
                    });
            tuplets.push({el: t, marks: rows[row], staff: c.staffIdx, tick: c.chord.parent.tick,
                          id: id, automatic: automatic,
                          manual: !automatic && points.some(function (x) { return x !== 0; })});
        });
        // A custom bracket can rebase after its first adjustment. Recheck
        // the actual new position before placing lines or adjacent staves.
        for (var pass = 0; pass < 3; pass++) {
            var moved = false;
            tuplets.forEach(function (item) {
                var t = item.el, box = inkBox(t), top = Infinity;
                item.marks.forEach(function (el) {
                    var mark = inkBox(el);
                    // Native bracket bounds include blank space under the
                    // middle numeral. Leave shallow, already clear digit
                    // rows alone. Taller digits can meet the end hooks.
                    if (el.type === Element.STAFF_TEXT && /^[0-7]$/.test(plainText(el.text))) {
                        if (mark.r <= box.l || mark.l >= box.r) return;
                        if (!item.moved && mark.t >= box.b - 0.1) return;
                    }
                    if (mark.r > box.l - 1 && mark.l < box.r + 1) top = Math.min(top, mark.t);
                });
                // A saved automatic bracket already went through the first
                // layout. Keep the settled clearance on subsequent rebuilds.
                var dy = box.b + (pass || item.automatic ? 0.25 : 0.55) - top;
                if (dy <= 0.01) return;
                if (item.manual || pass === 2) {
                    if (box.b >= top - 0.04 && !item.warned) {
                        warn("Check adjusted tuplet on staff " + (item.staff + 1) + " at tick " + item.tick);
                        item.warned = true;
                    }
                    return;
                }
                t.p1 = Qt.point(t.p1.x, t.p1.y - dy);
                t.p2 = Qt.point(t.p2.x, t.p2.y - dy);
                if (!item.moved) count++;
                item.moved = moved = true;
            });
            if (!moved) break;
            curScore.doLayout(frac(0), frac(-1));
        }
        tuplets.forEach(function (item) {
            if (item.moved || item.automatic) saved[item.id] = endpoints(item.el);
        });
        if (Object.keys(saved).length || curScore.metaTag("jianpuTuplets"))
            curScore.setMetaTag("jianpuTuplets", JSON.stringify(saved));
        report.tupletsRaised = count;
    }

    function placeTimeSignatures() {
        var byBar = {};
        inkTexts.forEach(function (item) {
            (byBar[item.key] = byBar[item.key] || []).push(item.el);
        });
        chordMarkObstacles().forEach(function (o) {
            if (o.el.visible) (byBar[o.key] = byBar[o.key] || []).push(o.el);
        });
        timeSigTexts.forEach(function (item) {
            var el = item.el, bar = el.parent.parent;
            var box = inkBox(el), top = box.b;
            var parts = (byBar[item.staffIdx + ":" + bar.tick.ticks] || []).slice();
            var prev = bar.prevMeasure;
            if (prev && prev.pagePos.x < bar.pagePos.x)
                parts = parts.concat(byBar[item.staffIdx + ":" + prev.tick.ticks] || []);
            parts.forEach(function (other) {
                var ink = inkBox(other);
                if (ink.l < box.r + 0.25 && ink.r > box.l - 0.25 && ink.t < box.b + 0.25)
                    top = Math.min(top, ink.t - 0.25);
            });
            var number = measureNumberBox(bar, item.staffIdx), dx = 0;
            if (number && number.r > box.l && number.l < box.r &&
                    number.t < top && number.b > top - (box.b - box.t)) {
                var left = number.l - 0.25 - box.r;
                if ((!prev || prev.pagePos.x >= bar.pagePos.x) && box.l + left > 0.5) dx = left;
                else top = number.t - 0.25;
            }
            if (dx || top < box.b) el.offset = Qt.point(el.offset.x + dx, el.offset.y + top - box.b);
        });
        curScore.doLayout(frac(0), frac(-1));
    }

    // Tempo and rehearsal marks above a numbered staff (J14): let MuseScore
    // place them (so systems make room), then lift each clear of the
    // overlay under it, which autoplace cannot see: the time signature
    // label, digits, octave dots, articulations, ties and ⑧ lines.
    function raiseSystemMarks() {
        var marks = [], gap = 0.4, raised = 0;
        for (var seg = curScore.firstSegment(); seg; seg = seg.next) {
            var ann = seg.annotations;
            for (var i = 0; i < ann.length; i++) {
                var a = ann[i];
                if ((a.type === Element.TEMPO_TEXT || a.type === Element.REHEARSAL_MARK)
                        && numberedStaffSet[Math.floor(a.track / 4)] && a.visible) marks.push(a);
            }
        }
        if (!marks.length) return;
        // A tempo mark at the same spot as a rehearsal mark sits right of
        // it, on the same line (J14). MuseScore aligns the pair only while
        // autoplace is on; once the marks are fixed the tempo falls back to
        // the bar's start, under a letter moved past the bar number.
        var pairs = [], rmAt = {};
        var markSpot = function (m) {
            var t = m.parent.tick;
            return Math.floor(m.track / 4) + ":" + (typeof t === "number" ? t : t.ticks);
        };
        marks.forEach(function (m) {
            if (m.type === Element.REHEARSAL_MARK && m.parent) rmAt[markSpot(m)] = m;
        });
        marks.forEach(function (m) {
            var rm = m.type === Element.TEMPO_TEXT && m.parent ? rmAt[markSpot(m)] : null;
            if (rm && !openingTempo(m)) pairs.push({rm: rm, tempo: m});
        });
        marks.forEach(function (m) { m.autoplace = true; m.offset = Qt.point(0, 0); });
        curScore.doLayout(frac(0), frac(-1));
        // A rehearsal letter on a system's first bar shares the corner with
        // the bar number. Reserve room for a three-digit number (J14).
        var frame = curScore.firstMeasure.prev;
        function openingTempo(mark) {
            return printLayout && mark.type === Element.TEMPO_TEXT && mark.parent.tick === 0;
        }
        marks.forEach(function (m) {
            if (openingTempo(m) || (m.type === Element.TEMPO_TEXT && rmAt[markSpot(m)])) return;
            var bar = m.parent ? m.parent.parent : null;
            if (!bar || bar.type !== Element.MEASURE) return;
            var prev = bar.prevMeasure;
            if (prev && prev.pagePos.x < bar.pagePos.x) return;   // not first in its system
            var dx = (bar.pagePos.x + 5.0) - inkBox(m).l;
            if (dx > 0) m.offset = Qt.point(m.offset.x + dx, m.offset.y);
        });
        curScore.doLayout(frac(0), frac(-1));
        // Fixed from here on: autoplace would push a mark into the previous
        // system to clear the hidden native layer. Switching it off rebases
        // the offset and can move whole systems (the room autoplace kept for
        // the marks is released), so heights are measured afterwards and
        // kept relative to the staff, not to the page.
        marks.forEach(function (m) { m.autoplace = false; });
        curScore.doLayout(frac(0), frac(-1));
        if (printLayout && frame && frame.type === Element.VBOX) {
            marks.forEach(function (m) {
                if (openingTempo(m)) m.offset = Qt.point(m.offset.x + frame.pagePos.x - inkBox(m).l, m.offset.y);
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        if (pairs.length) {
            pairs.forEach(function (p) {
                var dx = inkBox(p.rm).r + 1.0 - inkBox(p.tempo).l;
                if (dx > 0) p.tempo.offset = Qt.point(p.tempo.offset.x + dx, p.tempo.offset.y);
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        var obstacles = [];
        // Keyed by staff and bar: pages share coordinates, so only bars
        // under the mark in its own system may count.
        var barOf = function (tick) {
            var m = curScore.firstMeasure;
            while (m && m.nextMeasure && m.nextMeasure.tick.ticks <= tick) m = m.nextMeasure;
            return m ? m.tick.ticks : 0;
        };
        inkTexts.forEach(function (c) { obstacles.push({key: c.key, el: c.el}); });
        timeSigTexts.forEach(function (c) { obstacles.push({key: c.staffIdx + ":" + c.el.parent.parent.tick.ticks, el: c.el}); });
        chordMarkObstacles().forEach(function (o) { obstacles.push(o); });
        createdLines.forEach(function (c) {
            if (c.kind !== "octave") return;
            var segs = c.line.spannerSegments;
            if (segs.length) obstacles.push({key: c.staffIdx + ":" + barOf(c.line.spannerTick.ticks), el: segs[0]});
        });
        createdTies.forEach(function (t) {
            var segs = t.spannerSegments;
            if (segs.length) obstacles.push({key: Math.floor(t.track / 4) + ":" + barOf(t.spannerTick.ticks), el: segs[0]});
        });
        // Each mark's bottom, as a distance from a digit of its bar (the
        // system's top row): {ref, rise}.
        var anchorY = function (el) { return el.pagePos.y - el.offset.y; };
        var targets = marks.map(function (m) {
            var mb = inkBox(m), staffIdx = Math.floor(m.track / 4), top = null;
            // This system's staff line, from a digit in the mark's bar:
            // only ink around it counts (systems can sit close).
            var bar = m.parent ? m.parent.parent : null, ref = null;
            inkTexts.forEach(function (c) {
                if (ref === null && bar && c.key === staffIdx + ":" + bar.tick.ticks
                        && (c.kind === "digit" || c.kind === "rest" || c.kind === "dash"))
                    ref = c.el;
            });
            if (ref === null) return null;
            var base = anchorY(ref);
            // A long mark also covers the next bars of its system.
            var keys = [staffIdx + ":" + bar.tick.ticks];
            for (var nb = bar.nextMeasure, px = bar.pagePos.x; nb && nb.pagePos.x > px && nb.pagePos.x < mb.r;
                    px = nb.pagePos.x, nb = nb.nextMeasure)
                keys.push(staffIdx + ":" + nb.tick.ticks);
            obstacles.forEach(function (o) {
                if (keys.indexOf(o.key) < 0 || !o.el.visible) return;
                var b = inkBox(o.el);
                if (b.r < mb.l - 0.3 || b.l > mb.r + 0.3) return;
                if (b.b < base - 6 || b.t > base + 2) return;
                if (top === null || b.t < top) top = b.t;
            });
            // Close above the system's top row, clear of the overlay on it.
            // Not where autoplace put it: that can be the previous system.
            var bottom = base - (openingTempo(m) ? 6.5 : 2.0);
            if (top !== null && top - gap < bottom) { bottom = top - gap; raised++; }
            return {ref: ref, rise: base - bottom};
        });
        // Print reserves a separate line for the opening tempo.
        marks.forEach(function (m, k) {
            if (!openingTempo(m) || !targets[k]) return;
            var rm = rmAt[markSpot(m)], other = targets[marks.indexOf(rm)];
            if (other && inkBox(m).r + gap > inkBox(rm).l)
                targets[k].rise = Math.max(targets[k].rise, other.rise + rm.bbox.height + gap);
        });
        // Later pairs share the higher line.
        pairs.forEach(function (p) {
            var a = targets[marks.indexOf(p.rm)], b = targets[marks.indexOf(p.tempo)];
            if (!a || !b) return;
            a.rise = b.rise = Math.max(a.rise, b.rise);
        });
        for (var pass = 0; pass < 3; pass++) {
            marks.forEach(function (m, k) {
                if (!targets[k]) return;
                var delta = anchorY(targets[k].ref) - targets[k].rise - inkBox(m).b;
                var dx = openingTempo(m) && frame && frame.type === Element.VBOX ? frame.pagePos.x - inkBox(m).l : 0;
                if (Math.abs(delta) > 0.005 || Math.abs(dx) > 0.005)
                    m.offset = Qt.point(m.offset.x + dx, m.offset.y + delta);
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        // The room autoplace kept under a title frame goes with it: where a
        // mark now reaches into the frame above its system, widen the
        // frame's bottom gap by what is missing.
        var framesWidened = 0;
        var systems = curScore.systems;
        for (var si = 1; si < systems.length; si++) {
            var sys = systems[si], above = systems[si - 1];
            var frame = above.measures && above.measures.length ? above.measures[0] : null;
            if (!sys.firstMeasure || !frame || frame.type !== Element.VBOX) continue;
            var from = sys.firstMeasure.tick.ticks, to = sys.lastMeasure.tick.ticks + sys.lastMeasure.ticks.ticks;
            var frameBottom = frame.pagePos.y + frame.bbox.y + frame.bbox.height, need = 0;
            if (frame.pagePos.y > sys.firstMeasure.pagePos.y) continue;   // not on the same page
            marks.forEach(function (m) {
                var t = m.parent.tick, tick = typeof t === "number" ? t : t.ticks;
                if (tick >= from && tick < to) need = Math.max(need, frameBottom + gap - inkBox(m).t);
            });
            if (need > 0.02) {
                // The system keeps at least the bottom gap below the frame.
                frame.bottomGap = Math.ceil((sys.pagePos.y - frameBottom + need) * 10) / 10;
                framesWidened++;
            }
        }
        if (framesWidened) curScore.doLayout(frac(0), frac(-1));
        report.titleFramesWidened = framesWidened;
        report.systemMarksRaised = raised;
    }

    // J05/J08: an underline runs from its first digit's ink to its last
    // digit's ink. The fixed end offset overshoots where the last note sits
    // close to the barline (dense 32nd/64th runs) and crosses it.
    function fitUnderlines() {
        var byTick = {};
        inkTexts.forEach(function (c) {
            if (c.kind !== "digit" && c.kind !== "rest" && c.kind !== "rhythm") return;
            var k = c.key.split(":")[0] + "@" + c.el.parent.tick;
            (byTick[k] = byTick[k] || []).push(c.el);
        });
        var fitted = 0;
        for (var pass = 0; pass < 2; pass++) {
            createdLines.forEach(function (c) {
                if (c.kind !== "underline" || c.float) return;
                var segs = c.line.spannerSegments;
                if (segs.length !== 1) return;
                var seg = segs[0], lb = inkBox(seg);
                var first = byTick[c.staffIdx + "@" + c.startTick], last = byTick[c.staffIdx + "@" + (c.endTick - 1)] || byTick[c.staffIdx + "@" + c.endTick];
                if (!first || !last) return;
                var near = function (list) {   // same row as the line
                    return list.filter(function (t) { var b = inkBox(t); return Math.abs(b.b - lb.t) < 2.2; });
                };
                first = near(first); last = near(last);
                if (!first.length || !last.length) return;
                var l = Math.min.apply(null, first.map(function (t) { return inkBox(t).l; }));
                var r = Math.max.apply(null, last.map(function (t) { return inkBox(t).r; }));
                var dl = (l - 0.05) - lb.l, dr = (r + 0.05) - lb.r;
                if (Math.abs(dl) < 0.01 && Math.abs(dr) < 0.01) return;
                seg.offset = Qt.point(seg.offset.x + dl, seg.offset.y);
                seg.userOff2 = Qt.point(seg.userOff2.x + dr - dl, seg.userOff2.y);
                if (pass === 0) fitted++;
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        report.underlinesFitted = fitted;
    }

    // J21/J27: native ties and phrasing slurs still see the hidden
    // noteheads during MuseScore's layout. Check the visible numbered ink
    // across each rendered segment, including both ends and continuations.
    function clearNumberedCurves(reserveStackSpace, adjustedArticulations) {
        curScore.doLayout(frac(0), frac(-1));
        var openingLast = openingPageEnd(), pageCount = curScore.pages.length;
        var originalPages = reserveStackSpace ? numberedPageEnds() : [];
        var systems = Array.prototype.filter.call(curScore.systems, function (s) { return !!s.firstMeasure; });
        var ends = systems.map(function (s) {
            return s.lastMeasure.tick.ticks + s.lastMeasure.ticks.ticks;
        });
        var glyphs = systems.map(function () { return {}; });
        var above = systems.map(function () { return {}; });
        var parts = systems.map(function () { return {}; });
        var stacks = systems.map(function () { return {}; });
        var noteMarks = systems.map(function () { return {}; });
        var numbered = {}, ties = [], curves = [], continuations = [];
        function systemAt(tick) {
            var lo = 0, hi = ends.length;
            while (lo < hi) {
                var mid = Math.floor((lo + hi) / 2);
                if (ends[mid] <= tick) lo = mid + 1;
                else hi = mid;
            }
            return lo;
        }
        function add(row, staff, el) {
            if (!el.visible || !row) return;
            (row[staff] = row[staff] || []).push(el);
        }
        function crosses(a, b, margin) {
            return a.l < b.r && a.r > b.l && a.t < b.b + margin && a.b > b.t - margin;
        }
        function eachSegment(line, apply) {
            var first = systemAt(line.spannerTick.ticks), staff = Math.floor(line.track / 4);
            var segments = line.spannerSegments;
            for (var j = 0; j < segments.length && first + j < systems.length; j++) {
                if (segments[j].visible) apply(segments[j], first + j, staff, j);
            }
        }
        for (var seg = curScore.firstSegment(); seg; seg = seg.next) {
            var index = systemAt(seg.tick), row = glyphs[index];
            var digits = {};
            for (var j = 0; j < seg.annotations.length; j++) {
                var el = seg.annotations[j];
                var staff = Math.floor(el.track / 4);
                if (el.type === Element.DYNAMIC) add(parts[index], staff, el);
                // Keep manually moved and below-staff fermatas. Only lift an
                // automatic mark still at the score's own style position.
                if (el.type === Element.FERMATA && numberedStaffSet[staff] && el.autoplace &&
                        el.placement === Placement.ABOVE) {
                    var pos = curScore.style.value("fermataPosAbove");
                    if (pos && Math.abs(el.offset.x - pos.x) < 0.0001 && Math.abs(el.offset.y - pos.y) < 0.0001)
                        add(above[index], staff, el);
                }
                if (el.type === Element.TEMPO_TEXT || el.type === Element.REHEARSAL_MARK
                        || el.type === Element.SYSTEM_TEXT || (el.type === Element.STAFF_TEXT && !isOverlay(el)))
                    add(above[index], staff, el);
                if (el.type !== Element.STAFF_TEXT || !el.visible || !isOverlay(el)) continue;
                if (/^\d+\/\d+/.test(plainText(el.text))) {
                    add(above[index], staff, el);
                    continue;
                }
                numbered[staff] = true;
                add(row, staff, el);
                if (adjustedArticulations && plainText(el.text) === "•") add(noteMarks[index], staff, el);
                // A stack prints separately centred digits (or tied dashes)
                // at the same beat. Grace notes sit to the left of the column.
                if (reserveStackSpace && row && /^[1-7–·]$/.test(plainText(el.text))) {
                    var column = digits[staff] || (digits[staff] = []);
                    var pos = el.offset;
                    if (column.some(function (other) {
                        return Math.abs(pos.x - other.x) < 0.2 && Math.abs(pos.y - other.y) >= 0.75;
                    })) stacks[index][staff] = true;
                    column.push(pos);
                }
            }
            if (seg.segmentType !== Segment.ChordRest) continue;
            for (var track = 0; track < curScore.ntracks; track++) {
                var chord = seg.elementAt(track);
                if (!chord || chord.type !== Element.CHORD) continue;
                var staff = Math.floor(track / 4);
                if (chord.tuplet) add(row, staff, chord.tuplet);
                for (var j = 0; j < chord.articulations.length; j++)
                    add(row, staff, chord.articulations[j]);
                for (var n = 0; n < chord.notes.length; n++) {
                    var note = chord.notes[n];
                    if (note.tieForward && note.tieForward.visible) ties.push(note.tieForward);
                }
            }
        }
        if (adjustedArticulations) adjustedArticulations.forEach(function (mark) {
            add(noteMarks[systemAt(mark.tick)], mark.staff, mark.el);
        });
        var spanners = curScore.spanners;
        var changedDirection = false;
        for (var i = 0; i < spanners.length; i++) {
            var line = spanners[i], staff = Math.floor(line.track / 4);
            if (!line.visible || !numbered[staff]) continue;
            if (line.type === Element.SLUR) {
                if (line.spannerTrack2 >= 0 && Math.floor(line.spannerTrack2 / 4) !== staff) continue;
                if (line.slurDirection !== Direction.UP) {
                    line.slurDirection = Direction.UP;
                    changedDirection = true;
                }
                curves.push(line);
            } else if (line.type === Element.TEXTLINE || line.type === Element.HAIRPIN || line.type === Element.TRILL) {
                var topLine = line.type === Element.TRILL
                        || (line.type === Element.TEXTLINE && plainText(line.beginText).indexOf("⑧") >= 0);
                eachSegment(line, function (segment, index, staff, j) {
                    if (j && topLine && line.type === Element.TEXTLINE && createdLines.length)
                        continuations.push(segment);
                    add(topLine ? above[index] : parts[index], staff, segment);
                });
            }
        }
        curves = curves.concat(ties).filter(function (line) {
            var staff = Math.floor(line.track / 4);
            return numbered[staff] && (line.spannerTrack2 < 0 || Math.floor(line.spannerTrack2 / 4) === staff);
        });
        if (changedDirection) curScore.doLayout(frac(0), frac(-1));
        var raised = {}, checked = 0, gap = 0.32, residual = 0;
        for (var pass = 0; pass < 4; pass++) {
            var moved = false;
            residual = 0;
            checked = 0;
            curves.forEach(function (line, index) {
                eachSegment(line, function (segment, systemIndex, staff, j) {
                    var box = inkBox(segment), top = Infinity;
                    if (!(box.r > box.l)) return;
                    (glyphs[systemIndex][staff] || []).forEach(function (el) {
                        var ink = inkBox(el);
                        // The hook's visible stroke extends beyond its
                        // centreline at the end of a short tie.
                        var edge = el.type === Element.TUPLET ? 0.08 : 0;
                        if (ink.r <= box.l - edge || ink.l >= box.r + edge || !(ink.b > ink.t)) return;
                        if (ink.t < top) top = ink.t;
                    });
                    if (!isFinite(top)) return;
                    checked++;
                    var delta = box.b + gap - top;
                    residual = Math.max(residual, delta);
                    if (pass === 3 || delta < 0.02) return;
                    segment.offset = Qt.point(segment.offset.x, segment.offset.y - delta);
                    raised[index + ":" + j] = line.type === Element.SLUR ? "slur" : "tie";
                    moved = true;
                });
            });
            if (!moved) break;
            curScore.doLayout(frac(0), frac(-1));
        }
        var types = Object.keys(raised).map(function (key) { return raised[key]; });
        report.slurSegmentsRaised = types.filter(function (type) { return type === "slur"; }).length;
        report.tieSegmentsRaised = types.filter(function (type) { return type === "tie"; }).length;
        report.curveSegmentsChecked = checked;
        report.curveClearanceResidual = residual;
        if (residual > 0.05) warn("Curve clearance residual " + residual.toFixed(3) + " sp");

        // Stack the local octave and meter marks above the arc where their
        // boxes actually meet. Include these marks when checking the space
        // to the preceding numbered staff.
        var occupied = systems.map(function () { return {}; });
        curves.forEach(function (line) {
            eachSegment(line, function (segment, index, staff) {
                add(occupied[index], staff, segment);
            });
        });
        var lifted = 0, staffLabels = [];
        var currentRows = musicSystems();
        above.forEach(function (row, index) {
            Object.keys(row).forEach(function (staff) {
                var area = (occupied[index][staff] || []).concat(noteMarks[index][staff] || []);
                // A plain staff text (rit., dolce) also clears the digits'
                // raised accidentals and octave dots it would sit on (J14).
                var labels = row[staff].some(function (el) {
                    return (el.type === Element.STAFF_TEXT && !isOverlay(el)) || el.type === Element.FERMATA;
                });
                var glyphBoxes = labels ? (glyphs[index][staff] || []).map(inkBox) : [];
                if (!area.length && !glyphBoxes.length) return;
                var marks = row[staff].filter(function (o) {
                    return o.type === Element.TEMPO_TEXT || o.type === Element.REHEARSAL_MARK;
                });
                // A tempo mark or rehearsal mark must also clear a meter
                // or octave line that was lifted in front of it.
                row[staff].sort(function (a, b) {
                    function priority(el) {
                        // A curve may lift the rehearsal box or tempo. Settle
                        // staff text against its new position, regardless of
                        // the annotation order in the source score.
                        if (el.type === Element.STAFF_TEXT && !isOverlay(el)) return 2;
                        return el.type === Element.TEXTLINE_SEGMENT || isOverlay(el) ? 0 : 1;
                    }
                    return priority(a) - priority(b);
                });
                var boxes = area.map(inkBox);
                // Clearing a tie can lift an already clear octave continuation
                // into a number. Recheck that obstacle during the final lift.
                var numbers = null;
                row[staff].forEach(function (el) {
                    var box = inkBox(el), top = box.b;
                    var label = el.type === Element.STAFF_TEXT && !isOverlay(el);
                    // Native text survives a rebuild. Starting another lift from
                    // an existing offset can push it into the preceding staff.
                    if (label && /^(rit\.|pizz\.|a tempo)$/.test(plainText(el.text))) {
                        var base = curScore.style.value("staffTextPosAbove");
                        if (!base || !el.autoplace || el.placement !== Placement.ABOVE ||
                                Math.abs(el.offset.x - base.x) > 0.0001 ||
                                Math.abs(el.offset.y - base.y) > 0.0001) {
                            var nearby = boxes.concat(glyphBoxes, marks.map(inkBox));
                            row[staff].forEach(function (item) {
                                if (item.type === Element.TEXTLINE_SEGMENT || item.type === Element.FERMATA)
                                    nearby.push(inkBox(item));
                            });
                            // The inspector reserves 0.17 sp. A smaller warning
                            // threshold leaves room for rounding after save.
                            if (nearby.some(function (other) { return crosses(box, other, 0.1); }))
                                warn("Check positioned text on staff " + (Number(staff) + 1) +
                                     " at tick " + el.parent.tick + ": " + plainText(el.text));
                            return;
                        }
                    }
                    // The tempo text often extends well past the rehearsal
                    // frame. A label can overlap just one of the two.
                    if (label && numbered[staff] && marks.some(function (mark) {
                        var b = inkBox(mark);
                        return box.l < b.r && box.r > b.l;
                    })) {
                        el.autoplace = false;
                        staffLabels.push({el: el, marks: marks});
                    }
                    var against = label ? boxes.concat(glyphBoxes, marks.map(inkBox)) : boxes;
                    if (el.type === Element.FERMATA && numbered[staff]) {
                        // An octave line can be perfectly clear of the notes
                        // yet occupy the space directly above a lifted pause.
                        // Include the lines that did not need to move, too.
                        var octaves = row[staff].filter(function (o) {
                            return o.type === Element.TEXTLINE_SEGMENT;
                        });
                        against = boxes.concat(glyphBoxes, octaves.map(inkBox));
                    }
                    if (continuations.indexOf(el) >= 0) {
                        if (!numbers) numbers = systemNumbers(currentRows[index], Number(staff))
                                .map(function (entry) { return entry.box; });
                        against = against.concat(numbers);
                    }
                    // Settle: a lifted label may meet the next mark above.
                    for (var settle = 0; settle < 4; settle++) {
                        // The vertical hook has a 0.08 sp stroke. Its centre
                        // can just miss a slur while its edge clips the arc.
                        var edge = el.type === Element.TEXTLINE_SEGMENT ? 0.04 : 0;
                        var before = top, probe = {l: box.l - edge, r: box.r + edge, t: box.t + top - box.b, b: top};
                        against.forEach(function (other) {
                            if (crosses(probe, other, gap)) top = Math.min(top, other.t - gap);
                        });
                        if (top === before) break;
                    }
                    if (top >= box.b - 0.02) return;
                    var dy = top - box.b;
                    el.offset = Qt.point(el.offset.x, el.offset.y + dy);
                    boxes.push({l: box.l, r: box.r, t: box.t + dy, b: top});
                    add(occupied[index], staff, el);
                    lifted++;
                });
            });
        });
        if (lifted || staffLabels.length) curScore.doLayout(frac(0), frac(-1));
        // Disabling autoplace rebases offsets. Measure again against the
        // final tempo and rehearsal frame, including its border.
        for (var pass = 0; pass < 2 && staffLabels.length; pass++) {
            var moved = false;
            staffLabels.forEach(function (item) {
                var el = item.el, box = inkBox(el), dy = 0;
                item.marks.forEach(function (mark) {
                    var frame = inkBox(mark);
                    if (crosses(box, frame, 0.65)) dy = Math.min(dy, frame.t - 0.65 - box.b);
                });
                if (dy >= -0.01) return;
                el.offset = Qt.point(el.offset.x, el.offset.y + dy);
                moved = true;
            });
            if (!moved) break;
            curScore.doLayout(frac(0), frac(-1));
        }
        var cursor = curScore.newCursor(), widened = 0, stackGaps = [];
        // Layout can replace the system wrappers after a page is rebuilt.
        var laidOut = Array.prototype.filter.call(curScore.systems, function (s) { return !!s.firstMeasure; });
        laidOut.forEach(function (system) {
            var index = systemAt(system.firstMeasure.tick.ticks);
            for (var staff = 1; staff < curScore.nstaves; staff++) {
                if (!numbered[staff] || !numbered[staff - 1]) continue;
                var aroundStack = stacks[index][staff] || stacks[index][staff - 1];
                var lower = (occupied[index][staff] || []).concat((above[index][staff] || []).filter(function (el) {
                    return el.type === Element.STAFF_TEXT && !isOverlay(el);
                }));
                var upper = (glyphs[index][staff - 1] || []).concat(parts[index][staff - 1] || [], occupied[index][staff - 1] || []);
                var extra = 0;
                lower.forEach(function (item) {
                    var box = inkBox(item);
                    upper.forEach(function (el) {
                        var ink = inkBox(el);
                        if (crosses(ink, box, gap)) extra = Math.max(extra, ink.b + gap - box.t);
                    });
                });
                if (adjustedArticulations) {
                    var upperMarks = noteMarks[index][staff - 1] || [];
                    var lowerMarks = noteMarks[index][staff] || [];
                    lowerMarks.forEach(function (item) {
                        var box = inkBox(item);
                        upper.forEach(function (el) {
                            var ink = inkBox(el);
                            if (crosses(ink, box, gap)) extra = Math.max(extra, ink.b + gap - box.t);
                        });
                    });
                    var lowerInk = (glyphs[index][staff] || []).concat(above[index][staff] || [], lower).map(inkBox);
                    upperMarks.forEach(function (item) {
                        var box = inkBox(item);
                        lowerInk.forEach(function (ink) {
                            if (crosses(box, ink, gap)) extra = Math.max(extra, box.b + gap - ink.t);
                        });
                    });
                }
                var stackExtra = 0;
                if (aroundStack) {
                    // Reserve a little more between parts where ink faces
                    // the stacked row, using a minimum so reruns don't add space.
                    var allLower = lower.concat(glyphs[index][staff] || [], above[index][staff] || []);
                    var allUpper = upper.concat(above[index][staff - 1] || []);
                    var upperInk = allUpper.map(inkBox);
                    allLower.forEach(function (el) {
                        var box = inkBox(el);
                        upperInk.forEach(function (ink) {
                            if (ink.r <= box.l || ink.l >= box.r || ink.b <= ink.t || box.b <= box.t) return;
                            stackExtra = Math.max(stackExtra, ink.b + 1.05 - box.t);
                        });
                    });
                }
                if (Math.max(extra, stackExtra) < 0.08) continue;
                var previous = system.firstMeasure.vspacerUp(staff);
                var gapBefore = system.bbox(staff).y - system.bbox(staff - 1).y;
                var oldSpace = previous ? previous.space : 0;
                var spacer = widenNumberedStaffGap(system, staff, Math.max(extra, stackExtra), cursor);
                if (!spacer) continue;
                if (stackExtra > extra) {
                    var required = extra >= 0.08 ? gapBefore + Math.ceil(extra * 10) / 10 : oldSpace;
                    stackGaps.push({spacer: spacer, tick: system.firstMeasure.tick.ticks,
                                    base: Math.max(oldSpace, required)});
                } else {
                    widened++;
                }
            }
        });
        if (widened || stackGaps.length) curScore.doLayout(frac(0), frac(-1));
        report.curveNeighborMarksRaised = lifted;
        report.curveStaffGapsWidened = widened;
        if (pageCount < curScore.pages.length && openingLast > openingPageEnd())
            keepOpeningPage(openingLast, pageCount);
        report.stackedStaffGapsWidened = fitStaffPadding(originalPages, stackGaps);
    }

    function numberedPageEnds() {
        return Array.prototype.map.call(curScore.pages, function (page) {
            for (var i = page.systems.length - 1; i >= 0; i--) {
                var last = page.systems[i].lastMeasure;
                if (last) return last.tick.ticks;
            }
            return -1;
        });
    }

    // Reclaim a little inter-system space when newly cleared note marks
    // displace a system. Keep the change only if all page breaks are restored.
    function keepArticulationPagination(originalPages) {
        if (curScore.pages.length <= originalPages.length) return;
        var style = curScore.style, minimum = Number(style.value("minSystemDistance"));
        for (var step = 1; step <= 5; step++) {
            var candidate = minimum - step / 10;
            if (candidate < 4) break;
            style.setValue("minSystemDistance", candidate);
            curScore.doLayout(frac(0), frac(-1));
            var actual = numberedPageEnds();
            if (actual.length === originalPages.length && actual.every(function (end, i) {
                return end === originalPages[i];
            })) {
                report.systemDistanceRecovered = step / 10;
                return;
            }
        }
        style.setValue("minSystemDistance", minimum);
        curScore.doLayout(frac(0), frac(-1));
    }

    // Keep the original page breaks when optional breathing room would
    // push a system onto a page of its own. Preserve required clearance.
    function fitStaffPadding(originalPages, gaps) {
        var retained = gaps.length;
        if (!retained) return 0;
        var actual = numberedPageEnds();
        for (var page = 0; page < originalPages.length; page++) {
            if (actual[page] === originalPages[page]) continue;
            var start = page ? originalPages[page - 1] : -1;
            var edits = gaps.filter(function (edit) {
                return edit.tick > start && edit.tick <= originalPages[page];
            });
            if (!edits.length) break;
            edits.forEach(function (edit) {
                if (edit.base > 0) edit.spacer.space = edit.base;
                else removeElement(edit.spacer);
            });
            retained -= edits.length;
            curScore.doLayout(frac(0), frac(-1));
            actual = numberedPageEnds();
            if (actual[page] !== originalPages[page]) break;
        }
        return retained;
    }

    function openingPageEnd() {
        if (!curScore.pages.length) return -1;
        var systems = curScore.pages[0].systems;
        for (var i = systems.length - 1; i >= 0; i--) {
            var last = systems[i].lastMeasure;
            if (last) return last.tick.ticks;
        }
        return -1;
    }

    // A small rise on the opening system can push a single system past
    // the following explicit page break. Give it room from the unused
    // title-frame space if the original opening page can still fit.
    function keepOpeningPage(last, pageCount) {
        var frame = curScore.firstMeasure && curScore.firstMeasure.prev;
        if (!frame || frame.type !== Element.VBOX || !frame.boxAutoSize) return;
        var height = frame.boxHeight, labels = [];
        for (var i = 0; i < frame.elements.length; i++) {
            var element = frame.elements[i];
            if (element.type === Element.LAYOUT_BREAK) continue;
            if (element.type !== Element.TEXT) return;
            if (element.visible) labels.push(element);
        }
        if (!labels.length) return;
        function labelsClear() {
            var boxes = labels.map(inkBox);
            return !boxes.some(function (a, i) {
                return boxes.slice(i + 1).some(function (b) {
                    return a.l < b.r && a.r > b.l && a.t < b.b + 0.3 && a.b > b.t - 0.3;
                });
            });
        }
        for (var amount = 0.5; amount <= Math.min(2, height - 1); amount += 0.5) {
            frame.boxHeight = height - amount;
            curScore.doLayout(frac(0), frac(-1));
            if (curScore.pages.length === pageCount && openingPageEnd() === last && labelsClear()) {
                report.curveOpeningFrameTrim = amount;
                return;
            }
        }
        frame.boxHeight = height;
        curScore.doLayout(frac(0), frac(-1));
    }

    function existingArticulationRows() {
        var rows = [];
        for (var seg = curScore.firstSegment(); seg; seg = seg.next) {
            if (seg.segmentType !== Segment.ChordRest) continue;
            var staves = {};
            for (var j = 0; j < seg.annotations.length; j++) {
                var el = seg.annotations[j];
                if (!el.visible || el.type !== Element.STAFF_TEXT || !isOverlay(el)) continue;
                if (!/^[0-7xX]$/.test(plainText(el.text))) continue;
                var staff = Math.floor(el.track / 4);
                var row = staves[staff] || (staves[staff] = {staffIdx: staff, seg: seg, arts: []});
                if (isStaccatoText(el)) row.arts.push(el);
            }
            Object.keys(staves).forEach(function (staff) {
                var row = staves[staff], first = row.staffIdx * 4;
                for (var voice = 0; voice < 4; voice++) {
                    var chord = seg.elementAt(first + voice);
                    if (!chord || chord.type !== Element.CHORD) continue;
                    for (var j = 0; j < chord.articulations.length; j++)
                        if (chord.articulations[j].visible) row.arts.push(chord.articulations[j]);
                }
                if (row.arts.length) rows.push(row);
            });
        }
        return rows;
    }

    function centreArticulations(existing) {
        var rows = existing ? existingArticulationRows() : numberedChords.map(function (c) {
            var arts = c.staccato ? [c.staccato] : [];
            for (var j = 0; j < c.chord.articulations.length; j++)
                if (c.chord.articulations[j].visible) arts.push(c.chord.articulations[j]);
            return {seg: c.chord.parent, staffIdx: c.staffIdx, arts: arts};
        });
        // Turning autoplace off changes an articulation's base (a hidden
        // staccato no longer stacks it), so measure and correct twice.
        var moved = 0, updated = [];
        for (var pass = 0; pass < 2; pass++) {
            var adjusted = centreArticulationsOnce(rows, existing, updated);
            if (pass === 0) moved = adjusted;
            if (!adjusted) break;
            curScore.doLayout(frac(0), frac(-1));
        }
        report.articulationsCentred = moved;
        return updated;
    }

    function centreArticulationsOnce(rows, existing, updated) {
        var moved = 0;
        rows.forEach(function (row) {
            if (!row.arts.length) return;
            var ann = row.seg.annotations, first = row.staffIdx * 4, ref, ink = [];
            for (var k = 0; k < ann.length; k++) {
                var el = ann[k];
                if (el.type !== Element.STAFF_TEXT || !el.visible || !isOverlay(el)
                        || el.track < first || el.track >= first + 4 || isStaccatoText(el)) continue;
                var label = plainText(el.text), box = inkBox(el);
                if (!ref && /^[0-7xX–]$/.test(label) && Math.abs(el.fontSize - 7) >= 0.08) ref = box;
                if (/^[0-7xX–•♭♯♮𝄪𝄫]$/u.test(label)) ink.push(box);
            }
            if (!ref) return;
            var centre = (ref.l + ref.r) / 2;
            // Include the whole stack after dot spacing. A raised upper
            // numeral needs clearance even when its own dot is below it.
            var top = ink.reduce(function (y, b) { return Math.min(y, b.t); }, ref.t);
            var floor = top - 0.3;
            if (existing) row.arts.sort(function (a, b) { return inkBox(b).b - inkBox(a).b; });
            for (var i = 0; i < row.arts.length; i++) {
                var a = row.arts[i], b = inkBox(a);
                var dx = centre - (b.l + b.r) / 2;
                var dy = existing ? Math.min(0, floor - b.b) : floor - b.b;
                floor = b.t + dy - 0.15;
                if (Math.abs(dx) < 0.005 && Math.abs(dy) < 0.01) continue;
                a.autoplace = false;
                a.offset = Qt.point(a.offset.x + dx, a.offset.y + dy);
                if (existing) updated.push({el: a, staff: row.staffIdx, tick: row.seg.tick});
                moved++;
            }
        });
        return moved;
    }

    // Numbered-edition spacing by ensemble size, from the validated
    // numbered layouts in layouts/summer/*_Numbered.mss (solo and duet 7.6,
    // quartet and larger 6.1). Vertical spread stays off: staff editions
    // often enable it, and a short page would then stretch the one-line
    // numbered staves apart to fill the page.
    function spacingValues(numberedStaves, chordAtBottom, fullQuintet, rebuild) {
        var dist = numberedStaves >= 4 ? 6.1 : 7.6;
        var dense = numberedStaves >= 4;
        var values = {
            minMeasureWidth: curScore.metaTag("jianpuRowLayout") === "1" ? 19 : (fullQuintet ? 18.5 : 26), measureSpacing: 2.0, minNoteDistance: 0.55,
            barNoteDistance: 2.2, noteBarDistance: 2.5, spacingDensity: 1.5,
            // Keep the ending at its natural width when the final system is short.
            smallNoteMag: 0.6, lastSystemFillLimit: 1, startBarlineSingle: true,
            tieMaxShoulderHeight: 1.2, tieMidWidth: 0.15,
            enableVerticalSpread: false, maxPageFillSpread: 0,
            minStaffSpread: 6.5, maxStaffSpread: 6.5, maxAkkoladeDistance: 6.5,
            minSystemSpread: 8.5, maxSystemSpread: 32,
            dynamicsFontSize: dense ? 9 : 10,
            showHeader: true, oddHeaderC: "$:workTitle:", evenHeaderC: "$:workTitle:",
            oddHeaderR: "", evenHeaderL: ""
        };
        // These defaults are for the first conversion. A rebuild can follow
        // a verified spacing adjustment and should keep that edition's gaps.
        if (!rebuild) {
            values.staffDistance = dist;
            values.akkoladeDistance = dist;
            // A bottom Chord staff needs clearance below its chord names.
            values.minSystemDistance = (dense ? 5.4 : 7) + (chordAtBottom ? 3 : 0);
            values.maxSystemDistance = fullQuintet ? 18 : (dense ? 8.9 : 10) + (chordAtBottom ? 3 : 0);
            values.staffUpperBorder = 7;
            values.staffLowerBorder = 7;
        }
        return values;
    }

    function applyStyle(numberedStaves, chordAtBottom, fullQuintet, rebuild) {
        var s = curScore.style;
        // A five-part numbered score can justify its systems up to the
        // regular-page gap without stretching a partial last page to the footer.
        if (fullQuintet && !rebuild) s.setValue("spatium", 1.2 * 1200 / 25.4);
        var values = spacingValues(numberedStaves, chordAtBottom, fullQuintet, rebuild);
        for (var k in values) {
            try { s.setValue(k, values[k]); } catch (e) { warn("style " + k + ": " + e); }
        }
    }

    // J15. Only recompose a standard title frame. Respect unrelated
    // frames, and reuse the thin rule on scores which already have one.
    function layoutTitle() {
        var frame = curScore.firstMeasure && curScore.firstMeasure.prev;
        if (!frame || frame.type !== Element.VBOX) return;
        curScore.doLayout(frac(0), frac(-1));
        var title = null, subtitle = null, credits = [], rule = null, pictures = [];
        for (var i = 0; i < frame.elements.length; i++) {
            var el = frame.elements[i];
            if (!el.visible || el.type === Element.LAYOUT_BREAK) continue;
            if (el.type === Element.IMAGE) {
                if (el.bbox.width > frame.bbox.width * 0.8 && el.bbox.height < 1) rule = el;
                else if (el.bbox.width > frame.bbox.width * 0.45 && el.bbox.height > 5) pictures.push(el);
                else return;
            } else if (el.type !== Element.TEXT) return;
            else if (isOverlay(el) && /^─+$/.test(plainText(el.text))) rule = el;
            else if (el.subStyle === Tid.TITLE && !title) title = el;
            else if (el.subStyle === Tid.SUBTITLE && !subtitle) subtitle = el;
            else if (el.subStyle === Tid.COMPOSER || el.subStyle === Tid.POET) credits.push(el);
            else return;
        }
        if (!title || !plainText(title.text).trim() || !(frame.bbox.width > 0)) return;
        var width = frame.bbox.width, y = 2.7;
        var oldTitleY = title.offset.y, oldSubtitleY = subtitle ? subtitle.offset.y : 0;
        var scale = frame.boxHeight > 0 && frame.bbox.height > 0 ?
                    frame.boxHeight / frame.bbox.height : curScore.style.value("spatium") / (1200 * 1.75 / 25.4);
        function place(el, right, top) {
            // Frame position and paragraph alignment are independent in 4.7.
            if (typeof el.position === "number") el.position = right ? 1 : 0;
            el.align = (right ? Align.RIGHT : Align.LEFT) | Align.TOP;
            el.offset = Qt.point(0, top);
            return top + el.bbox.height;
        }
        var bottom = place(title, false, y), right = y, lower = [];
        credits.forEach(function (el) {
            if (subtitle && credits.length > 1 && Math.abs(el.offset.y - oldSubtitleY) < 0.3
                    && el.offset.y > oldTitleY + 4) {
                lower.push(el);
                return;
            }
            if (el.bbox.width + title.bbox.width + 2 > width) right = Math.max(right, bottom + 0.4);
            right = place(el, true, right) + 0.25;
        });
        var split = Math.max(bottom, right) + 0.65;
        if (!rule) {
            rule = newElement(Element.TEXT);
            rule.text = "──────────";
            frame.add(rule);
            rule.align = Align.LEFT | Align.TOP;
            rule.fontSize = 9;
            rule.fontFace = "FreeSans";
            rule.color = overlayColor;
            curScore.doLayout(frac(0), frac(-1));
            var unit = rule.bbox.width / 10;
            if (unit > 0) rule.text = Array(Math.floor(width / unit) + 1).join("─");
        }
        rule.offset = Qt.point(0, split);
        bottom = right = split + rule.bbox.height + 0.65;
        if (subtitle) bottom = place(subtitle, false, bottom);
        lower.forEach(function (el) {
            if (el.bbox.width + subtitle.bbox.width + 2 > width) right = Math.max(right, bottom + 0.4);
            right = place(el, true, right) + 0.25;
        });
        pictures.forEach(function (image) { image.visible = false; });
        frame.boxAutoSize = false;
        frame.boxHeight = (Math.max(bottom, right) + 0.75) * scale;
        curScore.doLayout(frac(0), frac(-1));
        report.titleRule = true;
    }

    // Numbered staves show register with octave dots only: keep native
    // ottavas for playback, hide their graphics (J20).
    function hideOttavas(staffIdx) {
        var sp = curScore.spanners, first = staffIdx * 4;
        for (var i = 0; i < sp.length; i++)
            if (sp[i].type === Element.OTTAVA && sp[i].track >= first && sp[i].track < first + 4)
                sp[i].visible = false;
    }

    // Dynamics, chord symbols and ties on a numbered staff.
    // Staccato (SymId articStaccatoAbove/Below in MuseScore 4.7; names are
    // translated with the UI language, so the numbers are the fallback).
    function isStaccato(a) {
        var id = Number(a.symbol);
        return id === 623 || id === 624 || /^staccato (above|below)$/i.test(a.subtypeName());
    }

    // J08c (D131): a numbered staccato is a small x above the digit. The
    // native mark stays for playback, hidden; centreArticulations() puts
    // the x where the dot would be.
    function staccatoMark(cursor, staffIdx, chord) {
        var arts = chord.articulations, found = false;
        for (var i = 0; i < arts.length; i++)
            if (isStaccato(arts[i])) { arts[i].visible = false; found = true; }
        // With an accent too, only the accent shows: the small x and > would
        // touch, and the staccato still plays (D132).
        if (!found || hasAccent(chord) || !cursorAt(cursor, staffIdx, chord.parent.tick)) return null;
        return addText(cursor, {text: "x", size: 8, family: "Avenir Next", x: 0.6, y: -3, baseline: true});
    }

    function placeMarkings(staffIdx, role, rebuild) {
        var saved = {};
        if (role === "chord" && rebuild) {
            try { saved = JSON.parse(curScore.metaTag("jianpuChordDynamics") || "{}") || {}; } catch (e) {}
        }
        var first = staffIdx * 4, last = first + 3, cursor = curScore.newCursor();
        for (var seg = curScore.firstSegment(); seg; seg = seg.next) {
            var ann = seg.annotations;
            for (var i = 0; i < ann.length; i++) {
                var a = ann[i];
                if (a.track < first || a.track > last) continue;
                if (a.type === Element.HARMONY && role === "chord") {
                    // Shown as a centred overlay under its x/X (J10); the
                    // native symbol keeps the data and is the rebuild source.
                    a.visible = false;
                } else if (a.type === Element.DYNAMIC) {
                    if (!a.visible) continue;
                    var manual = role === "chord" && rebuild && manualChordDynamic(a, saved);
                    if (!manual) {
                        a.placement = Placement.BELOW;
                        a.autoplace = false;
                        a.offset = Qt.point(0, role === "chord" ? 4.6 : 3.0);
                    }
                    numberedDynamics.push({el: a, key: staffIdx + ":" + seg.parent.tick.ticks, chord: role === "chord",
                                           manual: manual, measure: seg.parent});
                }
                // Tempo and rehearsal marks: raiseSystemMarks().
            }
            if (seg.segmentType !== Segment.ChordRest) continue;
            var el = seg.elementAt(first);
            if (!el || el.type !== Element.CHORD) continue;
            numberedChords.push({chord: el, staffIdx: staffIdx,
                                 staccato: role === "chord" ? null : staccatoMark(cursor, staffIdx, el)});
            var chordArc = false;
            for (var n = 0; n < el.notes.length; n++) {
                var tie = el.notes[n].tieForward;
                if (!tie) continue;
                var next = tie.endNote ? tie.endNote.parent : null;
                // A tied continuation shown as an extension dash has no arc (J06).
                var bar = next ? next.parent.parent : null;
                var rel = next ? next.parent.tick - bar.tick.ticks : -1;
                // No arc where the continuation is a dash or a dot (J06, J07).
                var kind = next ? Core.continuationKind(rel, next.globalDuration.ticks,
                                  bar.timesigNominal.numerator, bar.timesigNominal.denominator, el.globalDuration.ticks) : "digit";
                var dashTarget = kind !== "digit";
                // Every written pitch keeps its own tie chain (J21); the upper
                // note of a ⑧ dyad is not written, so its tie stays hidden.
                var octaveUpper = profile.octaveShorthand && el.notes.length === 2
                        && Math.abs(el.notes[0].pitch - el.notes[1].pitch) === 12
                        && el.notes[n].pitch === Math.max(el.notes[0].pitch, el.notes[1].pitch);
                // A Chord attack prints one x/X however many reeds sound:
                // one arc from its first tied reed (J09a).
                tie.visible = !dashTarget && (role === "chord" ? !chordArc : !octaveUpper);
                if (tie.visible) chordArc = true;
                tie.slurDirection = Direction.UP;
                if (tie.visible) createdTies.push(tie);
            }
        }
    }

    // Studio uses staff lines to derive diatonic neighbours in playback.
    // A transparent anchor on line zero must not move an ornament's pitch.
    function trillRanges(staffIdx) {
        var ranges = [], spans = curScore.spanners;
        for (var i = 0; i < spans.length; i++) {
            var line = spans[i];
            if (line.type !== Element.TRILL || Math.floor(line.track / 4) !== staffIdx) continue;
            var start = line.spannerTick.ticks;
            ranges.push({track: line.track, start: start, end: start + line.spannerTicks.ticks});
        }
        return ranges;
    }

    function usesNativeLines(chord, tick, trills) {
        for (var a = 0; a < chord.articulations.length; a++)
            if (chord.articulations[a].type === Element.ORNAMENT) return true;
        for (var i = 0; i < trills.length; i++)
            if (trills[i].track === chord.track && tick >= trills[i].start && tick < trills[i].end) return true;
        return false;
    }

    function hideNative(staffIdx, measure, trills) {
        var track = staffIdx * 4;
        for (var seg = measure.firstSegment; seg; seg = seg.nextInMeasure) {
            // Mid-score time-signature changes are real elements, not
            // generated ones; numbered staves show their own small label.
            if (seg.segmentType === Segment.TimeSig) {
                var ts = seg.elementAt(track);
                if (ts) ts.visible = false;
                continue;
            }
            if (seg.segmentType !== Segment.ChordRest) continue;
            // Time signatures drawn as symbols for the staff edition (e.g. an
            // additive 5/4+4/4): hidden here; the label text carries them.
            var anns = seg.annotations;
            for (var a = 0; a < anns.length; a++)
                if (anns[a].track >= track && anns[a].track < track + 4 && timeSigGlyph(anns[a]) !== null)
                    anns[a].visible = false;
            for (var v = 0; v < 4; v++) {
                var el = seg.elementAt(track + v);
                if (!el || isOverlay(el)) continue;
                // Tuplet bracket and number sit above their digits (J23);
                // only voice 1 keeps a visible bracket.
                if (el.tuplet || (el.type === Element.CHORD && (el.graceNotesBefore || []).length)) {
                    var start = measure.tick.ticks;
                    irregularBars[start] = Math.min(irregularBars[start] === undefined ? Infinity : irregularBars[start], seg.tick - start);
                }
                if (el.tuplet) {
                    el.tuplet.direction = Direction.UP;
                    if (v > 0) el.tuplet.visible = false;
                }
                if (el.type === Element.CHORD) {
                    el.noStem = true;
                    el.beamMode = Beam.NONE;
                    el.small = true;
                    var nativeLines = usesNativeLines(el, seg.tick, trills);
                    for (var i = 0; i < el.notes.length; i++) {
                        var n = el.notes[i];
                        if (nativeLines && n.fixed && n.fixedLine === 0 && !report.fixedOrnamentWarning) {
                            report.fixedOrnamentWarning = true;
                            warn("An ornament or trill uses an existing fixed line 0. Check playback against the original staff score and reconvert from it if needed.");
                        }
                        // Existing fixed lines can encode the diatonic
                        // intervals MuseScore uses to play trills.
                        if (!n.fixed && !nativeLines) {
                            n.fixed = true;
                            n.fixedLine = 0;
                        }
                        // One transparent anchor per segment keeps spacing.
                        n.visible = (v === 0 && i === 0);
                        n.color = "#00ffffff";
                        if (n.accidental) n.accidental.visible = false;
                        for (var d = 0; d < n.dots.length; d++) n.dots[d].visible = false;
                    }
                    var graces = el.graceNotesBefore || [];
                    for (var g = 0; g < graces.length; g++) {
                        graces[g].noStem = true;
                        for (var gn = 0; gn < graces[g].notes.length; gn++) {
                            graces[g].notes[gn].visible = false;
                            if (graces[g].notes[gn].accidental) graces[g].notes[gn].accidental.visible = false;
                        }
                    }
                } else if (el.type === Element.REST) {
                    el.color = "#00ffffff";
                    // The API exposes no rest NoteDots; an invisible rest keeps
                    // its spacing and hides the native dot too (J22).
                    if (v > 0 || durationParts(el.duration.ticks).dots) el.visible = false;
                }
            }
            seg.leadingSpace = (seg.tick - measure.tick.ticks) % 480 === 0 ? 0.75 : 0.4;
        }
    }

    // The numbered staff type, on the bar-1 staff-type change: reuse one that
    // exists (e.g. HarpScore Ensemble's one-line Chord rhythm staff, which is
    // visible and has stems) instead of leaving it in charge.
    function configureStaff(staffIdx, rebuild) {
        var st = staffTypeChange(staffIdx);
        if (!st) {
            st = newElement(Element.STAFFTYPE_CHANGE);
            var c = curScore.newCursor();
            c.staffIdx = staffIdx; c.voice = 0; c.rewind(Cursor.SCORE_START);
            c.add(st);
        }
        st.staffLines = 1;
        st.staffInvisible = true;
        st.staffStemless = true;
        st.staffShowLedgerlines = false;
        st.staffGenClef = false;
        st.staffGenKeysig = false;
        st.staffGenTimesig = false;
        var staff = curScore.staves[staffIdx];
        // MuseScore's one-line defaults (0, 0): any other value here stops
        // the span at this staff, leaving a separate stub on every row.
        staff.staffBarlineSpanFrom = 0;
        staff.staffBarlineSpanTo = 0;
        // Connect barlines through the system (J14), except below the last staff.
        staff.staffBarlineSpan = staffIdx < curScore.nstaves - 1 ? 1 : 0;
        // Staff-edition extra space does not apply to a newly numbered staff.
        if (!rebuild) {
            staff.staffUserdist = 0;
            // A fixed staff-edition spacer would override the measured
            // clearance of the new one-line rows.
            for (var bar = curScore.firstMeasure; bar; bar = bar.nextMeasure) {
                var down = bar.vspacerDown(staffIdx);
                if (down && numberedStaffSet[staffIdx + 1]) removeElement(down);
            }
        }
    }

    // Chord symbols of a numbered chord part, centred directly under the
    // x/X digit at the prototype's label baseline (J10).
    function tightenExistingChordAccidentals() {
        var updated = 0;
        for (var segment = curScore.firstSegment(); segment; segment = segment.next) {
            for (var i = 0; i < segment.annotations.length; i++) {
                var el = segment.annotations[i];
                if (el.type !== Element.STAFF_TEXT || !el.visible || !isOverlay(el)) continue;
                var raw = String(el.text || ""), label = Core.chordSymbolText(raw);
                if (!/^[A-G]/.test(label) || !/[♯♭]/.test(label) || raw.indexOf("FreeSans") >= 0) continue;
                el.text = Core.chordSymbolMarkup(label);
                updated++;
            }
        }
        curScore.doLayout(frac(0), frac(-1));
        report.chordAccidentalsTightened = updated;
    }

    function chordNames(staffIdx, measure) {
        var items = [], first = staffIdx * 4;
        for (var seg = measure.firstSegment; seg; seg = seg.nextInMeasure) {
            var ann = seg.annotations;
            for (var i = 0; i < ann.length; i++) {
                var a = ann[i];
                if (a.type !== Element.HARMONY || a.track < first || a.track > first + 3) continue;
                var label = Core.chordSymbolText(a.text);
                if (label) items.push({tick: seg.tick - measure.tick.ticks, kind: "chordName", text: label,
                                       x: 0.6, y: chordNameY, size: 9, family: "Avenir Next", baseline: true});
            }
        }
        return items;
    }

    function staffTypeChange(staffIdx) {
        var m = curScore.firstMeasure;
        var els = m ? m.elements : [];
        for (var i = 0; i < els.length; i++)
            if (els[i].type === Element.STAFFTYPE_CHANGE && els[i].staff && els[i].staff.idx === staffIdx) return els[i];
        return null;
    }

    // ----------------------------------------------------------------- run

    function convertStaff(staffIdx, role, firstNumbered) {
        var staff = curScore.staves[staffIdx];
        var info = {staff: staffIdx + 1, role: role, removed: clearOverlays(staffIdx), measures: 0, items: 0, lines: 0, octaveLines: 0};
        currentDynamic = 80;
        anchorVoiceFor[staffIdx] = freeAnchorVoice(staffIdx);
        configureStaff(staffIdx, info.removed > 0);
        var cursor = curScore.newCursor();
        var lastSig = "", run = null, trills = trillRanges(staffIdx);
        var closeRun = function () {
            if (run && addLine(cursor, staffIdx, run.start, run.end - run.start, -2.75, "octave")) info.octaveLines++;
            run = null;
        };
        var chordStats = role === "chord" ? chordAttackStats(staff, staffIdx, role) : {weakest: null, accents: false};
        currentDynamic = 80;
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) {
            var data = readMeasure(staff, staffIdx, m, role);
            data.weakestVelocity = chordStats.weakest;
            data.accentMode = chordStats.accents;
            var plan = Core.planStaffMeasure(data, role, profile);
            if (plan.mode === "rows") info.twoRowBars = (info.twoRowBars || 0) + 1;
            if (plan.mode === "merged") info.mergedBars = (info.mergedBars || 0) + 1;
            plan.warnings.forEach(function (w) { warn("staff " + (staffIdx + 1) + " measure " + m.no + ": " + w); });
            var sig = symbolTimeSig(m, staffIdx) || Core.timeSigLabel(data.num, data.den);
            if (firstNumbered && sig !== lastSig)
                plan.items.push({tick: 0, kind: "timesig", text: sig, x: -3.4, y: -1.6, size: 9, family: "Avenir Next"});
            lastSig = sig;
            if (role === "chord") chordNames(staffIdx, m).forEach(function (it) { plan.items.push(it); });
            var accidental = null;
            plan.items.forEach(function (item) {
                var at = data.tick + item.tick, fl = null;
                var ok = cursorAt(cursor, staffIdx, at);
                if (!ok) {
                    fl = floatAnchor(cursor, staffIdx, at);
                    ok = !!fl;
                    if (!ok) warn("staff " + (staffIdx + 1) + " measure " + m.no + ": no position for " + item.kind + " at tick " + item.tick + ", skipped");
                }
                if (ok) {
                    var made = addText(cursor, item);
                    if (accidental && (item.kind === "digit" || item.kind === "grace"))
                        accidentalPairs.push({mark: accidental, digit: made, label: item.text});
                    accidental = item.kind === "accidental" || item.kind === "graceAccidental" ? made : null;
                    if (fl) { fl.el = made; fl.x = item.x; floatingTexts.push(fl); info.floated = (info.floated || 0) + 1; }
                    else if (spacedKinds[item.kind]) createdTexts.push({text: made, seg: cursor.segment, staffIdx: staffIdx, lane: item.kind === "chordName" ? 1 : 0});
                    if (item.kind !== "timesig") inkTexts.push({el: made, key: staffIdx + ":" + data.tick, kind: item.kind, tick: at});
                    else timeSigTexts.push({el: made, staffIdx: staffIdx});
                    info.items++;
                } else {
                    accidental = null;
                }
            });
            plan.lines.forEach(function (line) {
                if (addLine(cursor, staffIdx, data.tick + line.start, line.end - line.start, line.y, "underline")) info.lines++;
            });
            // ⑧ ranges: consecutive octave dyads, continued across bars.
            plan.events.forEach(function (ev) {
                var at = data.tick + ev.tick;
                if (ev.octavePair) {
                    // The line covers the whole last dyad, up to its end.
                    if (!run) run = {start: at, end: at + ev.dur};
                    run.end = at + ev.dur;
                } else if (!ev.rest) {
                    // Rests inside a ⑧ passage keep the range open; the next
                    // single-pitch or other note ends it.
                    closeRun();
                }
            });
            hideNative(staffIdx, m, trills);
            info.measures++;
        }
        closeRun();
        placeMarkings(staffIdx, role, info.removed > 0);
        hideOttavas(staffIdx);
        report.staves.push(info);
    }

    // Chord-part attack statistics for x/X (J09): the weakest velocity, and
    // whether the part marks accents at all.
    function chordAttackStats(staff, staffIdx, role) {
        var low = null, accents = false;
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) {
            var data = readMeasure(staff, staffIdx, m, role);
            data.events.forEach(function (ev) {
                if (ev.rest || ev.tieIn) return;
                if (ev.accent) accents = true;
                if (ev.velocity !== null) low = low === null ? ev.velocity : Math.min(low, ev.velocity);
            });
        }
        return {weakest: low, accents: accents};
    }

    // A time-signature glyph placed as a Symbol: its digit or "+", else null.
    // subtypeName() is translated with the UI language; the SymId numbers
    // (MuseScore 4.7: timeSig0 = 2725 ... timeSig9 = 2734, timeSigPlus =
    // 2776) are the fallback.
    function timeSigGlyph(e) {
        if (e.type !== Element.SYMBOL) return null;
        var m = /(?:time\s*signature|拍號|拍子記號)\s*([0-9+])\s*$/i.exec(e.subtypeName());
        if (m) return m[1];
        var id = Number(e.symbol);
        if (id >= 2725 && id <= 2734) return String(id - 2725);
        if (id === 2776) return "+";
        return null;
    }

    // An additive time signature drawn with timeSig symbols, read back as
    // text ("5/4+4/4"): numerators sit above denominators, columns by x.
    function symbolTimeSig(measure, staffIdx) {
        var cols = [], first = staffIdx * 4;
        for (var seg = measure.firstSegment; seg; seg = seg.nextInMeasure) {
            var ann = seg.annotations;
            for (var a = 0; a < ann.length; a++) {
                var e = ann[a], glyph = timeSigGlyph(e);
                if (glyph === null || e.track < first || e.track >= first + 4) continue;
                cols.push({x: e.offset.x, y: e.offset.y, name: glyph === "+" ? "Plus" : glyph});
            }
            if (cols.length) break;
        }
        if (!cols.length) return null;
        // Columns: glyphs within 0.6 sp horizontally; numerator above.
        cols.sort(function (p, q) { return p.x - q.x; });
        var groups = [];
        cols.forEach(function (c) {
            var g = groups.length ? groups[groups.length - 1] : null;
            if (g && Math.abs(c.x - g.x) < 0.6 && c.name !== "Plus" && g.items[0].name !== "Plus") g.items.push(c);
            else groups.push({x: c.x, items: [c]});
        });
        var out = groups.map(function (g) {
            if (g.items[0].name === "Plus") return "+";
            g.items.sort(function (p, q) { return p.y - q.y; });
            return g.items.map(function (c) { return c.name; }).join("/");
        }).join("");
        return /^\d+\/\d+(\+\d+\/\d+)+$/.test(out) ? out : null;
    }

    // A numbered edition is far shorter than its staff source, so the
    // staff edition's page breaks would leave half-empty pages. On the
    // first conversion turn them into line breaks: systems keep their bars,
    // pages fill up. A rebuild keeps the numbered edition's own breaks.
    function pageBreaksToLines() {
        var changed = 0;
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) {
            var els = m.elements;
            for (var i = 0; i < els.length; i++) {
                var e = els[i];
                if (e.type !== Element.LAYOUT_BREAK || e.layoutBreakType !== LayoutBreak.PAGE) continue;
                // Mutating the type alone leaves the old page break active
                // in MuseScore's in-memory layout until the next open.
                removeElement(e);
                var line = newElement(Element.LAYOUT_BREAK);
                line.layoutBreakType = LayoutBreak.LINE;
                m.add(line);
                changed++;
            }
        }
        report.pageBreaksToLines = changed;
    }

    // J12a. Only regroup fully locked staff systems on initial conversion.
    // A free break, a section or a meter change ends the candidate range.
    function reflowQuintet() {
        curScore.doLayout(frac(0), frac(-1));
        var rows = [], changes = [];
        function flush() {
            var counts = Core.reflowEighths(rows), bars = [], ends = {}, n = 0;
            rows.forEach(function (row, i) {
                bars = bars.concat(row.bars);
                n += counts[i];
                ends[n] = true;
            });
            bars.forEach(function (bar, i) {
                var kind = ends[i + 1] ? LayoutBreak.LINE : LayoutBreak.NOBREAK;
                if (kind !== bar.mark.layoutBreakType) changes.push({bar: bar, kind: kind});
            });
            rows = [];
        }
        for (var i = 0; i < curScore.systems.length; i++) {
            var system = curScore.systems[i], first = system.firstMeasure, last = system.lastMeasure;
            if (!first || !last) { flush(); continue; }
            var beats = first.timesigNominal.numerator;
            if (rows.length && rows[0].beats !== beats) flush();
            var row = {beats: beats, bars: [], columns: 0, eighths: 0, width: 0};
            for (var m = first; m && m.tick.ticks <= last.tick.ticks; m = m.nextMeasure) {
                if (m.mmRest || m.isMMRestStart || m.timesigNominal.denominator !== 4 ||
                        m.timesigNominal.numerator !== beats || m.ticks.ticks !== beats * 480) break;
                var end = m.tick.ticks === last.tick.ticks;
                var mark = null, elements = m.elements;
                for (var j = 0; j < elements.length; j++)
                    if (elements[j].type === Element.LAYOUT_BREAK) mark = elements[j];
                if (!mark || mark.layoutBreakType !== (end ? LayoutBreak.LINE : LayoutBreak.NOBREAK)) break;
                var ticks = [];
                for (var seg = m.firstSegment; seg; seg = seg.nextInMeasure)
                    if (seg.segmentType === Segment.ChordRest) ticks.push(seg.tick - m.tick.ticks);
                if (ticks.length === 2 * beats && ticks.every(function (t, k) { return t === 240 * k; }))
                    row.eighths++;
                row.columns += ticks.length;
                row.width += m.bbox.width;
                row.bars.push({measure: m, mark: mark, columns: ticks.length});
                if (end) row.count = row.bars.length;
            }
            if (row.count) rows.push(row);
            else flush();
        }
        flush();
        changes.forEach(function (change) {
            removeElement(change.bar.mark);
            var mark = newElement(Element.LAYOUT_BREAK);
            mark.layoutBreakType = change.kind;
            change.bar.measure.add(mark);
        });
        if (changes.length) curScore.doLayout(frac(0), frac(-1));
        report.lineBreaksMoved = changes.length / 2;
    }

    // Use rendered system boundaries, since dense bars can wrap earlier than
    // the line breaks inherited from the staff edition.
    function paginateQuintet() {
        curScore.doLayout(frac(0), frac(-1));
        var ends = [];
        var firstPageCount = 0;
        var pages = curScore.pages;
        for (var p = 0; p < pages.length; p++) {
            var systems = pages[p].systems;
            for (var i = 0; i < systems.length; i++) {
                var end = systems[i].lastMeasure;
                if (!end) continue;   // a standalone title frame
                ends.push(end);
                if (p === 0) firstPageCount++;
            }
        }
        var first = Math.min(firstPageCount || 4, 4);
        for (var index = 0; index < ends.length - 1; index++) {
            var row = index + 1;
            var kind = row >= first && (row - first) % 5 === 0 ? LayoutBreak.PAGE : LayoutBreak.LINE;
            var measure = ends[index];
            var elements = measure.elements;
            var line = null;
            for (var j = 0; j < elements.length; j++) {
                if (elements[j].type === Element.LAYOUT_BREAK && elements[j].layoutBreakType === LayoutBreak.LINE) {
                    line = elements[j];
                    break;
                }
            }
            // As in pageBreaksToLines, changing only the type defers the
            // new page boundary until reopening, too late for measurement.
            if (line && kind === LayoutBreak.LINE) continue;
            if (line) removeElement(line);
            var pageBreak = newElement(Element.LAYOUT_BREAK);
            pageBreak.layoutBreakType = kind;
            measure.add(pageBreak);
        }
    }

    // J13a. Transfer a little room from between systems to all four
    // interpart gaps. Start from the actual collision-cleared distances,
    // including those already set by local spacers. Run only once.
    function padQuintetStaves() {
        curScore.doLayout(frac(0), frac(-1));
        var pages = numberedPageEnds(), gaps = [], cursor = curScore.newCursor();
        for (var i = 0; i < curScore.systems.length; i++) {
            var system = curScore.systems[i], first = system.firstMeasure;
            if (!first) continue;
            for (var staff = 1; staff < curScore.nstaves; staff++) {
                var previous = first.vspacerUp(staff);
                var base = previous ? previous.space : 0;
                var spacer = widenNumberedStaffGap(system, staff, 0.4, cursor);
                if (spacer) gaps.push({spacer: spacer, tick: first.tick.ticks, base: base});
            }
        }
        curScore.doLayout(frac(0), frac(-1));
        report.quintetGapsPadded = fitStaffPadding(pages, gaps);
    }

    // Drop only our matching first-staff spacers before reflow. Paper
    // height changes can otherwise displace the reference page itself.
    // Spacers have no persistent EID in 4.7. Use the owning measure's EID.
    function restoreSystemGaps() {
        var tag = "jianpuSystemGaps", saved;
        if (!curScore.metaTag(tag)) return;
        try { saved = JSON.parse(curScore.metaTag(tag)) || {}; } catch (e) { return; }
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) {
            var edit = saved[m.eid];
            if (!edit) continue;
            var spacer = m.vspacerUp(0);
            if (!spacer || Math.abs(spacer.space - edit[1]) > 0.001) continue;
            if (edit[0] === null) removeElement(spacer);
            else spacer.space = edit[0];
        }
        curScore.setMetaTag(tag, "");
    }

    // Recompute the automatic gap when the paper or title changes. A
    // manually edited gap or an older edition keeps its own layout.
    function resetOpeningGap() {
        var frame = curScore.firstMeasure.prev, saved;
        if (!frame || frame.type !== Element.VBOX) return false;
        try { saved = JSON.parse(curScore.metaTag("jianpuOpeningGap") || "null"); }
        catch (e) { return false; }
        if (!Array.isArray(saved) || saved.length !== 2 ||
                !isFinite(saved[0]) || !isFinite(saved[1]) ||
                Math.abs(frame.bottomGap - saved[1]) > 0.001) return false;
        frame.bottomGap = saved[0];
        return true;
    }

    // J13. The title occupies the first system's slot. Measure the next
    // full page after pagination and collision handling, in staff spaces.
    function alignQuintetOpening() {
        function rows(p) {
            if (p >= curScore.pages.length) return [];
            var page = curScore.pages[p];
            return page ? Array.prototype.filter.call(page.systems, function (s) { return !!s.firstMeasure; }) : [];
        }
        var opening = rows(0), reference = rows(1);
        if (!opening.length || opening.length > 4) return;
        var frame = curScore.firstMeasure.prev;
        if (!frame || frame.type !== Element.VBOX) return;
        var pages = numberedPageEnds().join("|"), edits = [];
        // Match each pair of adjacent staves without reducing either
        // system's clearance. Do not sacrifice a page break for a match.
        if (reference.length === 5) {
            opening.forEach(function (system, i) {
                var other = reference[i + 1];
                for (var staff = 1; staff < curScore.nstaves; staff++) {
                    var a = system.bbox(staff).y - system.bbox(staff - 1).y;
                    var b = other.bbox(staff).y - other.bbox(staff - 1).y;
                    var spacer = (a < b ? system : other).firstMeasure.vspacerUp(staff);
                    if (!spacer || Math.abs(a - b) < 0.01) continue;
                    edits.push({spacer: spacer, base: spacer.space});
                    spacer.space = Math.max(a, b);
                }
            });
            curScore.doLayout(frac(0), frac(-1));
            if (numberedPageEnds().join("|") !== pages) {
                edits.forEach(function (e) { e.spacer.space = e.base; });
                curScore.doLayout(frac(0), frac(-1));
            }
        }
        reference = rows(1);
        // Page style dimensions are in inches. Frame gaps are expressed
        // in default staff spaces, while pagePos uses the score's spatium.
        var style = curScore.style, perInch = 1200 / style.value("spatium");
        var top = style.value("pageOddTopMargin") * perInch + style.value("staffUpperBorder");
        var bottom = (style.value("pageHeight") - style.value("pageOddBottomMargin")) * perInch
                     - style.value("staffLowerBorder");
        var target = Core.quintetOpeningTop(rows(0)[0].firstMeasure.pagePos.y,
                        reference.length === 5 ? reference[1].firstMeasure.pagePos.y : 0, top, bottom);
        var scale = 25.4 / (1.75 * perInch);
        var initialGap = frame.bottomGap;
        function fitTitle() {
            for (var pass = 0, ratio = 1; pass < 6; pass++) {
                var delta = target - rows(0)[0].firstMeasure.pagePos.y;
                if (Math.abs(delta) < 0.01) break;
                var base = frame.bottomGap;
                frame.bottomGap = Math.max(initialGap, base + delta * scale * ratio);
                if (frame.bottomGap === base) break;
                curScore.doLayout(frac(0), frac(-1));
                if (numberedPageEnds().join("|") !== pages) {
                    frame.bottomGap = base;
                    curScore.doLayout(frac(0), frac(-1));
                    ratio /= 2;
                }
            }
        }
        fitTitle();
        // Matching staff gaps does not guarantee equal system intervals.
        // Fit each remaining pair with an up spacer on the first staff.
        function starts(p) {
            return rows(p).map(function (s) { return s.firstMeasure.pagePos.y; });
        }
        if (reference.length === 5) {
            var cursor = curScore.newCursor(), saved = {}, blocked = {};
            // A later minimum redistributes free space on the whole page.
            // Refit the largest mismatch first and remeasure after each edit.
            for (var round = 0; round < 9; round++) {
                var diffs = Core.quintetIntervals(starts(0), starts(1).slice(1));
                var i = 0, diff = 0;
                diffs.forEach(function (d, n) {
                    if (!blocked[n + 1] && Math.abs(d) > Math.abs(diff)) { i = n + 1; diff = d; }
                });
                if (Math.abs(diff) < 0.01) break;
                var page = diff > 0 ? 0 : 1;
                // Undo an earlier automatic overshoot before adding room
                // to the other page. Never lower a user's original minimum.
                var opposite = rows(1 - page)[i + 1 - page].firstMeasure;
                var reduce = saved[opposite.eid];
                if (reduce) page = 1 - page;
                var index = i + page, systems = rows(page);
                var prev = systems[index - 1], current = systems[index];
                var height = prev.bbox(4).y - prev.bbox(0).y;
                var gap = current.firstMeasure.pagePos.y - prev.firstMeasure.pagePos.y - height;
                var old = current.firstMeasure.vspacerUp(0);
                var spacer = old || staffSpacer(current, 0, cursor);
                if (!spacer) { blocked[i] = true; continue; }
                var baseGap = old ? spacer.space : 0, id = current.firstMeasure.eid;
                var minimum = saved[id] ? saved[id][0] : (old ? baseGap : null);
                var delta = page === 0 ? diff : -diff;
                var best = Core.fitSystemGap(baseGap, minimum || 0, gap, delta, function (trial) {
                    spacer.space = trial;
                    curScore.doLayout(frac(0), frac(-1));
                    if (numberedPageEnds().join("|") !== pages) return null;
                    var remaining = Core.quintetIntervals(starts(0), starts(1).slice(1))[i - 1];
                    return page === 0 ? remaining : -remaining;
                });
                if (best !== baseGap) {
                    saved[id] = [minimum, best];
                    blocked = {};
                } else blocked[i] = true;
                if (!best && !old) removeElement(spacer);
                else spacer.space = best;
                curScore.doLayout(frac(0), frac(-1));
                target = starts(1)[1];
                fitTitle();
            }
            if (Object.keys(saved).length) curScore.setMetaTag("jianpuSystemGaps", JSON.stringify(saved));
            var targets = starts(1).slice(1);
            report.openingResidual = Math.max.apply(null, starts(0).map(function (y, j) {
                return Math.abs(y - targets[j]);
            }));
            if (report.openingResidual > 0.02) warn("opening alignment limited by page or staff spacing");
        }
        curScore.setMetaTag("jianpuOpeningGap", JSON.stringify([initialGap, frame.bottomGap]));
        report.openingSystems = rows(0).length;
        report.openingTop = rows(0)[0].firstMeasure.pagePos.y;
        report.openingTarget = target;
    }

    function printValues() {
        return {
            titleFontFace: "Helvetica Neue", titleFontSize: 21, titleFontStyle: 1,
            subTitleFontFace: "Times New Roman", subTitleFontSize: 10.5, subTitleFontStyle: 2,
            composerFontFace: "Helvetica Neue", composerFontSize: 9.5,
            longInstrumentFontFace: "Avenir Next", measureNumberFontFace: "Helvetica Neue",
            measureNumberFontSize: 7, measureNumberFontStyle: 0,
            headerFontFace: "Times New Roman", headerFontStyle: 2,
            footerFontFace: "Helvetica Neue", footerFontSize: 8, showFooter: true,
            oddFooterL: "", evenFooterL: "", oddFooterC: "$:copyright:", evenFooterC: "$:copyright:",
            oddFooterR: "$P / $n", evenFooterR: "$P / $n"
        };
    }

    function printStyle() {
        var style = curScore.style, settings = printValues();
        for (var key in settings) style.setValue(key, settings[key]);
        var frame = curScore.firstMeasure.prev;
        if (!frame || frame.type !== Element.VBOX) return;
        // MuseScore 4 exposes the built-in text substyles as numeric IDs.
        var names = ["", "title", "subTitle", "composer"], compact = true;
        for (var j = 0; j < frame.elements.length; j++) {
            var t = frame.elements[j], name = names[t.subStyle];
            if (t.type !== Element.TEXT || !name) { compact = false; continue; }
            var size = settings[name + "FontSize"];
            t.fontFace = settings[name + "FontFace"];
            t.fontSize = size;
            t.fontStyle = settings[name + "FontStyle"] || 0;
            // A leading inline size overrides the style in imported scores.
            t.text = String(t.text).replace(/^<font size="[^"]+"\/>/, '<font size="' + size + '"/>');
        }
        if (!compact || !frame.elements.length) return;
        curScore.doLayout(frac(0), frac(-1));
        var height = 0;
        for (var k = 0; k < frame.elements.length; k++)
            height = Math.max(height, inkBox(frame.elements[k]).b - frame.pagePos.y);
        frame.boxAutoSize = false;
        frame.boxHeight = Math.ceil(height + 3);
    }

    function musicSystems() {
        return Array.prototype.filter.call(curScore.systems, function (s) { return !!s.firstMeasure; });
    }

    function layoutBreakAt(bar) {
        for (var i = 0; i < bar.elements.length; i++)
            if (bar.elements[i].type === Element.LAYOUT_BREAK) return bar.elements[i];
        return null;
    }

    function prepareLayout(request, newPrint, rebuild) {
        var quartet = curScore.nstaves === 4 && report.staves.length === 4;
        var sizes = request.systems || (newPrint && quartet ? [4, 5] : []);
        var moves = request.moves || [], gaps = request.gaps || [];
        if (newPrint) printStyle();
        if (newPrint && !rebuild && quartet) curScore.style.setValue("staffDistance", 7.2);
        if (!printLayout && !sizes.length && !moves.length && !gaps.length
                && curScore.metaTag("jianpuRowLayout") !== "1") return;
        curScore.doLayout(frac(0), frac(-1));
        var bars = [], index = {};
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) {
            index[m.tick.ticks] = bars.length;
            bars.push(m);
        }
        var ends = musicSystems().map(function (row) { return index[row.lastMeasure.tick.ticks]; });
        // The dialog named a measure in its summary. Never move another one.
        if (request.measureTick !== undefined && moves.length) {
            var end = ends[moves[0][0] - 1], moved = bars[moves[0][1] > 0 ? end + 1 : end];
            if (!moved || moved.tick.ticks !== request.measureTick)
                throw new Error("move names another measure after the rebuild");
        }
        var plan = Core.layoutRows(ends, moves, sizes);
        ends.forEach(function (end, i) {
            if (i === ends.length - 1) return;
            var old = layoutBreakAt(bars[end]);
            var kind = old ? old.layoutBreakType : LayoutBreak.LINE;
            if (kind !== LayoutBreak.LINE && kind !== LayoutBreak.PAGE) {
                if (end !== plan.ends[i]) throw new Error("cannot move a section or no-break mark");
                return;
            }
            if (sizes.length) kind = plan.pages.indexOf(i + 1) >= 0 ? LayoutBreak.PAGE : LayoutBreak.LINE;
            if (end !== plan.ends[i] && layoutBreakAt(bars[plan.ends[i]]))
                throw new Error("move conflicts with another break");
            // Replacing a mark also refreshes MuseScore's cached page flags.
            if (old && (end !== plan.ends[i] || old.layoutBreakType !== kind)) {
                removeElement(old);
                old = null;
            }
            if (!old) {
                var mark = newElement(Element.LAYOUT_BREAK);
                mark.layoutBreakType = kind;
                bars[plan.ends[i]].add(mark);
            }
        });
        // Fix the original wraps before letting sparse measures shrink.
        curScore.setMetaTag("jianpuRowLayout", "1");
        curScore.style.setValue("minMeasureWidth", 19);
        curScore.doLayout(frac(0), frac(-1));
        var systems = musicSystems();
        var cursor = curScore.newCursor();
        gaps.forEach(function (spec) {
            var row = systems[spec[0] - 1], staff = spec[1] - 1;
            if (!row || staff < 1 || staff >= curScore.nstaves || !numberedStaffSet[staff]
                    || !curScore.staves[staff - 1].show || !(spec[2] > 0))
                throw new Error("gap needs a numbered staff with a preceding staff in this system");
            var spacer = staffSpacer(row, staff, cursor);
            if (!spacer) throw new Error("cannot insert staff spacer");
            spacer.space = spec[2];
        });
        report.plannedEnds = plan.ends.map(function (i) { return i + 1; });
        if (sizes.length) report.systemsPerPage = sizes;
    }

    function checkLayout(request) {
        if (!report.plannedEnds) return;
        curScore.doLayout(frac(0), frac(-1));
        var index = {}, n = 0;
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) index[m.tick.ticks] = ++n;
        var ends = [], pages = [];
        for (var p = 0; p < curScore.pages.length; p++) {
            var systems = curScore.pages[p].systems, starts = [];
            for (var i = 0; i < systems.length; i++) {
                if (!systems[i].firstMeasure) continue;
                starts.push(index[systems[i].firstMeasure.tick.ticks]);
                ends.push(index[systems[i].lastMeasure.tick.ticks]);
            }
            pages.push(starts);
        }
        report.pageStarts = pages;
        if (ends.join() !== report.plannedEnds.join()) {
            if (request.moves || request.gaps) throw new Error("requested layout does not fit the available system width");
            warn("MuseScore wrapped additional systems; check pageStarts");
        }
        var sizes = report.systemsPerPage;
        if (sizes && pages.some(function (page, i) {
            var target = sizes[Math.min(i, sizes.length - 1)];
            return page.length > target || (i < pages.length - 1 && page.length < target);
        })) warn("systems per page limited by available height or existing breaks; check pageStarts");
    }

    function measureLengths() {
        var out = [];
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) out.push(m.ticks.ticks);
        return out;
    }

    function writeReport() {
        reportFile.write(JSON.stringify(report, null, 1));
    }

    // Everything this plugin stores in the score. MuseScore writes tags outside
    // the undo history, so cancelling a command does not bring them back.
    readonly property var scoreTags: [
        "jianpuAutoStretch", "jianpuBarlineSpacing", "jianpuBassUnpointedC",
        "jianpuChordDynamics", "jianpuChromaticUnpointedC", "jianpuClearanceMargins",
        "jianpuHairpinTrims", "jianpuLayoutRequest", "jianpuOpeningGap",
        "jianpuPrintLayout", "jianpuRowLayout", "jianpuSystemGaps",
        "jianpuTuplets"
    ]
    function readTags() {
        return scoreTags.map(function (tag) { return curScore.metaTag(tag); });
    }
    function restoreTags(saved) {
        scoreTags.forEach(function (tag, i) {
            if (curScore.metaTag(tag) !== saved[i]) curScore.setMetaTag(tag, saved[i]);
        });
    }

    // A read-only fingerprint of what a rebuild can edit: notes, marks,
    // breaks, spacers, overlays, style, part names and the tags above. The host does not say
    // whether a cancelled command restored the score, so compare two of these.
    // Null means the score could not be read, never that it is unchanged.
    function scoreState() {
        try {
            var out = [], tracks = curScore.nstaves * 4;
            function look(el) {
                return [el.type, el.track, el.visible, String(el.color), el.offsetX, el.offsetY];
            }
            var frame = curScore.firstMeasure.prev;
            if (frame && frame.type === Element.VBOX) {
                out.push("title", frame.boxHeight, frame.boxAutoSize, frame.bottomGap);
                for (var f = 0; f < frame.elements.length; f++) {
                    var label = frame.elements[f];
                    out.push(look(label), label.text, label.fontFace, label.fontSize, label.fontStyle);
                }
            }
            for (var idx = 0; idx < curScore.nstaves; idx++) {
                var st = curScore.staves[idx], change = staffTypeChange(idx);
                out.push("staff", st.staffUserdist, st.staffBarlineSpan, st.staffBarlineSpanFrom, st.staffBarlineSpanTo);
                if (change) out.push("type", change.staffLines, change.staffInvisible, change.staffStemless,
                                     change.staffShowLedgerlines, change.staffGenClef, change.staffGenKeysig, change.staffGenTimesig);
            }
            for (var m = curScore.firstMeasure; m; m = m.nextMeasure) {
                out.push("m", m.tick.ticks, m.ticks.ticks, m.userStretch);
                for (var e = 0; e < m.elements.length; e++)
                    if (m.elements[e].type === Element.LAYOUT_BREAK) out.push("b", m.elements[e].layoutBreakType);
                for (var staff = 0; staff < curScore.nstaves; staff++) {
                    var up = m.vspacerUp(staff), down = m.vspacerDown(staff);
                    if (up || down) out.push("s", staff, up ? up.space : -1, down ? down.space : -1);
                }
                for (var seg = m.firstSegment; seg; seg = seg.nextInMeasure) {
                    var marks = seg.annotations;
                    out.push(seg.tick, seg.leadingSpace);
                    // Undo can restore marks on one beat in another storage order.
                    var beat = [];
                    for (var a = 0; a < marks.length; a++)
                        beat.push(JSON.stringify([look(marks[a]), String(marks[a].text || "")]));
                    out.push(beat.sort());
                    for (var t = 0; t < tracks; t++) {
                        var el = seg.elementAt(t);
                        if (!el) continue;
                        out.push(seg.tick, look(el));
                        if (el.type === Element.CHORD)
                            for (var n = 0; n < el.notes.length; n++)
                                out.push(el.duration.ticks, el.notes[n].pitch, el.notes[n].tpc, el.notes[n].visible);
                    }
                }
            }
            var lines = curScore.spanners, spans = [];
            for (var i = 0; i < lines.length; i++)
                spans.push(JSON.stringify([lines[i].spannerTick.ticks, lines[i].spannerTicks.ticks, look(lines[i]), String(lines[i].lineColor)]));
            out.push(spans.sort());
            for (var p = 0; p < curScore.parts.length; p++)
                out.push(curScore.parts[p].longName, curScore.parts[p].shortName, curScore.parts[p].show);
            out.push(readTags());
            // Include first-conversion settings too. The dialog can run on a staff score.
            var keys = Object.keys(spacingValues(1, false, false, false)).concat(
                Object.keys(printValues()), ["pageHeight", "pageWidth", "spatium"]);
            keys.forEach(function (key) { out.push(String(curScore.style.value(key))); });
            return JSON.stringify(out);
        } catch (e) {
            return null;
        }
    }

    // Printed first and last measure of every system as laid out now. Rows stay
    // as they are in a rebuild only when each one ends in a break. A deleted
    // break or a row that wrapped by itself can change them.
    function currentRows() {
        try {
            var systems = musicSystems();
            var broken = systems.slice(0, -1).every(function (row) {
                var mark = layoutBreakAt(row.lastMeasure);
                return !!mark && mark.layoutBreakType !== LayoutBreak.NOBREAK;
            });
            return {fixed: broken && curScore.metaTag("jianpuRowLayout") === "1",
                    rows: systems.map(function (row) {
                        return {first: row.firstMeasure.no + 1, last: row.lastMeasure.no + 1,
                                firstTick: row.firstMeasure.tick.ticks, lastTick: row.lastMeasure.tick.ticks,
                                single: row.firstMeasure.tick.ticks === row.lastMeasure.tick.ticks};
                    })};
        } catch (e) {
            return {fixed: false, rows: []};
        }
    }

    // A dialog can rebuild again after a stopped attempt. Drop everything the
    // previous attempt collected, including references to removed elements.
    function resetRun() {
        report = {version: root.version, staves: [], warnings: [], errors: []};
        profile = Core.DEFAULT_PROFILE;
        currentDynamic = 80;
        chordNameY = 4.4;
        anchorVoiceFor = {};
        fermataBars = {};
        numberedStaffSet = {};
        irregularBars = {};
        floatingTexts = [];
        createdLines = [];
        createdTies = [];
        createdTexts = [];
        numberedChords = [];
        numberedDynamics = [];
        inkTexts = [];
        timeSigTexts = [];
        accidentalPairs = [];
    }

    onRun: {
        if (!layoutDialog) convertScore(null);
    }

    // The inspector retries conversion from the same source, then reopens
    // and checks this trial before accepting it. Do not replay old offsets.
    property var clearanceSource: null

    function applyRenderedClearance() {
        var jobs = JSON.parse(clearanceSource.read());
        var margins = JSON.parse(curScore.metaTag("jianpuBarlineSpacing") || "{}"), byMeasure = {};
        var count = 0;
        jobs.forEach(function (job) {
            var bar = curScore.firstMeasure;
            while (bar && bar.tick.ticks < job.barTick) bar = bar.nextMeasure;
            if (!bar || bar.tick.ticks !== job.barTick) return;
            var start = null, end = null, targets = [];
            for (var seg = bar.firstSegment; seg; seg = seg.nextInMeasure) {
                if (seg.segmentType === Segment.ChordRest && !start) start = seg;
                if (seg.segmentType === Segment.EndBarLine) end = seg;
                if (seg.tick !== job.tick) continue;
                var ann = seg.annotations;
                for (var k = 0; k < ann.length; k++) {
                    var el = ann[k];
                    if (el.type === Element.STAFF_TEXT && el.visible &&
                            Math.floor(el.track / 4) + 1 === job.staff &&
                            isOverlay(el) === (job.kind === "meter") &&
                            plainText(el.text) === job.text) targets.push(el);
                }
            }
            if (job.kind === "margin") {
                if (!start || !end || bar.mmRest || bar.isMMRestStart ||
                        Object.keys(numberedStaffSet).length !== curScore.nstaves ||
                        Math.abs(end.leadingSpace - (margins[job.barTick] || 0)) > 0.00005) return;
                start.leadingSpace -= job.dx;
                end.leadingSpace += job.dx;
                margins[job.barTick] = end.leadingSpace;
                byMeasure[job.measure] = {tick: job.barTick, start: start.leadingSpace, end: end.leadingSpace};
            } else {
                if (targets.length !== 1) return;
                var target = targets[0];
                target.offset = Qt.point(target.offset.x + job.dx, target.offset.y + job.dy);
            }
            count++;
        });
        curScore.setMetaTag("jianpuBarlineSpacing", JSON.stringify(margins));
        // Studio assigns IDs to new measures only while saving. The
        // inspector binds these records to the saved IDs before reopening.
        if (Object.keys(byMeasure).length)
            curScore.setMetaTag("jianpuClearanceMargins", JSON.stringify(byMeasure));
        report.clearanceApplied = count;
        curScore.doLayout(frac(0), frac(-1));
    }

    function convertScore(options) {
        var savedTags = null;
        try {
            savedTags = readTags();
            fermataBars = ({});
            report.score = curScore.scoreName;
            // Octave base of the unpointed 1 from the score itself (J01).
            var meta = {chromatic: curScore.metaTag("jianpuChromaticUnpointedC"),
                        bass: curScore.metaTag("jianpuBassUnpointedC")};
            profile = Core.profileFor(meta);
            report.unpointed = profile.unpointed;
            var request = options || JSON.parse(curScore.metaTag("jianpuLayoutRequest") || "{}");
            var wasPrint = curScore.metaTag("jianpuPrintLayout") === "1";
            printLayout = printLayout || !!request.print || wasPrint;
            var before = measureLengths();
            report.measureTicks = before;   // as MuseScore loaded the score
            curScore.startCmd("HarpScore jianpu");
            if (spacingOnly || curvesOnly || partSpacingOnly || chordTypographyOnly || octaveDotsOnly) {
                if (spacingOnly) balanceMeasureWidths();
                else if (chordTypographyOnly) tightenExistingChordAccidentals();
                else if (octaveDotsOnly) {
                    var originalPages = numberedPageEnds();
                    clearDigitUnderlines();
                    separateOctaveDots(true);
                    var adjustedArticulations = centreArticulations(true);
                    clearNumberedCurves(false, adjustedArticulations);
                    if (adjustedArticulations.length) keepArticulationPagination(originalPages);
                }
                else clearNumberedCurves(partSpacingOnly);
                curScore.endCmd();
                writeReport();
                return;
            }
            var numbered = 0;
            for (var r = 0; r < curScore.parts.length; r++)
                if (curScore.parts[r].show && Core.roleForPart(curScore.parts[r].instrumentId,
                        [curScore.parts[r].longName, curScore.parts[r].shortName, curScore.parts[r].partName])) numbered++;
            chordNameY = numbered >= 4 ? 3.1 : 4.4;
            var firstNumbered = true, roles = {};
            for (var p = 0; p < curScore.parts.length; p++) {
                var part = curScore.parts[p];
                if (!part.show) continue;   // hidden playback-only parts
                var role = Core.roleForPart(part.instrumentId, [part.longName, part.shortName, part.partName]);
                if (!role) continue;
                roles[part.startTrack / 4] = role;
                numberedStaffSet[part.startTrack / 4] = true;
            }
            if (numbered) restoreHairpinTrims();
            for (var staff = 0; staff < curScore.nstaves; staff++) {
                if (!roles[staff]) continue;
                convertStaff(staff, roles[staff], firstNumbered);
                firstNumbered = false;
            }
            if (report.staves.length) {
                var rebuild = report.staves.some(function (st) { return st.removed > 0; });
                var fullQuintet = report.staves.length === 5 && curScore.nstaves === 5;
                if (!rebuild) pageBreaksToLines();
                // J14: part names on the first system only.
                for (var q = 0; q < curScore.parts.length; q++)
                    if (curScore.parts[q].shortName) curScore.setInstrumentAbbreviature(curScore.parts[q], fraction(0, 1), "");
                applyStyle(report.staves.length, roles[curScore.nstaves - 1] === "chord", fullQuintet, rebuild);
                if (curScore.metaTag("jianpuLayoutRequest")) curScore.setMetaTag("jianpuLayoutRequest", "");
                if (printLayout && !wasPrint) curScore.setMetaTag("jianpuPrintLayout", "1");
                restoreMeasureWidths();
                prepareLayout(request, printLayout && !wasPrint, rebuild);
                var autoQuintet = fullQuintet && !report.plannedEnds;
                if (autoQuintet && !rebuild && !curScore.firstMeasure.prev)
                    curScore.addText("title", "");
                var fitOpening = autoQuintet && (!rebuild || resetOpeningGap());
                if (fitOpening && rebuild) restoreSystemGaps();
                if (!printLayout && !rebuild) layoutTitle();
                if (autoQuintet && !rebuild) reflowQuintet();
                finishLines();
                checkLayout(request);
                if (autoQuintet && !rebuild) {
                    paginateQuintet();
                    padQuintetStaves();
                }
                if (fitOpening) alignQuintetOpening();
                if (clearanceSource) applyRenderedClearance();
                if (!meta.chromatic) curScore.setMetaTag("jianpuChromaticUnpointedC", "C" + (Math.floor(profile.unpointed.melody / 12) - 1));
                if (!meta.bass) curScore.setMetaTag("jianpuBassUnpointedC", "C" + (Math.floor(profile.unpointed.bass / 12) - 1));
            }
            // Safety: the overlay must never change the music's timing.
            var after = measureLengths();
            for (var i = 0; i < before.length; i++)
                if (before[i] !== after[i]) throw new Error("measure " + (i + 1) + " length changed from " + before[i] + " to " + after[i] + " ticks; all changes rolled back");
            curScore.endCmd();
            if (report.staves.length === 0)
                warn("no harmonica parts found; set instruments first (HarpScore Ensemble)");
        } catch (e) {
            report.errors.push(String(e) + (e.stack ? " " + e.stack : ""));
            try { curScore.endCmd(true); } catch (e2) {}
            try { if (savedTags) restoreTags(savedTags); } catch (e3) {}
        }
        writeReport();
    }
}
