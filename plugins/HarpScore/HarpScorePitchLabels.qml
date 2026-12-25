import QtQuick
import MuseScore 3.0
import FileIO 3.0
import "jianpu-core.js" as Core
import "pitch-layout.js" as Layout

MuseScore {
    title: "HarpScore: Staff + Pitch Numbers"
    description: "Add or rebuild handwritten fixed-C pitch numbers above harmonica notes. Keep the staff and its rhythm."
    categoryCode: "composing-arranging-tools"
    version: "1.0"
    requiresScore: true
    readonly property string labelColor: Core.PITCH_LABEL_COLOR
    FileIO { id: file; source: decodeURIComponent(Qt.resolvedUrl("last-run.json").toString().replace(/^file:\/\//, "")) }
    property var renderedInk: null
    property var report: ({mode:"pitch-labels", staves:[], errors:[], warnings:[], removed:0, labels:0})

    // Restore only offsets and flexible gaps that still match our last
    // result. A previous inline cue must not block the next pitch row.
    function restoreDirections() {
        var raw=curScore.metaTag("harpscorePitchCueLayout");
        if (!raw) return;
        var saved=JSON.parse(raw);
        for (var seg=curScore.firstSegment(); seg; seg=seg.next)
            for (var a of seg.annotations) {
                if (a.type!==Element.STAFF_TEXT) continue;
                var entry=saved.text[a.eid];
                if (entry && Math.abs(a.offset.x-entry[3])<0.001 && Math.abs(a.offset.y-entry[4])<0.001) {
                    a.autoplace=entry[2];
                    a.offset=Qt.point(entry[0],entry[1]);
                }
            }
        for (var m=curScore.firstMeasure; m; m=m.nextMeasure) {
            var gap=saved.gaps[m.eid];
            if (!gap) continue;
            var spacer=m.vspacerUp(0);
            if (spacer && Math.abs(spacer.space-gap[1])<0.001) spacer.space=gap[0];
        }
        curScore.setMetaTag("harpscorePitchCueLayout","");
    }

    function resetLabels() {
        var old = [];
        for (var seg = curScore.firstSegment(); seg; seg = seg.next)
            for (var a of seg.annotations) {
                if (a.type !== Element.STAFF_TEXT) continue;
                if (String(a.color) === "#000001")
                    throw new Error("Start with the staff score, not a converted Jianpu edition.");
                if (String(a.color) === labelColor) old.push(a);
            }
        old.forEach(function (el) { removeElement(el); });
        report.removed = old.length;
    }

    // Use real system geometry before inserting anything. All coordinates
    // below are page coordinates in staff spaces, not absolute screen pixels.
    function obstacle(row, el) {
        if (row.page || !el || !el.visible) return;
        var p = el.pagePos, b = el.bbox;
        if (!(b.width > 0 && b.height > 0)) return;
        var box = {l:p.x+b.x, r:p.x+b.x+b.width, t:p.y+b.y, b:p.y+b.y+b.height};
        row.ink.push(box);
        return box;
    }

    function ledgerInk(row, note, staffY) {
        // Ledger lines are generated during engraving and have no segment.
        var p = note.pagePos, x = p.x+note.bbox.x, width = note.bbox.width;
        var above = p.y < staffY, distance = above ? staffY-p.y : p.y-staffY-4;
        for (var step=1; step<=distance+0.01; step++) {
            var y = staffY+(above ? -step : 4+step);
            row.ink.push({l:x-0.34, r:x+width+0.34, t:y-0.09, b:y+0.09});
        }
    }

    function spanInk(systems, sp) {
        if (!sp || !sp.visible) return;
        for (var part of sp.spannerSegments)
            for (var r of systems)
                if (part.parent && part.parent.is(r.system)) { obstacle(r,part); break; }
    }

    // A generated multimeasure rest draws copies with transient IDs. Use
    // their printed bounds, but save and edit the source annotations so a
    // rebuild can restore the heading even when the rests regroup.
    function sourceText(measure, tick, printed) {
        for (var segment of measure.segments) {
            if (segment.tick!==tick) continue;
            for (var a of segment.annotations)
                if (a.type===Element.STAFF_TEXT && a.track===printed.track && a.text===printed.text)
                    return a;
        }
        return null;
    }

    function collect(roles, profile, directions) {
        var systems = [], ties = [], m = curScore.firstMeasure;
        var pages = !directions && renderedInk ? JSON.parse(renderedInk.read()) : null;
        var px = curScore.style.value("spatium") * 240 / 1200;
        if (pages && pages.length !== curScore.pages.length) throw new Error("Source page count changed");
        if (!directions) report.renderedInk = !!pages;
        for (var sys of curScore.systems) {
            if (!sys.firstMeasure) continue;
            var row = {ink:[], groups:{}, system:sys, page:pages && pages[sys.parent.pagenumber], px:px, staffY:{}};
            systems.push(row);
            var last = sys.lastMeasure.tick.ticks;
            for (; m && m.tick.ticks <= last; m = m.nextMeasure) {
                // The displayed measure owns the rest count, measure number
                // and rehearsal marks. Its hidden source bars have zero width.
                var printed = directions && m.mmRest ? m.mmRest : m;
                if (directions && printed.bbox.width<=0) continue;
                if (typeof printed.measureNumber === "function") obstacle(row, printed.measureNumber(0));
                for (var seg of printed.segments) {
                    if (!pages && !directions && seg.segmentType === Segment.EndBarLine)
                        row.ink.push({l:seg.pagePos.x-0.15, r:seg.pagePos.x+0.2,
                                      t:sys.firstMeasure.pagePos.y, b:sys.firstMeasure.pagePos.y+sys.bbox.height});
                    for (var a of seg.annotations) {
                        var box = obstacle(row,a);
                        if (!directions || !box || a.type!==Element.STAFF_TEXT) continue;
                        var text = String(a.text).replace(/<[^>]*>/g,"").trim();
                        box.el=m.mmRest ? sourceText(m,seg.tick,a) : a;
                        if (!box.el) continue;
                        box.staff=Math.floor(a.track/4); box.tick=seg.tick; box.bar=m.no+1;
                        if (String(a.color)===labelColor) box.pitch=text;
                        else if (a.placement===Placement.ABOVE) {
                            box.cue=Layout.isPitchCue(text);
                            box.heading=!box.cue && !a.autoplace;
                        }
                    }
                    for (var st = 0; st < curScore.nstaves; st++) {
                        var notes = [], anchor = null, voice = 0;
                        for (var v = 0; v < 4; v++) {
                            var c = seg.elementAt(st*4+v);
                            if (!c || !c.visible || c.type === Element.BAR_LINE) continue;
                            if (c.type === Element.CHORD) row.staffY[st] = c.pagePos.y;
                            if (c.type === Element.REST && row.staffY[st] === undefined) row.staffY[st] = c.pagePos.y-c.posY;
                            if (c.type !== Element.CHORD) { obstacle(row,c); continue; }
                            if (!pages) {
                                // A beamed chord's union box would fill the white
                                // space beside its stem, especially for octaves.
                                if (c.beam && c.stem) {
                                    obstacle(row,c.stem);
                                    obstacle(row,c.beam);
                                } else obstacle(row,c);
                                obstacle(row,c.tuplet);
                                for (var art of c.articulations) obstacle(row,art);
                            }
                            for (var n of c.notes) {
                                if (!pages) {
                                    obstacle(row,n);
                                    ledgerInk(row,n,c.pagePos.y);
                                    obstacle(row,n.accidental);
                                    if (n.tieForward) ties.push(n.tieForward);
                                }
                                if (!roles[st] || !n.visible || n.tieBack) continue;
                                if (!anchor) { anchor = n; voice = v; }
                                notes.push({pitch:n.pitch+curScore.staves[st].pitchOffset(seg.fraction)});
                            }
                        }
                        if (!anchor) continue;
                        var labels = Core.pitchLabels(notes,roles[st].role,profile);
                        var x = anchor.pagePos.x + anchor.bbox.x + anchor.bbox.width/2;
                        var y = anchor.parent.pagePos.y;
                        var group = row.groups[st] || (row.groups[st] = []);
                        group.push({x:x, y:y, dx:x-seg.pagePos.x, tick:seg.tick, voice:voice, labels:labels, bar:m.no+1});
                        if (Core.isOctavePair(notes)) report.octaves++;
                        roles[st].labels += labels.length;
                        report.labels += labels.length;
                    }
                }
            }
        }
        if (!pages) {
            for (var sp of curScore.spanners) spanInk(systems,sp);
            for (var tie of ties) spanInk(systems,tie);
        }
        return systems;
    }

    // Run after centring the glyphs so the menu and batch paths see the
    // same final type sizes, staff changes, accidentals and measure numbers.
    function fitDirections() {
        var rows = collect({},null,true);
        var saved={text:{},gaps:{}};
        report.inlineCues=0;
        for (var i=0; i<rows.length; i++) {
            var row=rows[i], system=row.system;
            var changes=Layout.fitPlayerCues(row.ink,system.firstMeasure.pagePos.x);
            for (var change of changes) {
                var a=change.box.el;
                if (change.box.cue) report.inlineCues++;
                var x=a.offset.x, y=a.offset.y;
                saved.text[a.eid]=[x,y,a.autoplace,x+change.dx,y+change.dy];
                a.autoplace=false;
                a.offset=Qt.point(x+change.dx,y+change.dy);
            }
            // In reflowed single-staff parts only, trim existing flexible up
            // spacers by at most the space actually vacated above this staff.
            if (!changes.length || !i || curScore.nstaves!==1 || !curScore.metaTag("harpscorePitchRowSize") ||
                    rows[i-1].system.parent.pagenumber!==system.parent.pagenumber) continue;
            var saving=Layout.reclaimedSpace(rows[i-1].ink,row.ink,changes);
            if (saving<0.15) continue;
            var last=system.lastMeasure.tick.ticks;
            for (var m=system.firstMeasure; m && m.tick.ticks<=last; m=m.nextMeasure) {
                var spacer=m.vspacerUp(0);
                if (spacer && spacer.space>saving) {
                    saved.gaps[m.eid]=[spacer.space,spacer.space-saving];
                    spacer.space-=saving;
                }
            }
        }
        if (report.inlineCues) curScore.setMetaTag("harpscorePitchCueLayout",JSON.stringify(saved));
    }

    function glyph(cursor, text, size, x, y, font) {
        var t = newElement(Element.STAFF_TEXT);
        t.text = text;
        cursor.add(t);
        t.fontFace = font || "MuseJazz Text";
        t.fontSize = size;
        t.fontStyle = 0;
        t.sizeSpatiumDependent = true;
        t.align = Align.LEFT | Align.BASELINE;
        t.autoplace = false;
        t.placement = Placement.ABOVE;
        t.color = labelColor;
        t.offset = Qt.point(x,y);
        return {el:t, x:x};
    }

    function draw(cursor, item, st, marks) {
        cursor.staffIdx = st;
        cursor.voice = item.voice;
        cursor.rewindToTick(item.tick);
        if (!cursor.segment || cursor.tick !== item.tick) throw new Error("Missing note at tick " + item.tick);
        var s = item.scale, y = item.baseline - (1.36+0.46*Math.max(0,item.labels[0].octave))*s;
        item.dx += item.shift;
        for (var label of item.labels) {
            var baseline = y + (1.36 + 0.46*Math.max(0,label.octave))*s;
            marks.push(glyph(cursor,label.digit,9*s,item.dx,baseline));
            if (label.mark)
                marks.push(glyph(cursor,label.mark,6.6*s,item.dx-0.75*s,baseline-0.57*s));
            for (var j = 0; j < Math.abs(label.octave); j++) {
                var dot = label.octave > 0 ? -1.7-j*0.46 : 0.34+j*0.46;
                marks.push(glyph(cursor,"•",5*s,item.dx,baseline+(dot+0.35)*s,"Arial"));
            }
            y += (1.65+0.46*Math.abs(label.octave))*s;
        }
    }

    onRun: {
        var started = false;
        try {
            var profile = Core.profileFor({chromatic:curScore.metaTag("jianpuChromaticUnpointedC"),
                                           bass:curScore.metaTag("jianpuBassUnpointedC")});
            var roles = {};
            for (var p of curScore.parts) {
                var role = Core.roleForPart(p.instrumentId,[p.longName,p.shortName,p.partName]);
                if (!p.show || !role || role === "chord" || !curScore.staves[p.startTrack/4].show) continue;
                var st = p.startTrack/4;
                roles[st] = {staff:st+1,role:role,labels:0};
                report.staves.push(roles[st]);
            }
            if (!report.staves.length) throw new Error("No pitched harmonica parts found.");
            var setting = curScore.metaTag("harpscorePitchRowSize");
            var rowSize = setting ? Number(setting) : 0;
            if (setting && !(rowSize >= 9 && rowSize <= 16))
                throw new Error("Expected harpscorePitchRowSize between 9 and 16");
            curScore.startCmd("HarpScore pitch numbers");
            started = true;
            restoreDirections();
            resetLabels();
            if (report.removed) curScore.doLayout(fraction(0,1),fraction(-1,1));
            report.octaves=0;
            var rows = collect(roles,profile);
            var cursor = curScore.newCursor(), marks = [];
            for (var row of rows)
                for (var key in row.groups) {
                    var ceiling = 1.0;
                    for (var prev = Number(key)-1; prev>=0; prev--) {
                        if (row.staffY[prev] !== undefined) { ceiling = row.staffY[prev]+4.23; break; }
                    }
                    var group = row.groups[key];
                    for (var e of group) e.ceiling = ceiling;
                    if (!rowSize || !Layout.placePitchLine(row,group,rowSize)) {
                        if (rowSize) report.warnings.push("No clear pitch row at bar "+group[0].bar);
                        Layout.placePitchRow(row,group);
                    }
                    for (var e of group) if (e.tight) {
                        report.warnings.push("Check bar "+e.bar+", staff "+(Number(key)+1)+", tick "+e.tick);
                    }
                    for (var item of row.groups[key]) draw(cursor,item,Number(key),marks);
                }
            curScore.doLayout(fraction(0,1),fraction(-1,1));
            for (var mark of marks) {
                var t = mark.el, b = t.bbox;
                t.offset = Qt.point(mark.x-b.x-b.width/2,t.offset.y);
            }
            curScore.doLayout(fraction(0,1),fraction(-1,1));
            fitDirections();
            curScore.endCmd();
        } catch (err) {
            if (started) curScore.endCmd(true);
            report.errors.push(String(err)+" "+err.stack);
        }
        file.write(JSON.stringify(report,null,1));
    }
}
