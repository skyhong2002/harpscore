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
    version: "0.1.0"
    description: "Convert harmonica staves to fixed-C numbered notation (jianpu) or rebuild the overlay after edits. Other staves stay unchanged."
    categoryCode: "composing-arranging-tools"
    requiresScore: true
    thumbnailName: ""

    // Fingerprint colour: renders black, identifies HarpScore overlays.
    readonly property string overlayColor: "#000001"
    readonly property int anchorVoice: 3

    FileIO { id: reportFile; source: Qt.resolvedUrl("last-run.json").toString().replace(/^file:\/\//, "") }

    property var report: ({version: "0.1.0", staves: [], warnings: [], errors: []})

    function warn(msg) { report.warnings.push(msg); console.log("HarpScore: " + msg); }

    function isOverlay(el) {
        return el && String(el.color) === overlayColor;
    }

    function frac(ticks) { return fractionFromTicks(ticks); }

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
        if (!n.userVelocity) return null;  // plain dynamic: keep the strong default
        return Math.round(currentDynamic * (1 + n.userVelocity / 100));
    }

    function readMeasure(staff, staffIdx, measure) {
        var mTick = measure.tick.ticks;
        var sig = measure.timesigNominal;
        var m = {tick: mTick, len: measure.ticks.ticks, num: sig.numerator, den: sig.denominator, events: []};
        var track = staffIdx * 4;
        for (var seg = measure.firstSegment; seg; seg = seg.nextInMeasure) {
            if (seg.segmentType !== Segment.ChordRest) continue;
            for (var v = 1; v < 3; v++) {
                var other = seg.elementAt(track + v);
                if (other && other.type === Element.CHORD)
                    warn("staff " + (staffIdx + 1) + " measure " + measure.no + ": voice " + (v + 1) + " notes are kept native and not numbered");
            }
            var ann = seg.annotations;
            for (var a = 0; a < ann.length; a++)
                if (ann[a].type === Element.DYNAMIC && Math.floor(ann[a].track / 4) === staffIdx && ann[a].velocity > 0)
                    currentDynamic = ann[a].velocity;
            var el = seg.elementAt(track);
            if (!el || (el.type !== Element.CHORD && el.type !== Element.REST)) continue;
            var nominal = el.duration.ticks;
            var parts = durationParts(nominal);
            var ev = {tick: seg.tick - mTick, dur: el.globalDuration.ticks, nominal: nominal,
                      type: parts.type, dots: parts.dots, rest: el.type === Element.REST,
                      tuplet: !!el.tuplet, notes: [], tieIn: false, tieOut: false, velocity: null};
            if (el.type === Element.CHORD) {
                var offset = staff.pitchOffset(frac(seg.tick)); // active ottavas
                for (var i = 0; i < el.notes.length; i++) {
                    var n = el.notes[i];
                    // tpc1 is the concert spelling; tpc follows the Concert
                    // Pitch toggle and would misname transposing parts.
                    ev.notes.push({pitch: n.pitch + offset, tpc: n.tpc1, tieIn: !!n.tieBack});
                    if (n.tieBack) ev.tieIn = true;
                    if (n.tieForward) ev.tieOut = true;
                    var v = effectiveVelocity(n);
                    if (v !== null) ev.velocity = Math.max(ev.velocity || 0, v);
                }
                if (el.graceNotes && el.graceNotes.length)
                    warn("staff " + (staffIdx + 1) + " measure " + measure.no + ": grace notes are not numbered yet");
            }
            m.events.push(ev);
        }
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
            if (seg.segmentType === Segment.ChordRest) {
                var r = seg.elementAt(first + anchorVoice);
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

    // A segment in this staff at exactly `tick`: voice 1 if it has a
    // chord/rest there, otherwise an invisible rest in the anchor voice.
    function cursorAt(cursor, staffIdx, tick) {
        cursor.staffIdx = staffIdx;
        cursor.voice = 0;
        cursor.rewindToTick(tick);
        if (cursor.segment && cursor.tick === tick) return true;
        return ensureAnchor(cursor, staffIdx, tick);
    }

    function anchorVoiceElementCovering(staffIdx, tick) {
        var track = staffIdx * 4 + anchorVoice;
        for (var seg = curScore.firstSegment(); seg && seg.tick <= tick; seg = seg.next) {
            if (seg.segmentType !== Segment.ChordRest) continue;
            var el = seg.elementAt(track);
            if (el && seg.tick <= tick && tick < seg.tick + el.globalDuration.ticks) return {seg: seg, el: el};
        }
        return null;
    }

    function largestPowerTicks(ticks) {
        var p = 1920;
        while (p > ticks && p > 30) p /= 2;
        return p;
    }

    // The anchor voice may only hold HarpScore rests. If the user wrote
    // anything there, never add anchors: addRest() could overwrite it.
    property var anchorBlocked: ({})

    function anchorVoiceIsFree(staffIdx) {
        var track = staffIdx * 4 + anchorVoice;
        for (var seg = curScore.firstSegment(); seg; seg = seg.next) {
            if (seg.segmentType !== Segment.ChordRest) continue;
            var el = seg.elementAt(track);
            if (el && !(el.type === Element.REST && isOverlay(el))) return false;
        }
        return true;
    }

    function ensureAnchor(cursor, staffIdx, tick) {
        if (anchorBlocked[staffIdx]) return false;
        for (var guard = 0; guard < 16; guard++) {
            cursor.staffIdx = staffIdx;
            cursor.voice = anchorVoice;
            cursor.rewindToTick(tick);
            if (cursor.segment && cursor.tick === tick && cursor.element) return true;
            var hit = anchorVoiceElementCovering(staffIdx, tick);
            if (hit) {
                // Position inside the anchor voice itself: rewinding in voice 1
                // would skip to the next voice-1 chord, possibly a later bar.
                cursor.voice = anchorVoice;
                cursor.rewindToTick(hit.seg.tick);
                if (cursor.tick !== hit.seg.tick) break;
                var gap = largestPowerTicks(tick - hit.seg.tick);
                cursor.setDuration(gap, 1920);
                cursor.addRest();
            } else {
                // Voice is empty here: start from the measure's first segment
                // so MuseScore fills the rest of the measure with rests.
                var m = curScore.tick2measure(frac(tick));
                cursor.voice = 0;
                cursor.rewindToTick(m.tick.ticks);
                if (cursor.tick !== m.tick.ticks) break;
                cursor.voice = anchorVoice;
                var first = largestPowerTicks(Math.max(30, tick - m.tick.ticks || m.ticks.ticks));
                cursor.setDuration(first, 1920);
                cursor.addRest();
            }
            markAnchorRests(staffIdx, curScore.tick2measure(frac(tick)));
        }
        warn("could not place an anchor at tick " + tick + " on staff " + (staffIdx + 1));
        return false;
    }

    function markAnchorRests(staffIdx, measure) {
        var track = staffIdx * 4 + anchorVoice;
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

    function addLine(cursor, staffIdx, mTick, line) {
        if (!cursorAt(cursor, staffIdx, mTick + line.start)) return;
        cursor.voice = 0;
        cursor.rewindToTick(mTick + line.start);
        var tl = newElement(Element.TEXTLINE);
        tl.spannerTick = frac(mTick + line.start);
        tl.spannerTicks = frac(Math.max(1, line.end - line.start));
        cursor.add(tl);
        tl.lineWidth = 0.11;
        tl.lineColor = overlayColor;
        tl.autoplace = false;
        tl.offset = Qt.point(0.6, line.y);
        createdLines.push({line: tl, y: line.y, staffIdx: staffIdx});
        return tl;
    }

    property var createdLines: []
    property var createdTies: []

    // Line segments exist only after layout. Underlines never cross a beat,
    // so each has exactly one segment; extend it past the last digit.
    //
    // Target height: the prototype stores these as placement=above with a
    // segment offset y relative to textLinePosAbove. Setting an offset through
    // the API marks it "changed", and the next layout flips anything below the
    // one-line staff to placement=below with a different base. So measure the
    // real position and correct it relative to the staff line instead.
    function finishLines() {
        curScore.doLayout(frac(0), frac(-1));
        var worst = 0, missing = 0;
        for (var pass = 0; pass < 2; pass++) {
            createdLines.forEach(function (c) {
                var start = c.line.startElement;
                if (!start || !start.parent) return;
                // Digit anchor: an overlay text at the line's first event, with
                // its own offset removed. Digits and lines share this base.
                var ann = start.parent.annotations, ref = null;
                var first = c.staffIdx * 4;
                for (var a = 0; a < ann.length; a++) {
                    if (ann[a].type === Element.STAFF_TEXT && isOverlay(ann[a]) && ann[a].track >= first
                            && ann[a].track < first + 4 && /^[0-7xX–]$/.test(ann[a].text.replace(/<[^>]*>/g, ""))) {
                        ref = ann[a].pagePos.y - ann[a].offset.y;
                        break;
                    }
                }
                if (ref === null) { if (pass === 0) missing++; return; }
                var segs = c.line.spannerSegments;
                for (var i = 0; i < segs.length; i++) {
                    var s = segs[i];
                    var delta = (ref + c.y) - s.pagePos.y;
                    if (pass === 0) {
                        s.autoplace = false;
                        s.userOff2 = Qt.point(2.36, 0);
                        s.offset = Qt.point(0.6, s.offset.y + delta);
                    } else {
                        worst = Math.max(worst, Math.abs(delta));
                    }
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
        if (createdTies.length) curScore.doLayout(frac(0), frac(-1));
        report.lineResidual = worst;
        if (missing) warn(missing + " underlines had no digit anchor and kept their default height");
        if (worst > 0.05) warn("underline height residual " + worst.toFixed(3) + " sp");
    }

    // Numbered-edition spacing, from the diff between the staff and
    // numbered layout assets (layouts/summer/*_Numbered.mss).
    function applyStyle(numberedStaves) {
        var s = curScore.style;
        var dense = numberedStaves >= 4;
        var values = {
            minMeasureWidth: 26, measureSpacing: 2.0, minNoteDistance: 0.55,
            barNoteDistance: 2.2, noteBarDistance: 2.5, spacingDensity: 1.5,
            smallNoteMag: 0.6, lastSystemFillLimit: 0, startBarlineSingle: true,
            tieMaxShoulderHeight: 1.2, tieMidWidth: 0.15,
            // Validated Entertainer editions: duet 7.6, quartet 7.5 with a
            // tighter system gap and smaller dynamics.
            staffDistance: dense ? 7.5 : 7.6, akkoladeDistance: dense ? 7.5 : 7.6,
            minSystemDistance: dense ? 5.4 : 7, maxSystemDistance: dense ? 8.9 : 10,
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

    // Dynamics, tempo and ties on a numbered staff (prototype offsets).
    function placeMarkings(staffIdx, role, isTopStaff) {
        var first = staffIdx * 4, last = first + 3;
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
                    a.offset = Qt.point(0, role === "chord" ? 6.2 : 4.35);
                }
                // Tempo and rehearsal marks keep autoplace: fixed prototype
                // offsets depend on that score's system spacing.
            }
            if (seg.segmentType !== Segment.ChordRest) continue;
            var el = seg.elementAt(first);
            if (!el || el.type !== Element.CHORD) continue;
            for (var n = 0; n < el.notes.length; n++) {
                var tie = el.notes[n].tieForward;
                if (!tie) continue;
                var next = tie.endNote ? tie.endNote.parent : null;
                // A tied continuation shown as an extension dash has no arc (J06).
                var rel = next ? next.parent.tick - next.parent.parent.tick.ticks : -1;
                var dashTarget = next && rel !== 0 && rel % 480 === 0 && next.globalDuration.ticks >= 480;
                // Every stacked pitch keeps its own tie chain (J21).
                tie.visible = !dashTarget;
                tie.slurDirection = Direction.UP;
                if (tie.visible) createdTies.push(tie);
            }
        }
    }

    function hideNative(staffIdx, measure) {
        var track = staffIdx * 4;
        for (var seg = measure.firstSegment; seg; seg = seg.nextInMeasure) {
            if (seg.segmentType !== Segment.ChordRest) continue;
            var el = seg.elementAt(track);
            if (!el) continue;
            // Tuplet bracket and number sit above their digits (J23).
            if (el.tuplet) el.tuplet.direction = Direction.UP;
            if (el.type === Element.CHORD) {
                el.noStem = true;
                el.beamMode = Beam.NONE;
                el.small = true;
                for (var i = 0; i < el.notes.length; i++) {
                    var n = el.notes[i];
                    n.fixed = true;
                    n.fixedLine = 0;
                    n.visible = (i === 0);
                    n.color = "#00ffffff";
                    if (n.accidental) n.accidental.visible = false;
                    for (var d = 0; d < n.dots.length; d++) n.dots[d].visible = false;
                }
            } else if (el.type === Element.REST) {
                el.color = "#00ffffff";
                // The API exposes no rest NoteDots; an invisible rest keeps its
                // spacing and also hides the native augmentation dot (J22).
                if (durationParts(el.duration.ticks).dots) el.visible = false;
            }
            seg.leadingSpace = (seg.tick - measure.tick.ticks) % 480 === 0 ? 0.75 : 0.4;
        }
    }

    function configureStaff(staffIdx) {
        var st = newElement(Element.STAFFTYPE_CHANGE);
        var c = curScore.newCursor();
        c.staffIdx = staffIdx; c.voice = 0; c.rewind(Cursor.SCORE_START);
        c.add(st);
        st.staffLines = 1;
        st.staffInvisible = true;
        st.staffStemless = true;
        st.staffShowLedgerlines = false;
        st.staffGenClef = false;
        st.staffGenKeysig = false;
        st.staffGenTimesig = false;
        var staff = curScore.staves[staffIdx];
        staff.staffBarlineSpanFrom = -2;
        staff.staffBarlineSpanTo = 2;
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
                                       x: 0.6, y: 4.4, size: 9, family: "Avenir Next", baseline: true});
            }
        }
        return items;
    }

    // The bottom staff has no staff below to connect to. For a chord part,
    // extend its barline through the chord-symbol row so it matches the
    // other staves' segment length (one staff distance).
    function extendLastBarline(roles) {
        var last = curScore.nstaves - 1;
        if (roles[last] !== "chord") return;
        var dist = Number(curScore.style.value("staffDistance")) || 7.5;
        curScore.staves[last].staffBarlineSpanTo = Math.round(2 * dist) - 2;
    }

    function hasStaffTypeChange(staffIdx) {
        var m = curScore.firstMeasure;
        var els = m ? m.elements : [];
        for (var i = 0; i < els.length; i++)
            if (els[i].type === Element.STAFFTYPE_CHANGE && els[i].staff && els[i].staff.idx === staffIdx) return true;
        return false;
    }

    // ----------------------------------------------------------------- run

    function convertStaff(staffIdx, role, firstNumbered) {
        var staff = curScore.staves[staffIdx];
        var info = {staff: staffIdx + 1, role: role, removed: clearOverlays(staffIdx), measures: 0, items: 0, lines: 0};
        currentDynamic = 80;
        if (!anchorVoiceIsFree(staffIdx)) {
            anchorBlocked[staffIdx] = true;
            warn("staff " + (staffIdx + 1) + ": voice " + (anchorVoice + 1) + " has your notes or rests, so dashes and dots between attacks are skipped");
        }
        if (!hasStaffTypeChange(staffIdx)) configureStaff(staffIdx);
        var cursor = curScore.newCursor();
        var lastSig = "";
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) {
            var data = readMeasure(staff, staffIdx, m);
            var plan = Core.planMeasure(data, role, Core.DEFAULT_PROFILE);
            plan.warnings.forEach(function (w) { warn("staff " + (staffIdx + 1) + " measure " + m.no + ": " + w); });
            var sig = Core.timeSigLabel(data.num, data.den);
            if (firstNumbered && sig !== lastSig)
                plan.items.push({tick: 0, kind: "timesig", text: sig, x: -3.4, y: -1.6, size: 9, family: "Avenir Next"});
            lastSig = sig;
            if (role === "chord") chordNames(staffIdx, m).forEach(function (it) { plan.items.push(it); });
            plan.items.forEach(function (item) {
                if (cursorAt(cursor, staffIdx, data.tick + item.tick)) { addText(cursor, item); info.items++; }
            });
            plan.lines.forEach(function (line) {
                if (addLine(cursor, staffIdx, data.tick, line)) info.lines++;
            });
            hideNative(staffIdx, m);
            info.measures++;
        }
        placeMarkings(staffIdx, role, staffIdx === 0);
        hideOttavas(staffIdx);
        report.staves.push(info);
    }

    onRun: {
        try {
            report.score = curScore.scoreName;
            curScore.startCmd("HarpScore jianpu");
            var firstNumbered = true, roles = {};
            for (var p = 0; p < curScore.parts.length; p++) {
                var part = curScore.parts[p];
                var role = Core.roleForPart(part.instrumentId, [part.longName, part.shortName, part.partName]);
                if (!role) continue;
                roles[part.startTrack / 4] = role;
                convertStaff(part.startTrack / 4, role, firstNumbered);
                firstNumbered = false;
            }
            if (report.staves.length) {
                applyStyle(report.staves.length);
                extendLastBarline(roles);
                finishLines();
            }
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
