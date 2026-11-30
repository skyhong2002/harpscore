import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MuseScore 3.0
import "jianpu-core.js" as Core

// HarpScore: set each part to a harmonica-ensemble role. Changes instrument
// (sound and range) and names only; notes, rhythms and velocities stay as
// they are. Run "HarpScore Jianpu" afterwards for the numbered edition.
MuseScore {
    id: root
    title: "HarpScore Ensemble: Harmonica Parts"
    version: "0.1.0"
    description: "Assign chromatic, chord, bass or keep to each part and apply HarpScore's harmonica instruments, names and chord rhythm notation."
    categoryCode: "composing-arranging-tools"
    requiresScore: true
    pluginType: "dialog"
    width: 460
    height: 140 + partModel.count * 40

    // Instruments validated in the HarpScore layouts (layouts/summer).
    readonly property var instrumentFor: ({
        melody: "harmonica-c16c",
        chord: "concertina",          // reed sound; staff shows x/X rhythm
        bass: "bass-harmonica"
    })
    readonly property var roles: ["keep", "melody", "chord", "bass"]
    readonly property var roleLabels: ["Keep", "Chromatic", "Chord", "Bass (DB H.)"]

    ListModel { id: partModel }

    Component.onCompleted: {
        if (!curScore) return;
        for (var i = 0; i < curScore.parts.length; i++) {
            var p = curScore.parts[i];
            var role = Core.roleForPart(p.instrumentId, [p.longName, p.shortName, p.partName]);
            partModel.append({name: p.longName || p.partName || ("Part " + (i + 1)),
                              roleIndex: Math.max(0, roles.indexOf(role || "keep"))});
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8
        Label { text: "Harmonica role for each part"; font.bold: true }
        Repeater {
            model: partModel
            RowLayout {
                // Keep the delegate row: ComboBox.activated(index) would
                // shadow it inside the handler.
                readonly property int row: index
                Layout.fillWidth: true
                Label { text: model.name; Layout.fillWidth: true; elide: Text.ElideRight }
                ComboBox {
                    model: root.roleLabels
                    currentIndex: roleIndex
                    onActivated: function (choice) { partModel.setProperty(parent.row, "roleIndex", choice); }
                }
            }
        }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            Button { text: "Cancel"; onClicked: quit() }
            Button { text: "Apply"; highlighted: true; onClicked: { apply(); quit(); } }
        }
    }

    function apply() {
        var melodyCount = 0, total = 0, chordStaves = [];
        for (var i = 0; i < partModel.count; i++)
            if (roles[partModel.get(i).roleIndex] === "melody") total++;
        curScore.startCmd("HarpScore ensemble");
        // Read parts first: replacing an instrument may rebuild the part list.
        var parts = [];
        for (var j = 0; j < curScore.parts.length; j++) parts.push(curScore.parts[j]);
        for (var k = 0; k < parts.length && k < partModel.count; k++) {
            var role = roles[partModel.get(k).roleIndex];
            if (role === "keep") continue;
            var part = parts[k];
            if (part.instrumentId !== instrumentFor[role]) curScore.replaceInstrument(part, instrumentFor[role]);
            var name = role === "chord" ? "Chord H." : role === "bass" ? "DB H."
                     : total > 1 ? "Chromatic H. " + (++melodyCount) : "Chromatic H.";
            var shortName = role === "chord" ? "Chord" : role === "bass" ? "Bass"
                          : total > 1 ? "Harm. " + melodyCount : "Harm.";
            curScore.setInstrumentName(part, fraction(0, 1), name);
            curScore.setInstrumentAbbreviature(part, fraction(0, 1), shortName);
            if (role === "chord") { formatChordStaff(part.startTrack / 4); chordStaves.push(part.startTrack / 4); }
        }
        // Dynamics need laid-out chord symbols to measure against.
        if (chordStaves.length) {
            curScore.doLayout(fraction(0, 1), fraction(-1, 1));
            chordStaves.forEach(placeDynamicsBelowSymbols);
        }
        curScore.endCmd();
    }

    // Chord harmonica in staff notation (A07a, J10, D123): a one-line
    // rhythm staff without clef or key signature; chord symbols and
    // dynamics below; stems up so they stay close to the noteheads; slash
    // heads (a thick stroke for quarters and shorter, an open diamond for
    // halves and longer). All reeds keep their pitches for playback; only
    // the display changes. Not the "cross" group: on a pitched staff
    // MuseScore turns cross heads into dead (muted) notes.
    // The Chord staff's own line: every reed is fixed on it, so any note in
    // the measure gives its page y. Null for a measure of rests.
    function lineY(staffIdx, measure) {
        for (var seg = measure.firstSegment; seg; seg = seg.nextInMeasure)
            for (var t = staffIdx * 4; t < staffIdx * 4 + 4; t++) {
                var el = seg.segmentType === Segment.ChordRest ? seg.elementAt(t) : null;
                if (el && el.type === Element.CHORD) return el.notes[0].pagePos.y;
            }
        return null;
    }

    function staffAnnotations(staffIdx, type) {
        var out = [], first = staffIdx * 4;
        for (var m = curScore.firstMeasure; m; m = m.nextMeasure) {
            var y = lineY(staffIdx, m);
            for (var seg = m.firstSegment; seg; seg = seg.nextInMeasure) {
                var ann = seg.annotations;
                for (var a = 0; a < ann.length; a++)
                    if (ann[a].type === type && ann[a].track >= first && ann[a].track < first + 4)
                        out.push({el: ann[a], line: y});
            }
        }
        return out;
    }

    // Dynamics form their own lane under the chord-symbol lane (J10, J32):
    // find the lowest symbol bottom on this staff, then put every dynamic's
    // top a small gap below it. Offsets are measured and corrected after
    // layout, because MuseScore rebases offsets set through the API.
    function placeDynamicsBelowSymbols(staffIdx) {
        var lane = 0, haveLane = false;
        staffAnnotations(staffIdx, Element.HARMONY).forEach(function (h) {
            if (h.line === null || !h.el.visible) return;
            lane = Math.max(lane, h.el.pagePos.y + h.el.bbox.y + h.el.bbox.height - h.line);
            haveLane = true;
        });
        if (!haveLane) return;
        for (var pass = 0; pass < 2; pass++) {
            staffAnnotations(staffIdx, Element.DYNAMIC).forEach(function (d) {
                if (d.line === null) return;
                var delta = (d.line + lane + 0.4) - (d.el.pagePos.y + d.el.bbox.y);
                if (pass === 0) {
                    d.el.placement = Placement.BELOW;
                    d.el.autoplace = false;
                }
                if (Math.abs(delta) > 0.01) d.el.offset = Qt.point(d.el.offset.x, d.el.offset.y + delta);
            });
            curScore.doLayout(fraction(0, 1), fraction(-1, 1));
        }
    }

    function formatChordStaff(staffIdx) {
        var hasChange = false, els = curScore.firstMeasure ? curScore.firstMeasure.elements : [];
        for (var e = 0; e < els.length; e++)
            if (els[e].type === Element.STAFFTYPE_CHANGE && els[e].staff && els[e].staff.idx === staffIdx) hasChange = true;
        if (!hasChange) {
            var c = curScore.newCursor();
            c.staffIdx = staffIdx; c.voice = 0; c.rewind(Cursor.SCORE_START);
            var st = newElement(Element.STAFFTYPE_CHANGE);
            c.add(st);
            st.staffLines = 1;
            st.staffGenClef = false;
            st.staffGenKeysig = false;
            st.staffShowLedgerlines = false;
        }
        var first = staffIdx * 4;
        for (var seg = curScore.firstSegment(); seg; seg = seg.next) {
            if (seg.segmentType !== Segment.ChordRest) continue;
            // Chord symbols sit below the rhythm in staff notation too (J10, D122).
            var ann = seg.annotations;
            for (var a = 0; a < ann.length; a++)
                if (ann[a].type === Element.HARMONY && ann[a].track >= first && ann[a].track < first + 4)
                    ann[a].placement = Placement.BELOW;
            for (var t = first; t < first + 4; t++) {
                var ch = seg.elementAt(t);
                if (!ch || ch.type !== Element.CHORD) continue;
                ch.stemDirection = Direction.UP;
                for (var n = 0; n < ch.notes.length; n++) {
                    var note = ch.notes[n];
                    note.headGroup = NoteHeadGroup.HEAD_SLASH;
                    note.fixed = true;
                    note.fixedLine = 0;
                    if (note.accidental) note.accidental.visible = false;
                }
            }
        }
    }
}
