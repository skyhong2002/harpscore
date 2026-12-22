import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MuseScore 3.0

HarpScoreJianpu {
    id: root
    title: "HarpScore Jianpu: Adjust Layout"
    description: "Move a measure, set systems per page or change one staff gap and rebuild Jianpu."
    layoutDialog: true
    pluginType: "dialog"
    width: 510
    height: 486
    Keys.onEscapePressed: quit()

    // MuseScore exposes these counts without change notifications.
    property int staffCount: 0
    property int measureCount: 0
    Component.onCompleted: {
        if (!curScore) return;
        staffCount = curScore.nstaves;
        measureCount = curScore.nmeasures || 0;
    }
    property string outcome: ""
    property var otherWarnings: []
    property bool failed: false
    readonly property string counts: pages.text.trim()
    readonly property bool validPages: !counts || (/^[1-9][0-9]*(\s*,\s*[1-9][0-9]*)*$/.test(counts)
                                                 && counts.split(",").every(function (n) { return isFinite(Number(n)); }))
    readonly property bool addingCount: pages.activeFocus && /^[1-9][0-9]*(\s*,\s*[1-9][0-9]*)*\s*,$/.test(counts)
    readonly property bool validGap: !gap.checked || (/^[0-9]+(\.[0-9]+)?$/.test(distance.text.trim())
                                                    && isFinite(Number(distance.text)) && Number(distance.text) > 0)
    readonly property bool hasChanges: counts.length > 0 || move.currentIndex > 0 || gap.checked
    readonly property color errorInk: pages.palette.window.hslLightness < 0.5 ? "#ffb4ad" : "#a21d24"

    // Conversion can reflow the current systems. Reject only requests that
    // cannot fit even one bar per system plus the bar being transferred.
    readonly property string systemIssue: {
        if (!measureCount) return "";
        if (move.currentIndex && row.value + 2 > measureCount)
            return "Too few measures for this move. Choose an earlier system or select No move.";
        if (gap.checked && row.value > measureCount)
            return "System " + row.value + " exceeds the number of measures. Choose an earlier system.";
        return "";
    }

    readonly property string disabledReason: addingCount ? "Finish the page counts."
                                             : !validPages ? "Correct the page counts."
                                             : systemIssue ? "Check the selected system."
                                             : !validGap ? "Correct the minimum gap."
                                             : !hasChanges ? "Choose a change to rebuild." : ""

    readonly property string requestSummary: {
        var summary = [];
        if (counts) summary.push("Systems per page · " + counts.split(",").map(Number).join(", "));
        if (move.currentIndex === 1) summary.push("Take the first measure of system " + (row.value + 1) + " into system " + row.value + ".");
        if (move.currentIndex === 2) summary.push("Send the last measure of system " + row.value + " to system " + (row.value + 1) + ".");
        if (gap.checked) summary.push("System " + row.value + " · at least " + distance.text.trim() + " sp above staff " + staff.value);
        return summary.join("\n");
    }

    function explain(reason) {
        reason = reason.split("\n")[0].replace(/\s+\S*@file:.*$/, "");
        if (reason.includes("move would leave an empty system")) {
            var source = move.currentIndex === 1 ? row.value + 1 : row.value;
            return (move.currentIndex ? "System " + source : "The source system")
                   + " would be empty. Move a measure from a system with at least two measures.";
        }
        if (reason.includes("move needs two adjacent systems"))
            return "System " + row.value + " needs a following system. Choose an earlier system.";
        if (reason.includes("gap needs a numbered staff"))
            return "Check staff " + staff.value + " in system " + row.value
                   + ". Select a numbered staff with a visible staff above it.";
        if (reason.includes("requested layout does not fit"))
            return "The new layout exceeds the available width. Check the breaks near system " + row.value + ".";
        if (reason.includes("pageStarts")) {
            var actual = report.pageStarts || [];
            var requested = report.systemsPerPage || (counts ? counts.split(",").map(Number) : []);
            for (var p = 0; p < actual.length && requested.length; p++) {
                var target = requested[Math.min(p, requested.length - 1)];
                var n = actual[p].length;
                if (n > target || (n < target && p < actual.length - 1))
                    return "Page " + (p + 1) + " has " + n + (n === 1 ? " system" : " systems")
                           + " instead of " + target + ". Check page breaks and available space.";
            }
            return (requested.length ? "The requested layout did not fit." : "MuseScore wrapped extra systems.")
                   + " Check page breaks and try fewer systems per page.";
        }
        return reason || "Check the plugin report for details.";
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: root.width < 425 ? 12 : 18
        spacing: 10

        ScrollView {
            id: form
            focus: true
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !root.outcome
            clip: true
            contentWidth: availableWidth

            function reveal(control) {
                if (!control.activeFocus) return;
                var y = control.mapToItem(fields, 0, 0).y;
                var top = Math.max(0, y - 32);
                var scroll = form.contentItem;
                var help = control === distance ? gapHelp : control === pages ? pageHelp : null;
                var bottom = help ? help.y + help.height : y + control.height + 4;
                if (bottom > scroll.contentY + scroll.height)
                    scroll.contentY = Math.min(top, bottom - scroll.height);
                else if (top < scroll.contentY) scroll.contentY = top;
            }

            ColumnLayout {
                id: fields
                width: form.availableWidth
                spacing: root.width < 425 ? 4 : 6
                Label { text: "Systems per page"; font.bold: true }
                TextField {
                    id: pages
                    Layout.fillWidth: true
                    focus: true
                    Accessible.name: "Systems per page"
                    Accessible.description: pageHelp.text
                    placeholderText: "Keep current page breaks"
                    onActiveFocusChanged: form.reveal(this)
                }
                Label {
                    id: pageHelp
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.bold: !root.validPages && !root.addingCount
                    color: font.bold ? root.errorInk : palette.windowText
                    text: root.addingCount ? "Add the next page count."
                          : root.validPages ? "4,5 = 4 on page 1, then 5 per page."
                          : "Use whole numbers above 0, like 4,5."
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 1 }
                GridLayout {
                    Layout.fillWidth: true
                    id: systemFields
                    columns: width < 450 ? 1 : 2
                    columnSpacing: 12
                    ColumnLayout {
                        Label { id: systemLabel; text: "<b>System</b> (from start)" }
                        SpinBox {
                            id: row
                            Layout.preferredWidth: systemLabel.implicitWidth
                            from: 1
                            to: 9999
                            editable: true
                            Accessible.name: "System number from the start of the score"
                            Accessible.description: root.systemIssue
                            onActiveFocusChanged: form.reveal(this)
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Label { text: "Move a measure"; font.bold: true }
                        ComboBox {
                            id: move
                            Layout.fillWidth: true
                            Accessible.name: "Move a measure in system " + row.value
                            Accessible.description: root.systemIssue
                            model: ["No move", "Take first from next system", "Send last to next system"]
                            onActiveFocusChanged: form.reveal(this)
                        }
                    }
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    visible: !!root.systemIssue
                    font.bold: true
                    color: root.errorInk
                    text: root.systemIssue
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 1 }
                CheckBox {
                    id: gap
                    text: "Set gap above staff"
                    enabled: root.staffCount > 1
                    onActiveFocusChanged: form.reveal(this)
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    ColumnLayout {
                        Label { text: "Staff"; font.bold: true }
                        SpinBox {
                            id: staff
                            Layout.preferredWidth: systemFields.columns === 1 ? implicitWidth : systemLabel.implicitWidth
                            from: 2
                            to: Math.max(2, root.staffCount)
                            enabled: gap.checked
                            Accessible.name: "Staff number from the top"
                            onActiveFocusChanged: form.reveal(this)
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: "Minimum gap (sp)"
                            font.bold: true
                        }
                        TextField {
                            id: distance
                            Layout.fillWidth: true
                            enabled: gap.checked
                            text: "9"
                            Accessible.name: "Minimum gap in staff spaces"
                            Accessible.description: gapHelp.text
                            onActiveFocusChanged: form.reveal(this)
                        }
                    }
                }
                Label {
                    id: gapHelp
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.bold: !root.validGap
                    color: root.validGap ? palette.windowText : root.errorInk
                    onHeightChanged: if (distance.activeFocus) Qt.callLater(form.reveal, distance)
                    text: !root.validGap ? "Invalid gap. Enter a value above 0 sp, such as 9.5."
                          : root.staffCount > 1 ? "1 sp is the distance between adjacent staff lines." : "Gaps need two staves."
                }
            }
        }

        Label {
            id: status
            visible: !root.outcome && !!root.disabledReason
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: root.disabledReason
        }
        ScrollView {
            id: results
            ScrollBar.vertical.policy: contentHeight > availableHeight ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            rightPadding: contentHeight > availableHeight ? 14 : 0
            // Keep the disclosure in view as its details change the scroll range.
            function revealWarnings() {
                if (!more.visible) return;
                var maxY = Math.max(0, contentHeight - availableHeight);
                contentItem.contentY = Math.min(more.y, maxY);
            }
            onContentHeightChanged: if (more.activeFocus) revealWarnings()
            onAvailableHeightChanged: if (more.activeFocus) Qt.callLater(revealWarnings)
            visible: !!root.outcome
            activeFocusOnTab: visible && contentHeight > availableHeight
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                width: results.availableWidth
                spacing: 12
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.bold: true
                    font.pixelSize: 21
                    color: root.failed ? root.errorInk : palette.windowText
                    text: root.failed ? "Rebuild failed" : "Completed with warnings"
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: root.outcome
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 0 }
                Label { text: "Requested layout"; font.bold: true }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: root.requestSummary
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 0 }
                Label { visible: root.failed; text: "Score status unconfirmed"; font.bold: true }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: root.failed ? "Close this window. Compare the affected systems with the previous layout before retrying."
                                      : "Compare the score with the previous layout before saving."
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: "Use Undo only if this rebuild changed the score and is still the latest edit."
                }
                Button {
                    id: more
                    visible: root.otherWarnings.length > 0
                    horizontalPadding: 12
                    checkable: true
                    text: (checked ? "▾ " : "▸ ") + "Other warnings (" + root.otherWarnings.length + ")"
                    Accessible.name: (checked ? "Hide" : "Show") + " other warnings (" + root.otherWarnings.length + ")"
                    onActiveFocusChanged: if (activeFocus) results.revealWarnings()
                    onToggled: Qt.callLater(results.revealWarnings)
                }
                Label {
                    visible: more.checked
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: root.otherWarnings.join("\n\n")
                }
            }
        }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            Button {
                id: closeButton
                horizontalPadding: 12
                text: root.outcome ? "Close and review score" : "Close"
                Accessible.description: root.outcome
                onClicked: quit()
            }
            Button {
                id: applyButton
                horizontalPadding: 12
                text: "Apply and rebuild"
                highlighted: true
                visible: !root.outcome
                enabled: !root.outcome && !root.disabledReason
                Accessible.description: root.disabledReason
                onClicked: {
                    var options = {};
                    if (root.counts) options.systems = root.counts.split(",").map(Number);
                    if (move.currentIndex) options.moves = [[row.value, move.currentIndex === 1 ? 1 : -1]];
                    if (gap.checked) options.gaps = [[row.value, staff.value, Number(distance.text)]];
                    root.convertScore(options);
                    if (report.errors.length || report.warnings.length) {
                        // A warning may follow a committed edit. Never repeat the move.
                        root.failed = report.errors.length > 0;
                        // Engraving notices can precede the page warning.
                        var warnings = report.warnings.slice();
                        var page = warnings.findIndex(function (w) { return w.includes("pageStarts"); });
                        var reason = root.failed ? report.errors[0] : warnings.splice(Math.max(0, page), 1)[0];
                        root.outcome = root.explain(reason);
                        root.otherWarnings = warnings.map(root.explain);
                        closeButton.forceActiveFocus();
                    } else quit();
                }
            }
        }
    }
}
