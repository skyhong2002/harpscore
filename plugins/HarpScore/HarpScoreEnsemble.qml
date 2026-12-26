import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MuseScore 3.0
import "jianpu-core.js" as Core

// HarpScore: set each part to a harmonica-ensemble role. Sets instruments,
// names and Chord rhythm notation; notes, rhythms and velocities stay as
// they are. Run "HarpScore Jianpu" afterwards for the numbered edition.
MuseScore {
    id: root
    title: "HarpScore Ensemble: Harmonica Parts"
    version: "0.2.0"
    description: "Assign chromatic, chord, bass or keep to each part and apply HarpScore's harmonica instruments, names and chord rhythm notation."
    categoryCode: "composing-arranging-tools"
    requiresScore: true
    pluginType: "dialog"
    width: 500
    height: 178 + Math.min(8, Math.max(1, partModel.count)) * 44
    focus: true
    Keys.onEscapePressed: quit()

    // Instruments validated in the HarpScore layouts (layouts/summer).
    readonly property var instrumentFor: ({
        melody: "harmonica-c16c",
        chord: "concertina",          // reed sound; pitched playback under a rhythmic staff
        bass: "bass-harmonica"
    })
    readonly property var roles: ["keep", "melody", "chord", "bass"]
    // Only the controls are localized. The preview and score use the same part names.
    readonly property bool chinese: /^zh_(TW|HK|MO)$/.test(Qt.locale().name)
    readonly property var roleLabels: chinese ? ["保留原設定", "半音階口琴", "和弦口琴", "低音口琴"]
                                              : ["Keep", "Chromatic", "Chord", "Bass (DB H.)"]

    ListModel { id: partModel }

    // D124/D128. Preview the same names Apply will write, including
    // renumbering the other chromatic parts when one role changes.
    readonly property var assignedNames: {
        var total = 0, melodyCount = 0, names = [];
        for (var i = 0; i < partModel.count; i++)
            if (roles[partModel.get(i).roleIndex] === "melody") total++;
        for (var j = 0; j < partModel.count; j++) {
            var part = partModel.get(j), role = roles[part.roleIndex];
            names.push(role === "keep" ? part.name : role === "chord" ? "Chord" : role === "bass" ? "DB H."
                       : total > 1 ? "C H. " + (++melodyCount) : "C H.");
        }
        return names;
    }

    // Apply formats every Chord staff, even with its existing name and instrument.
    function newInstrument(i) {
        var part = partModel.get(i), role = roles[part.roleIndex];
        return role !== "keep" && part.instrument !== instrumentFor[role];
    }
    function renames(i) {
        var part = partModel.get(i);
        return roles[part.roleIndex] !== "keep" && (assignedNames[i] !== part.longName || part.shortName !== "");
    }
    readonly property int changeCount: {
        var count = 0;
        for (var i = 0; i < partModel.count; i++)
            if (renames(i) || newInstrument(i) || roles[partModel.get(i).roleIndex] === "chord") count++;
        return count;
    }

    Component.onCompleted: {
        if (!curScore) return;
        for (var i = 0; i < curScore.parts.length; i++) {
            var p = curScore.parts[i];
            var role = Core.roleForPart(p.instrumentId, [p.longName, p.shortName, p.partName]);
            if (role === "chord" && !curScore.staves[p.startTrack / 4].show) role = "keep";
            partModel.append({name: p.longName || p.partName || ("Part " + (i + 1)), instrument: String(p.instrumentId || ""),
                              longName: p.longName || "", shortName: p.shortName || "",
                              roleIndex: Math.max(0, roles.indexOf(role || "keep"))});
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: root.width < 425 ? 12 : 18
        spacing: 10

        Label { text: root.chinese ? "口琴聲部角色" : "Harmonica roles"; font.bold: true; font.pixelSize: 18 }
        Label {
            id: instructions
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: root.chinese ? (partModel.count ? "更改樂器與聲部名稱，和弦口琴改用節奏記譜。選「保留原設定」則不變。"
                                                   : "沒有可指定的聲部。請開啟至少含一個聲部的樂譜。")
                  : partModel.count ? "Sets instruments and names, plus rhythm notation for Chord. Choose Keep to leave a part unchanged."
                                  : "No parts to assign. Open a score with at least one part."
        }

        // Keep the actions on screen even for a full orchestral score.
        Flickable {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: rows.height
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {
                id: scrollBar
                policy: list.contentHeight > list.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            }

            Column {
                id: rows
                width: list.width - (list.contentHeight > list.height ? scrollBar.width + 6 : 0)
                spacing: 6
                Repeater {
                    model: partModel
                    RowLayout {
                        id: partRow
                        readonly property int row: index
                        readonly property string partName: model.name
                        width: rows.width
                        height: Math.max(36, roleBox.implicitHeight, labels.implicitHeight)
                        spacing: 10
                        Label {
                            text: (partRow.row + 1) + "."
                            Layout.preferredWidth: 28
                            horizontalAlignment: Text.AlignRight
                            Accessible.ignored: true
                        }
                        ColumnLayout {
                            id: labels
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 0
                            Label {
                                text: partRow.partName
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                                HoverHandler { id: hover }
                                ToolTip.visible: truncated && (hover.hovered || roleBox.visualFocus)
                                ToolTip.text: partRow.partName
                            }
                            Label {
                                id: preview
                                readonly property string newName: root.assignedNames[partRow.row] || ""
                                // roleIndex keeps both bindings current.
                                readonly property bool renamed: roleIndex >= 0 && root.renames(partRow.row)
                                readonly property bool replaced: roleIndex >= 0 && root.newInstrument(partRow.row)
                                visible: renamed || replaced || root.roles[roleIndex] === "chord"
                                text: "→ " + (newName !== partRow.partName ? newName : replaced ? (root.chinese ? "更換樂器" : "New instrument")
                                      : root.roles[roleIndex] === "chord" ? (root.chinese ? "節奏記譜" : "Rhythm notation")
                                      : root.chinese ? "整理聲部名稱" : "Tidy part name")
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                font.bold: true
                            }
                        }
                        ComboBox {
                            id: roleBox
                            Layout.preferredWidth: Math.max(164, implicitWidth)
                            model: root.roleLabels
                            currentIndex: roleIndex
                            Accessible.name: root.chinese ? "第 " + (partRow.row + 1) + " 聲部的角色，" + partRow.partName
                                                         : "Role for part " + (partRow.row + 1) + ": " + partRow.partName
                            Accessible.description: preview.visible ? preview.newName !== partRow.partName ? (root.chinese ? "新名稱為 " : "New name: ") + preview.newName : preview.text : ""
                            onActivated: function (choice) { partModel.setProperty(partRow.row, "roleIndex", choice); }
                            onActiveFocusChanged: {
                                if (!activeFocus) return;
                                if (partRow.y < list.contentY) list.contentY = partRow.y;
                                else if (partRow.y + partRow.height > list.contentY + list.height)
                                    list.contentY = partRow.y + partRow.height - list.height;
                            }
                        }
                    }
                }
            }
        }
        ToolSeparator {
            orientation: Qt.Horizontal
            Layout.fillWidth: true
            verticalPadding: 0
        }
        RowLayout {
            Layout.fillWidth: true
            Label {
                id: summary
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.bold: root.changeCount > 0
                text: root.changeCount ? (root.chinese ? "將更新 " + root.changeCount + "／" + partModel.count + " 個聲部"
                                                       : root.changeCount + " of " + partModel.count + " to update")
                      : root.chinese ? partModel.count + " 個聲部" : partModel.count === 1 ? "1 part" : partModel.count + " parts"
            }
            Button { text: root.chinese ? "取消" : "Cancel"; horizontalPadding: 12; onClicked: quit() }
            Button {
                id: applyButton
                text: root.chinese ? "套用角色" : "Apply roles"
                horizontalPadding: 12
                highlighted: true
                enabled: partModel.count > 0
                onClicked: { apply(); quit(); }
            }
        }
    }

    function apply() {
        var chordStaves = [];
        curScore.startCmd("HarpScore ensemble");
        // Read parts first: replacing an instrument may rebuild the part list.
        var parts = [];
        for (var j = 0; j < curScore.parts.length; j++) parts.push(curScore.parts[j]);
        for (var k = 0; k < parts.length && k < partModel.count; k++) {
            var role = roles[partModel.get(k).roleIndex];
            if (role === "keep") continue;
            var part = parts[k];
            var staffIdx = part.startTrack / 4;
            var oneLine = role === "chord" && curScore.staves[staffIdx].lines(fraction(0, 1)) === 1;
            if (part.instrumentId !== instrumentFor[role]) curScore.replaceInstrument(part, instrumentFor[role]);
            // D124/D128: C H. n, Chord, DB H.; no short names, so only the
            // first system shows part names (J14).
            curScore.setInstrumentName(part, fraction(0, 1), assignedNames[k]);
            curScore.setInstrumentAbbreviature(part, fraction(0, 1), "");
            if (role === "chord") { formatChordStaff(staffIdx, oneLine); chordStaves.push(staffIdx); }
        }
        // Dynamics need laid-out chord symbols to measure against.
        if (chordStaves.length) {
            curScore.doLayout(fraction(0, 1), fraction(-1, 1));
            chordStaves.forEach(placeDynamicsBelowSymbols);
        }
        curScore.endCmd();
    }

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

    function formatChordStaff(staffIdx, oneLine) {
        var first = staffIdx * 4;
        var els = curScore.firstMeasure.elements;
        var st = null;
        for (var e = 0; e < els.length; e++)
            if (els[e].type === Element.STAFFTYPE_CHANGE && els[e].staff && els[e].staff.idx === staffIdx)
                st = els[e];

        var c = curScore.newCursor();
        c.staffIdx = staffIdx; c.voice = 0; c.rewind(Cursor.SCORE_START);
        if (!st) {
            st = newElement(Element.STAFFTYPE_CHANGE);
            c.add(st);
        }
        st.staffLines = 1;
        st.staffGenClef = true;
        st.staffGenKeysig = false;
        st.staffShowLedgerlines = false;

        // A07a: the two-bar clef is visual. Keep pitched reed playback.
        var clef = null;
        for (var start = curScore.firstSegment(); start && start.tick === 0; start = start.next) {
            var item = start.elementAt(first);
            if (item && item.type === Element.CLEF && item.isHeader) {
                clef = item;
                break;
            }
        }
        // Replace a different header. MuseScore caches its type on insertion.
        if (clef && (clef.concertClefType !== ClefType.PERC || clef.transposingClefType !== ClefType.PERC)) {
            removeElement(clef);
            clef = null;
        }
        if (!clef) {
            clef = newElement(Element.CLEF);
            clef.concertClefType = ClefType.PERC;
            clef.transposingClefType = ClefType.PERC;
            c.add(clef);
        }
        clef.visible = true;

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
                formatChordHeads(ch, oneLine);
                for (var g = 0; g < ch.graceNotes.length; g++)
                    formatChordHeads(ch.graceNotes[g], oneLine);
            }
        }
    }

    function formatChordHeads(ch, oneLine) {
        // The stem may be anchored to a hidden reed. Match every head to
        // the visible one, including its scale, without changing visibility.
        var lead = ch.notes[0];
        for (var i = 0; i < ch.notes.length; i++) {
            if (ch.notes[i].visible) { lead = ch.notes[i]; break; }
        }
        if (!lead) return;
        ch.stemDirection = Direction.UP;
        var keepSize = lead.headGroup === NoteHeadGroup.HEAD_SLASH
                    || lead.headGroup === NoteHeadGroup.HEAD_LARGE_DIAMOND;
        var compact = keepSize ? lead.small
                    : oneLine && ch.duration.ticks < 2 * division;
        for (var n = 0; n < ch.notes.length; n++) {
            var note = ch.notes[n];
            note.headGroup = NoteHeadGroup.HEAD_LARGE_DIAMOND;
            note.headType = NoteHeadType.HEAD_AUTO;
            note.small = compact;
            note.fixed = true;
            note.fixedLine = 0;
            if (note.accidental) note.accidental.visible = false;
        }
    }
}
