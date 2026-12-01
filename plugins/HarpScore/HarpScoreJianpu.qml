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
    title: "HarpScore Jianpu: Convert / Rebuild"
    version: "0.2.17"
    description: "Convert harmonica staves to fixed-C numbered notation (jianpu) or rebuild the overlay after edits. Other staves stay unchanged."
    categoryCode: "composing-arranging-tools"
    requiresScore: true
    thumbnailName: ""

    // Fingerprint colour: renders black, identifies HarpScore overlays.
    readonly property string overlayColor: "#000001"

    FileIO { id: reportFile; source: Qt.resolvedUrl("last-run.json").toString().replace(/^file:\/\//, "") }

    property var report: ({version: "0.2.17", staves: [], warnings: [], errors: []})
    property var profile: Core.DEFAULT_PROFILE

    function warn(msg) { report.warnings.push(msg); console.log("HarpScore: " + msg); }

    function isOverlay(el) {
        return el && String(el.color) === overlayColor;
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
                if (ann[i].track >= first && ann[i].track <= last && isOverlay(ann[i])) doomed.push(ann[i]);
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
        for (var k = 0; k < doomed.length; k++) { removeElement(doomed[k]); removed++; }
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
        if (voice < 0 || m.ticks.ticks !== durationOfSig(m)) return false;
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
        var len = fracSub(end, start);
        if (len.n <= 0) len = {n: 1, d: 1920};
        var tl = newElement(Element.TEXTLINE);
        tl.spannerTick = fraction(start.numerator, start.denominator);
        tl.spannerTicks = fraction(len.n, len.d);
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
                           startTick: startTick, endTick: startTick + Math.max(1, length)});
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
                                          accidental: true, chordName: true})
    property var createdTexts: []
    // Every overlay text and its staff/measure, for the dynamics lane.
    property var inkTexts: []
    // Chord-name baseline under x/X: 3.1 in the compact quartet-and-larger
    // spacing (layouts/summer Quartet/Quintet numbered), 4.4 otherwise.
    property real chordNameY: 4.4
    property var numberedDynamics: []
    property var timeSigTexts: []
    property var numberedStaffSet: ({})

    // Native spacing follows durations, so dense runs (32nd/64th notes,
    // septuplets) put 12 pt digits on top of each other. After layout, find
    // neighbours in the same row whose ink overlaps or nearly touches and
    // add leading space to the later segment; repeat until clear.
    function spreadCrowdedText() {
        var gap = 0.35, added = 0, rounds = 0, extra = {};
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
            for (var k in rows) {
                var boxes = [];
                for (var id in rows[k]) boxes.push(rows[k][id]);
                // Rows at the same page height on other pages or systems
                // share this key: walk in time order and treat a jump back
                // to the left as the start of another system.
                boxes.sort(function (p, q) { return p.seg.tick - q.seg.tick; });
                for (var i = 1; i < boxes.length; i++) {
                    if (boxes[i].left < boxes[i - 1].left) continue;
                    var overlap = boxes[i - 1].right + gap - boxes[i].left;
                    if (overlap > 0.02) {
                        var tk = boxes[i].seg.tick;
                        if (!need[tk] || need[tk].by < overlap) need[tk] = {seg: boxes[i].seg, by: overlap};
                    }
                }
            }
            var any = false;
            for (var tk in need) {
                any = true;
                extra[tk] = (extra[tk] || 0) + Math.min(need[tk].by, 3);
                // leadingSpace is in staff spaces; keep the base value we set.
                var base0 = (tk % 480 === 0) ? 0.75 : 0.4;
                need[tk].seg.leadingSpace = base0 + extra[tk];
                added++;
            }
            if (!any) break;
            rounds++;
        }
        report.spacingAdjustments = added;
        report.spacingRounds = rounds;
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

    function finishLines() {
        spreadCrowdedText();
        curScore.doLayout(frac(0), frac(-1));
        placeFloating();
        var worst = 0, missing = 0, worstBy = {};
        // Correct twice (the first correction is rebased by the next
        // layout, most for ⑧ lines), then measure.
        for (var pass = 0; pass < 3; pass++) {
            createdLines.forEach(function (c) {
                var start = c.line.startElement;
                if (!start || !start.parent) return;
                var ref = digitRef(start.parent, c.staffIdx);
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
                        var fdx = (c.float && i === 0) ? floatDx(c.float) : 0;
                        if (pass === 0) {
                            s.autoplace = false;
                            if (c.kind === "underline") s.userOff2 = Qt.point((i === segs.length - 1 ? 2.36 : 0) - fdx, 0);
                            else if (i === segs.length - 1) s.userOff2 = Qt.point(1.6 - fdx, 0);
                            else if (fdx) s.userOff2 = Qt.point(-fdx, 0);
                        }
                        if (Math.abs(di) > 0.005 || pass === 0)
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
        raiseTies();
        centreArticulations();
        curScore.doLayout(frac(0), frac(-1));
        raiseOctaveLines();
        fitUnderlines();
        placeChordNames();
        placeDynamics();
        placeHairpins();
        placeTrills();
        raiseSystemMarks();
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

    function besideChordName(d, names, inks) {
        var el = d.el, box = inkBox(el), mid = (box.l + box.r) / 2, best = null;
        names.forEach(function (n) {
            var nb = inkBox(n.el);
            if (Math.abs(nb.t - box.t) > 8) return;   // another system
            if (!best || Math.abs((nb.l + nb.r) / 2 - mid) < Math.abs((best.l + best.r) / 2 - mid)) best = nb;
        });
        if (!best) return false;
        var w = box.r - box.l, gap = 0.8;   // clear of the name (D130)
        var dy = (best.t + best.b) / 2 - (box.t + box.b) / 2;
        var free = function (l) {
            return !inks.some(function (t) {
                if (!t.visible) return false;
                var ib = inkBox(t);
                if (ib.l === best.l && ib.t === best.t) return false;   // the name itself
                return ib.l < l + w + 0.2 && ib.r > l - 0.2 && ib.t < best.b && ib.b > best.t;
            });
        };
        // Left stays inside the bar: never across its opening barline.
        var left = best.l - gap - w, barline = d.measure.pagePos.x + 0.3;
        var target = left >= barline && free(left) ? left : best.r + gap;
        el.offset = Qt.point(el.offset.x + target - box.l, el.offset.y + dy);
        return true;
    }

    // Chord names start at a fixed baseline under x/X, which a sixteenth's
    // second underline (or a third) reaches. Measure each name against the
    // Chord row's own ink above it and lower it just enough to keep a small
    // gap (J10: close to x/X and the underlines, but clear of them).
    function placeChordNames() {
        var gap = 0.4, ink = {}, names = [], moved = 0;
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
                var delta = lowest + gap - nb.t;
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
            numberedDynamics.forEach(function (d) {
                if (d.chord && names[d.key]) {
                    var row = (byKey[d.key] || []).concat(d.prevKey ? byKey[d.prevKey] || [] : []);
                    if (besideChordName(d, names[d.key], row)) {
                        d.beside = true;
                        if (pass === 0) beside++;
                        return;
                    }
                }
                var el = d.el, b = el.bbox;
                var left = el.pagePos.x + b.x - 0.3, right = el.pagePos.x + b.x + b.width + 0.3;
                var lowest = null;
                (byKey[d.key] || []).forEach(function (t) {
                    var tb = t.bbox, tl = t.pagePos.x + tb.x;
                    if (!t.visible || tl > right || tl + tb.width < left) return;
                    var bottom = t.pagePos.y + tb.y + tb.height;
                    // Only this system: ink far above or below is another one.
                    if (Math.abs(bottom - (el.pagePos.y + b.y)) > 8) return;
                    if (lowest === null || bottom > lowest) lowest = bottom;
                });
                if (lowest === null) { if (pass === 0) alone++; return; }
                var delta = lowest + gap - (el.pagePos.y + b.y);
                if (Math.abs(delta) > 0.01) el.offset = Qt.point(el.offset.x, el.offset.y + delta);
                if (pass === 0) placed++;
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        report.dynamicsPlaced = placed;
        report.dynamicsWithoutInk = alone;
        report.dynamicsBesideChordNames = beside;
        makeRoomForDynamics(byKey);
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

    // Where a dynamic would touch the next staff's ink, add just that much space
    // above the next staff; other staves keep the compact distance (J10, J32).
    function makeRoomForDynamics(byKey) {
        var need = {};
        numberedDynamics.forEach(function (d) {
            if (d.beside) return;
            var el = d.el, b = el.bbox, parts = d.key.split(":");
            var below = Number(parts[0]) + 1;
            if (below >= curScore.nstaves) return;
            var left = el.pagePos.x + b.x, right = left + b.width, bottom = el.pagePos.y + b.y + b.height;
            (byKey[below + ":" + parts[1]] || []).forEach(function (t) {
                var tb = t.bbox, tl = t.pagePos.x + tb.x, top = t.pagePos.y + tb.y;
                if (!t.visible || tl > right + 0.2 || tl + tb.width < left - 0.2) return;
                if (top < bottom - 8 || top > bottom + 4) return;   // another system
                var overlap = bottom + 0.3 - top;
                if (overlap > 0 && overlap > (need[below] || 0)) need[below] = overlap;
            });
        });
        report.extraStaffSpace = {};
        for (var k in need) {
            var add = Math.ceil(need[k] * 10) / 10;
            curScore.staves[Number(k)].staffUserdist = add;
            report.extraStaffSpace[Number(k) + 1] = add;
        }
        curScore.doLayout(frac(0), frac(-1));
    }

    // J08a: staccato, accent and similar marks centred over their digit,
    // not over the hidden native notehead, and stacked above the digit's
    // own overlay (octave dots, accidentals) with a small gap.
    // J20: the ⑧ mark and its dashed line stay clear of what sits on the
    // digits under them (accents, staccato x, high octave dots). Measure
    // the first segment's ink against everything under it on that staff
    // and raise the whole line where they would touch.
    function raiseOctaveLines() {
        var gap = 0.3, raised = 0;
        var tops = [];
        numberedChords.forEach(function (c) {
            var els = [];
            if (c.staccato) els.push(c.staccato);
            for (var j = 0; j < c.chord.articulations.length; j++)
                if (c.chord.articulations[j].visible) els.push(c.chord.articulations[j]);
            els.forEach(function (e) { tops.push({staffIdx: c.staffIdx, el: e}); });
        });
        inkTexts.forEach(function (c) {
            if (c.kind !== "chordName") tops.push({staffIdx: Number(c.key.split(":")[0]), el: c.el});
        });
        for (var pass = 0; pass < 2; pass++) {
            createdLines.forEach(function (c) {
                if (c.kind !== "octave") return;
                var segs = c.line.spannerSegments;
                for (var i = 0; i < segs.length; i++) {
                    var lb = inkBox(segs[i]), lowest = null;
                    tops.forEach(function (t) {
                        if (t.staffIdx !== c.staffIdx || !t.el.visible) return;
                        var b = inkBox(t.el);
                        if (b.r < lb.l || b.l > lb.r) return;
                        if (b.b < lb.t || b.t > lb.b + 4) return;   // above it, or another system
                        if (lowest === null || b.t < lowest) lowest = b.t;
                    });
                    if (lowest === null) continue;
                    var delta = (lowest - gap) - lb.b;
                    if (delta >= -0.005) continue;
                    segs[i].offset = Qt.point(segs[i].offset.x, segs[i].offset.y + delta);
                    if (pass === 0) raised++;
                }
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        report.octaveLinesRaised = raised;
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
        marks.forEach(function (m) { m.autoplace = true; m.offset = Qt.point(0, 0); });
        curScore.doLayout(frac(0), frac(-1));
        // A rehearsal letter on a system's first bar shares the corner with
        // the bar number, which the plugin API cannot measure: start the
        // letter after a three-digit number instead (J14).
        marks.forEach(function (m) {
            if (m.type !== Element.REHEARSAL_MARK) return;
            var bar = m.parent ? m.parent.parent : null;
            if (!bar || bar.type !== Element.MEASURE) return;
            var prev = bar.prevMeasure;
            if (prev && prev.pagePos.x < bar.pagePos.x) return;   // not first in its system
            var dx = (bar.pagePos.x + 4.0) - inkBox(m).l;
            if (dx > 0) m.offset = Qt.point(m.offset.x + dx, m.offset.y);
        });
        curScore.doLayout(frac(0), frac(-1));
        var obstacles = [];
        // Keyed by staff and bar: pages share coordinates, so only the
        // mark's own bar may count.
        var barOf = function (tick) {
            var m = curScore.firstMeasure;
            while (m && m.nextMeasure && m.nextMeasure.tick.ticks <= tick) m = m.nextMeasure;
            return m ? m.tick.ticks : 0;
        };
        inkTexts.forEach(function (c) { obstacles.push({key: c.key, el: c.el}); });
        timeSigTexts.forEach(function (c) { obstacles.push({key: c.staffIdx + ":0", el: c.el}); });
        numberedChords.forEach(function (c) {
            var key = c.staffIdx + ":" + barOf(c.chord.parent.tick);
            if (c.staccato) obstacles.push({key: key, el: c.staccato});
            for (var j = 0; j < c.chord.articulations.length; j++)
                obstacles.push({key: key, el: c.chord.articulations[j]});
        });
        createdLines.forEach(function (c) {
            if (c.kind !== "octave") return;
            var segs = c.line.spannerSegments;
            if (segs.length) obstacles.push({key: c.staffIdx + ":" + barOf(c.line.spannerTick.ticks), el: segs[0]});
        });
        createdTies.forEach(function (t) {
            var segs = t.spannerSegments;
            if (segs.length) obstacles.push({key: Math.floor(t.track / 4) + ":" + barOf(t.spannerTick.ticks), el: segs[0]});
        });
        // Target page heights, from the overlay under each mark (measured
        // after autoplace has set its horizontal place).
        var targets = marks.map(function (m) {
            var mb = inkBox(m), staffIdx = Math.floor(m.track / 4), top = null;
            // This system's staff line, from a digit in the mark's bar:
            // only ink around it counts (systems can sit close).
            var bar = m.parent ? m.parent.parent : null, base = null;
            inkTexts.forEach(function (c) {
                if (base === null && bar && c.key === staffIdx + ":" + bar.tick.ticks
                        && (c.kind === "digit" || c.kind === "rest" || c.kind === "dash"))
                    base = c.el.pagePos.y - c.el.offset.y;
            });
            if (base === null) return null;
            var key = staffIdx + ":" + (bar ? bar.tick.ticks : -1);
            obstacles.forEach(function (o) {
                if (o.key !== key || !o.el.visible) return;
                var b = inkBox(o.el);
                if (b.r < mb.l - 0.3 || b.l > mb.r + 0.3) return;
                if (b.b < base - 6 || b.t > base + 2) return;
                if (top === null || b.t < top) top = b.t;
            });
            // Close above the system's top row, clear of the overlay on it.
            // Not where autoplace put it: that can be the previous system.
            var bottom = base - 2.0;
            if (top !== null && top - gap < bottom) { bottom = top - gap; raised++; }
            return bottom;
        });
        // Fixed from here on: autoplace would push a mark into the previous
        // system to clear the hidden native layer. Switching it off rebases
        // the offset, so correct against the targets after each layout.
        marks.forEach(function (m) { m.autoplace = false; });
        curScore.doLayout(frac(0), frac(-1));
        for (var pass = 0; pass < 2; pass++) {
            marks.forEach(function (m, k) {
                if (targets[k] === null) return;
                var delta = targets[k] - inkBox(m).b;
                if (Math.abs(delta) > 0.005) m.offset = Qt.point(m.offset.x, m.offset.y + delta);
            });
            curScore.doLayout(frac(0), frac(-1));
        }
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

    // J21: a tie's ends sit just above its digits. The fixed end offsets
    // assume one digit; over a stack (chord on one harmonica) the arc would
    // cut through the upper digits, so lift it above the stack's top.
    function raiseTies() {
        var tops = {};
        inkTexts.forEach(function (c) {
            if (c.kind !== "digit" && c.kind !== "dash") return;
            var k = c.key.split(":")[0] + "@" + c.el.parent.tick;
            var b = inkBox(c.el);
            if (!(k in tops) || b.t < tops[k].t) tops[k] = b;
        });
        var raised = 0;
        for (var pass = 0; pass < 2; pass++) {
            createdTies.forEach(function (tie) {
                var staffIdx = Math.floor(tie.track / 4);
                var segs = tie.spannerSegments;
                if (!segs.length) return;
                var start = tops[staffIdx + "@" + tie.spannerTick.ticks];
                if (!start) return;
                var lb = inkBox(segs[0]);
                if (Math.abs(lb.b - start.t) > 4) return;   // another system
                var delta = (start.t - 0.15) - lb.b;
                if (delta >= -0.01) return;
                for (var k = 0; k < segs.length; k++)
                    segs[k].offset = Qt.point(segs[k].offset.x, segs[k].offset.y + delta);
                if (pass === 0) raised++;
            });
            curScore.doLayout(frac(0), frac(-1));
        }
        report.tiesRaised = raised;
    }

    function centreArticulations() {
        // Turning autoplace off changes an articulation's base (a hidden
        // staccato no longer stacks it), so measure and correct twice.
        for (var pass = 0; pass < 2; pass++) {
            centreArticulationsOnce(pass);
            curScore.doLayout(frac(0), frac(-1));
        }
    }

    function centreArticulationsOnce(pass) {
        var moved = 0;
        numberedChords.forEach(function (c) {
            var arts = [];
            if (c.staccato) arts.push(c.staccato);   // nearest the digit
            for (var j = 0; j < c.chord.articulations.length; j++)
                if (c.chord.articulations[j].visible) arts.push(c.chord.articulations[j]);
            if (!arts.length) return;
            var seg = c.chord.parent, ref = digitRef(seg, c.staffIdx);
            if (!ref) return;
            // The digit's ink centre: StaffText pagePos is not the glyph
            // centre in MuseScore 4.7, so use its bounding box.
            var centre = ref.pagePos.x + ref.bbox.x + ref.bbox.width / 2;
            var top = ref.pagePos.y + ref.bbox.y, ann = seg.annotations, first = c.staffIdx * 4;
            for (var k = 0; k < ann.length; k++)
                if (ann[k].type === Element.STAFF_TEXT && isOverlay(ann[k]) && ann[k].track >= first && ann[k].track < first + 4
                        && !(c.staccato && plainText(ann[k].text) === "x"))
                    top = Math.min(top, ann[k].pagePos.y + ann[k].bbox.y);
            var floor = top - 0.3;
            for (var i = 0; i < arts.length; i++) {
                var a = arts[i], b = a.bbox;
                var dx = centre - (a.pagePos.x + b.x + b.width / 2);
                var dy = floor - (a.pagePos.y + b.y + b.height);
                a.autoplace = false;
                a.offset = Qt.point(a.offset.x + dx, a.offset.y + dy);
                floor -= b.height + 0.15;   // a second mark stacks above
                moved++;
            }
        });
        if (pass === 0) report.articulationsCentred = moved;
    }

    // Numbered-edition spacing by ensemble size, from the validated
    // numbered layouts in layouts/summer/*_Numbered.mss (solo and duet 7.6,
    // quartet and larger 6.1). Vertical spread stays off: staff editions
    // often enable it, and a short page would then stretch the one-line
    // numbered staves apart to fill the page.
    function applyStyle(numberedStaves, chordAtBottom) {
        var s = curScore.style;
        var dist = numberedStaves >= 4 ? 6.1 : 7.6;
        var dense = numberedStaves >= 4;
        var values = {
            minMeasureWidth: 26, measureSpacing: 2.0, minNoteDistance: 0.55,
            barNoteDistance: 2.2, noteBarDistance: 2.5, spacingDensity: 1.5,
            smallNoteMag: 0.6, lastSystemFillLimit: 0, startBarlineSingle: true,
            tieMaxShoulderHeight: 1.2, tieMidWidth: 0.15,
            staffDistance: dist, akkoladeDistance: dist,
            // Chord names hang under a bottom Chord staff, where MuseScore's
            // system spacing does not see them: leave room for that lane.
            minSystemDistance: (dense ? 5.4 : 7) + (chordAtBottom ? 3 : 0),
            maxSystemDistance: (dense ? 8.9 : 10) + (chordAtBottom ? 3 : 0),
            enableVerticalSpread: false, maxPageFillSpread: 0,
            minStaffSpread: 6.5, maxStaffSpread: 6.5, maxAkkoladeDistance: 6.5,
            minSystemSpread: 8.5, maxSystemSpread: 32,
            staffUpperBorder: 7, staffLowerBorder: 7,
            dynamicsFontSize: dense ? 9 : 10,
            showHeader: true, oddHeaderC: "$:workTitle:", evenHeaderC: "$:workTitle:",
            oddHeaderR: "", evenHeaderL: ""
        };
        for (var k in values) {
            try { s.setValue(k, values[k]); } catch (e) { warn("style " + k + ": " + e); }
        }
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

    function placeMarkings(staffIdx, role) {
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
                    a.placement = Placement.BELOW;
                    a.autoplace = false;
                    a.offset = Qt.point(0, role === "chord" ? 4.6 : 3.0);
                    var prevBar = seg.parent.prevMeasure;
                    numberedDynamics.push({el: a, key: staffIdx + ":" + seg.parent.tick.ticks, chord: role === "chord",
                                           prevKey: prevBar ? staffIdx + ":" + prevBar.tick.ticks : null,
                                           measure: seg.parent});
                }
                // Tempo and rehearsal marks: raiseSystemMarks().
            }
            if (seg.segmentType !== Segment.ChordRest) continue;
            var el = seg.elementAt(first);
            if (!el || el.type !== Element.CHORD) continue;
            numberedChords.push({chord: el, staffIdx: staffIdx,
                                 staccato: role === "chord" ? null : staccatoMark(cursor, staffIdx, el)});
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
                tie.visible = !dashTarget && !octaveUpper;
                tie.slurDirection = Direction.UP;
                if (tie.visible) createdTies.push(tie);
            }
        }
    }

    function hideNative(staffIdx, measure) {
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
                if (el.tuplet) {
                    el.tuplet.direction = Direction.UP;
                    if (v > 0) el.tuplet.visible = false;
                }
                if (el.type === Element.CHORD) {
                    el.noStem = true;
                    el.beamMode = Beam.NONE;
                    el.small = true;
                    for (var i = 0; i < el.notes.length; i++) {
                        var n = el.notes[i];
                        n.fixed = true;
                        n.fixedLine = 0;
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
    function configureStaff(staffIdx) {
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
        // Staff-edition extra space (e.g. chord symbols above) does not apply.
        staff.staffUserdist = 0;
    }

    // Chord symbols of a numbered chord part, centred directly under the
    // x/X digit at the prototype's label baseline (J10).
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
        configureStaff(staffIdx);
        var cursor = curScore.newCursor();
        var lastSig = "", run = null;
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
                    if (fl) { fl.el = made; fl.x = item.x; floatingTexts.push(fl); info.floated = (info.floated || 0) + 1; }
                    else if (spacedKinds[item.kind]) createdTexts.push({text: made, seg: cursor.segment, staffIdx: staffIdx, lane: item.kind === "chordName" ? 1 : 0});
                    if (item.kind !== "timesig") inkTexts.push({el: made, key: staffIdx + ":" + data.tick, kind: item.kind});
                    else timeSigTexts.push({el: made, staffIdx: staffIdx});
                    info.items++;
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
            hideNative(staffIdx, m);
            info.measures++;
        }
        closeRun();
        placeMarkings(staffIdx, role);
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
                e.layoutBreakType = LayoutBreak.LINE;
                changed++;
            }
        }
        report.pageBreaksToLines = changed;
    }

    function measureLengths() {
        var out = [];
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) out.push(m.ticks.ticks);
        return out;
    }

    onRun: {
        try {
            report.score = curScore.scoreName;
            // Octave base of the unpointed 1 from the score itself (J01).
            var meta = {chromatic: curScore.metaTag("jianpuChromaticUnpointedC"),
                        bass: curScore.metaTag("jianpuBassUnpointedC")};
            profile = Core.profileFor(meta);
            report.unpointed = profile.unpointed;
            var before = measureLengths();
            report.measureTicks = before;   // as MuseScore loaded the score
            curScore.startCmd("HarpScore jianpu");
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
                convertStaff(part.startTrack / 4, role, firstNumbered);
                firstNumbered = false;
            }
            if (report.staves.length) {
                var rebuild = report.staves.some(function (st) { return st.removed > 0; });
                if (!rebuild) pageBreaksToLines();
                // J14: part names on the first system only.
                for (var q = 0; q < curScore.parts.length; q++)
                    if (curScore.parts[q].shortName) curScore.setInstrumentAbbreviature(curScore.parts[q], fraction(0, 1), "");
                applyStyle(report.staves.length, roles[curScore.nstaves - 1] === "chord");
                finishLines();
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
        }
        reportFile.write(JSON.stringify(report, null, 1));
    }
}
