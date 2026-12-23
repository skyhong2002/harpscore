import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MuseScore 3.0
import "jianpu-core.js" as Core

HarpScoreJianpu {
    id: root
    title: "HarpScore Jianpu: Adjust Layout"
    description: "Move a measure, set systems per page or change one staff gap and rebuild Jianpu."
    layoutDialog: true
    pluginType: "dialog"
    width: 510
    height: 560
    Keys.onEscapePressed: {
        if (pendingSettings) cancelPaste();
        else quit();
    }

    // MuseScore exposes these counts without change notifications.
    property int staffCount: 0
    property int measureCount: 0
    property var staffNames: []
    property var gapTargets: []
    Component.onCompleted: {
        if (!curScore) return;
        staffCount = curScore.nstaves;
        measureCount = curScore.nmeasures || 0;
        // A multi-staff part identifies only its first staff unambiguously.
        var names = [], targets = [];
        for (var i = 0; i < curScore.parts.length; i++) {
            var part = curScore.parts[i];
            var index = part.startTrack / 4;
            if (!Number.isInteger(index) || index < 0 || index >= staffCount) continue;
            if (part.longName) names[index + 1] = part.longName;
            // Same numbered staff and preceding visible staff as prepareLayout.
            if (index > 0 && part.show && curScore.staves[index - 1].show
                    && Core.roleForPart(part.instrumentId, [part.longName, part.shortName, part.partName]))
                targets.push(index + 1);
        }
        staffNames = names;
        gapTargets = targets;
        if (targets.length) staff.value = targets[0];
        pristine = true;
    }
    property bool pristine: false
    property bool justPasted: false
    property string pasteError: ""
    property var pendingSettings: null
    property bool pastedMove: false
    property string outcome: ""
    property var otherWarnings: []
    property bool failed: false
    readonly property string counts: pages.text.trim()
    function validCounts(text) {
        return /^[1-9][0-9]*(\s*,\s*[1-9][0-9]*)*$/.test(text)
            && text.split(",").every(function (n) { return isFinite(Number(n)); });
    }
    readonly property bool validPages: !counts || validCounts(counts)
    readonly property bool incompleteCount: counts.endsWith(",") && validCounts(counts.slice(0, -1).trim())
    readonly property bool addingCount: pages.activeFocus && incompleteCount
    readonly property string countDraft: counts + (validPages ? "" : incompleteCount ? " (incomplete)" : " (invalid)")
    readonly property bool validGap: !gap.checked || (/^[0-9]+(\.[0-9]+)?$/.test(distance.text.trim())
                                                    && isFinite(Number(distance.text)) && Number(distance.text) > 0)
    readonly property bool validStaff: !gap.checked || gapTargets.includes(staff.value)
    function labelForStaff(number) {
        return "staff " + number + (staffNames[number] ? " (" + staffNames[number] + ")" : "");
    }
    readonly property bool targetsSystem: move.currentIndex > 0 || gap.checked
    readonly property bool hasChanges: counts.length > 0 || targetsSystem
    readonly property color errorInk: pages.palette.window.hslLightness < 0.5 ? "#ffb4ad" : "#a21d24"

    readonly property color warningInk: pages.palette.window.hslLightness < 0.5 ? "#ffcf80" : "#805000"

    // Create a plain text editor only for the user's clipboard action.
    Component {
        id: transfer
        TextEdit { visible: false; textFormat: TextEdit.PlainText }
    }

    function edited() {
        pristine = false;
        justPasted = false;
        pasteError = "";
    }

    // Do not export score names, staff names, messages or host identifiers.
    function settingsText() {
        var lines = ["HarpScore layout v1"];
        if (counts) lines.push("Systems per page " + counts.replace(/\s/g, ""));
        if (targetsSystem) lines.push("System " + row.value);
        if (move.currentIndex === 1) lines.push("Take first from next system");
        if (move.currentIndex === 2) lines.push("Send last to next system");
        if (gap.checked) lines.push("Minimum gap " + distance.text.trim() + " sp above staff " + staff.value);
        return lines.join("\n");
    }

    function parseSettings(text) {
        if (text.length > 8192) return null;
        var match = /^HarpScore layout v1(?:\nSystems per page ([1-9][0-9]*(?:,[1-9][0-9]*)*))?(?:\nSystem ([1-9][0-9]{0,3}))?(?:\n(Take first from next system|Send last to next system))?(?:\nMinimum gap ([0-9]+(?:\.[0-9]+)?) sp above staff ([1-9][0-9]*))?$/.exec(text);
        if (!match || (!match[1] && !match[2]) || !!match[2] !== !!(match[3] || match[4])) return null;
        if (match[1] && !match[1].split(",").every(function (n) { return Number.isSafeInteger(Number(n)); })) return null;
        if (match[4] && (!isFinite(Number(match[4])) || Number(match[4]) <= 0)) return null;
        return { pages: match[1] || "", system: Number(match[2] || 1),
                 move: !match[3] ? 0 : match[3].startsWith("Take") ? 1 : 2,
                 gap: match[4], staff: Number(match[5] || 0) };
    }

    function pasteSettings() {
        if (pendingSettings || outcome) return;
        var editor = transfer.createObject(root);
        editor.paste();
        var draft = parseSettings(editor.text);
        editor.destroy();
        if (!draft) {
            pasteError = "Nothing pasted. Use settings copied from Adjust Layout.";
            return;
        }
        if ((draft.gap && !gapTargets.includes(draft.staff))
                || (measureCount && draft.system + (draft.move ? 2 : 0) > measureCount)) {
            pasteError = "Nothing pasted. The system or staff does not fit this score.";
            return;
        }
        if (pristine) {
            fillForm(draft);
            return;
        }
        // Keep only the validated values. Never reread the clipboard on confirmation.
        pasteError = "";
        pendingSettings = draft;
        replacement.contentItem.contentY = 0;
        cancelButton.forceActiveFocus(Qt.TabFocusReason);
    }

    function cancelPaste() {
        pendingSettings = null;
        pasteButton.forceActiveFocus(Qt.TabFocusReason);
    }

    function fillForm(draft) {
        if (!draft || outcome) return;
        pendingSettings = null;
        edited();
        confirmMove.checked = false;
        pages.text = draft.pages;
        row.invalidDraft = "0";
        row.value = draft.system;
        move.currentIndex = draft.move;
        pastedMove = !!draft.move;
        gap.checked = !!draft.gap;
        staff.value = draft.staff || gapTargets[0] || 2;
        distance.text = draft.gap || "9";
        justPasted = true;
        if (pastedMove) confirmMove.forceActiveFocus(Qt.TabFocusReason);
        else pages.forceActiveFocus();
    }

    // Conversion can reflow the current systems. Reject only requests that
    // cannot fit even one bar per system plus the bar being transferred.
    readonly property string systemIssue: {
        if (!targetsSystem) return "";
        if (row.value < 1 || row.parse(row.contentItem.text) !== row.value)
            return "Enter a system number from 1 to 9999.";
        if (!measureCount) return "";
        if (move.currentIndex && row.value + 2 > measureCount)
            return "Too few measures for this move. Choose an earlier system or select No move.";
        if (gap.checked && row.value > measureCount)
            return "System " + row.value + " exceeds the number of measures. Choose an earlier system.";
        return "";
    }

    readonly property string disabledReason: !validPages ? pageHelp.text
                                             : systemIssue ? "Check the selected system."
                                             : !validStaff ? "Choose a numbered staff with a visible staff above it."
                                             : !validGap ? "Correct the minimum gap."
                                             : !hasChanges ? "Choose a change to rebuild." : ""

    function describeLayout(pageCounts, system, direction, gapSize, staffNumber, previousCount) {
        var summary = [];
        if (pageCounts) summary.push("Systems per page" + (previousCount || " · ") + pageCounts.split(",").map(Number).join(", "));
        if (direction === 1) summary.push("Take the first measure of system " + (system + 1) + " into system " + system + ".");
        if (direction === 2) summary.push("Send the last measure of system " + system + " to system " + (system + 1) + ".");
        if (gapSize) summary.push("System " + system + " · at least " + gapSize + " sp above " + labelForStaff(staffNumber));
        return summary.join("\n");
    }

    // Replacement also discards drafts that cannot be applied yet.
    readonly property bool gapEdited: gap.checked || staff.value !== (gapTargets[0] || 2) || distance.text !== "9"
    readonly property string clearedSettings: {
        var draft = pendingSettings;
        if (!draft) return "";
        // Repeat the cleared values beside a page-only paste when the original
        // move and gap are offscreen and each warning fits on one line.
        if (width < 425 && draft.pages && !draft.move && !draft.gap && targetsSystem && !systemIssue
                && (!gapEdited || (gap.checked && validGap && validStaff && distance.text.trim().length <= 6))) {
            var details = [];
            var system = row.value;
            if (move.currentIndex) {
                var take = move.currentIndex === 1;
                details.push("Clears move from " + (take ? system + 1 : system) + " to " + (take ? system : system + 1) + ".");
            }
            if (gap.checked) details.push("Clears gap " + distance.text.trim() + " sp, staff " + staff.value + ".");
            if (system !== 1) details.push("Resets target " + system + " to 1.");
            // Allow for the scrollbar even when swapping the text changes its visibility.
            if (details.every(function (line) { return noticeMetrics.advanceWidth(line) <= replacement.parent.width - 14; }))
                return details.join("\n");
        }
        var changes = [];
        if (counts && !draft.pages) changes.push("page counts");
        if (move.currentIndex && !draft.move) changes.push("measure move");
        if (gapEdited && !draft.gap) changes.push("staff gap");
        var notice = changes.length ? "Clears the " + changes.join(" and ") + "." : "";
        if (!draft.move && !draft.gap && row.value !== 1)
            notice += (notice ? " " : "") + "Resets the target system to 1.";
        return notice;
    }

    readonly property string requestSummary: disabledReason ? "" : describeLayout(counts, row.value, move.currentIndex,
                                                                               gap.checked ? distance.text.trim() : "", staff.value)

    onRequestSummaryChanged: if (pastedMove) confirmMove.checked = false

    function explain(reason) {
        reason = reason.split("\n")[0].replace(/\s+\S*@file:.*$/, "");
        if (reason.includes("move would leave an empty system")) {
            if (!move.currentIndex) return "MuseScore reported an empty system. Check the score’s system breaks.";
            var source = move.currentIndex === 1 ? row.value + 1 : row.value;
            return "System " + source + " would be empty. Move from a system with at least two measures.";
        }
        if (reason.includes("move needs two adjacent systems"))
            return "System " + row.value + " needs a following system. Choose an earlier system.";
        if (reason.includes("gap needs a numbered staff"))
            return "Check staff " + staff.value + " in system " + row.value
                   + ". Select a numbered staff with a visible staff above it.";
        if (reason.includes("requested layout does not fit"))
            return "The new layout exceeds the available width. Check the breaks"
                   + (targetsSystem ? " near system " + row.value : "") + ".";
        if (reason.includes("wrapped additional systems"))
            return "MuseScore wrapped extra systems. Check the system breaks.";
        if (reason.includes("pageStarts")) {
            var actual = report.pageStarts || [];
            var requested = report.systemsPerPage || (counts ? counts.split(",").map(Number) : []);
            var affected = [];
            for (var p = 0; p < actual.length && requested.length; p++) {
                var target = requested[Math.min(p, requested.length - 1)];
                var n = actual[p].length;
                if (n > target || (n < target && p < actual.length - 1))
                    affected.push(p + 1);
            }
            if (affected.length) {
                var first = affected.shift();
                var count = actual[first - 1].length;
                var expected = requested[Math.min(first - 1, requested.length - 1)];
                return "Page " + first + " has " + count + (count === 1 ? " system" : " systems")
                       + " instead of " + expected + ". Check page breaks and available space."
                       + (affected.length ? " Also check " + (affected.length === 1 ? "page " : "pages ")
                          + affected.join(", ") + "." : "");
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
            id: replacement
            ScrollBar.vertical.policy: contentHeight > availableHeight ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            rightPadding: contentHeight > availableHeight ? 14 : 0
            visible: !!root.pendingSettings
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: availableWidth
            activeFocusOnTab: visible && contentHeight > availableHeight
            readonly property real endY: Math.max(0, contentHeight - availableHeight)
            readonly property bool needsReview: visible && contentItem.contentY + 1 < endY
            // A footer action can disappear while focused. Leave scrolling focus
            // alone, but never advance from Review more directly to Replace.
            onNeedsReviewChanged: if (visible && !activeFocus) cancelButton.forceActiveFocus(Qt.TabFocusReason)

            function reviewNext() {
                var overlap = Math.ceil(copiedSummary.height / Math.max(1, copiedSummary.lineCount));
                contentItem.contentY = Math.min(endY, contentItem.contentY + Math.max(1, availableHeight - overlap));
            }

            ColumnLayout {
                width: replacement.availableWidth
                spacing: root.height < 350 ? 6 : 12
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.bold: true
                    font.pixelSize: 21
                    text: "Replace current settings?"
                }
                Label {
                    id: replaceHelp
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: "Only the form changes until you apply."
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 0 }
                Label { text: "Current settings"; font.bold: true }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    Label {
                        id: currentPages
                        visible: !!root.counts
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        color: root.validPages ? palette.windowText : root.errorInk
                        text: "Systems per page · " + root.countDraft
                    }
                    Label {
                        id: currentTarget
                        visible: !!root.systemIssue || (!root.targetsSystem && row.value !== 1)
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        color: root.systemIssue ? root.errorInk : palette.windowText
                        text: "Target system · " + (row.contentItem.text || "empty")
                              + (root.systemIssue ? " · " + root.systemIssue : " (unused)")
                    }
                    Label {
                        id: currentMove
                        visible: move.currentIndex > 0
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        text: row.value ? root.describeLayout("", row.value, move.currentIndex, "", 0) : move.currentText
                    }
                    Label {
                        id: currentGap
                        visible: root.gapEdited
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        color: root.validGap && root.validStaff ? palette.windowText : root.errorInk
                        text: (row.value ? "System " + row.value + " · " : "") + "Minimum gap "
                              + (distance.text.trim() ? distance.text.trim() + " sp" : "empty")
                              + (root.validGap ? "" : " (invalid gap)") + " above " + root.labelForStaff(staff.value)
                              + (root.validStaff ? "" : " (ineligible staff)") + (gap.checked ? "" : " (off)")
                    }
                    Label {
                        visible: !root.hasChanges && !currentTarget.visible && !root.gapEdited
                        text: "No changes selected"
                    }
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 0 }
                Label {
                    id: copiedHeading
                    text: {
                        var heading = copiedSummary.comparePages ? "Current → New" : "Copied settings";
                        var scoped = heading + " · Form only";
                        return root.height < 350 && noticeMetrics.advanceWidth(scoped) <= replacement.parent.width - 14
                               ? scoped : heading;
                    }
                    font.bold: true
                }
                Label {
                    id: copiedSummary
                    // Repeat short drafts alongside the new count when the original is offscreen.
                    readonly property bool comparePages: root.width < 425 && !!root.pendingSettings
                        && !!root.pendingSettings.pages && !!root.counts && root.pendingSettings.pages !== root.counts
                        && root.counts.length + root.pendingSettings.pages.length <= 16 && /^[0-9, ]+$/.test(root.counts)
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: {
                        var draft = root.pendingSettings;
                        if (!draft) return "";
                        var previous = comparePages ? (root.validPages ? " · " : "\n") + root.countDraft + " → " : "";
                        return root.describeLayout(draft.pages, draft.system, draft.move, draft.gap, draft.staff, previous);
                    }
                }
                Label {
                    id: removalNotice
                    FontMetrics { id: noticeMetrics; font: removalNotice.font }
                    visible: !!text
                    Layout.fillWidth: true
                    Layout.topMargin: root.height < 350 ? 12 : 0
                    wrapMode: Text.WordWrap
                    font.bold: true
                    color: root.warningInk
                    text: root.clearedSettings
                }
            }
        }

        ScrollView {
            id: form
            ScrollBar.vertical.policy: contentHeight > availableHeight ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            // Reserve the scrollbar gutter while an incomplete entry hides the preview.
            rightPadding: 14
            focus: true
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !root.outcome && !root.pendingSettings
            clip: true
            contentWidth: availableWidth

            readonly property bool compact: root.width < 425 || root.height < 350
            readonly property real endY: Math.max(0, contentHeight - availableHeight)
            onEndYChanged: if (confirmMove.activeFocus) contentItem.contentY = endY
            readonly property real previewY: Math.min(preview.y + intent.y, endY)
            readonly property bool needsReview: preview.visible && availableHeight > 0 && contentItem.contentY + 1 < endY
            readonly property bool reviewing: needsReview && contentItem.contentY + 1 >= previewY

            function reviewNext() {
                // Keep one line of context between successive pages of a long request.
                contentItem.contentY = reviewing
                    ? Math.min(endY, contentItem.contentY + Math.max(1, availableHeight - Math.ceil(intent.height / intent.lineCount)))
                    : previewY;
            }

            function reveal(control) {
                if (!control.activeFocus) return;
                var y = control.mapToItem(fields, 0, 0).y;
                var top = control === row ? targetRow.y : Math.max(0, y - 32);
                var scroll = form.contentItem;
                var help = control === distance ? gapHelp : control === pages ? pageHelp
                         : control === row && systemHelp.visible ? systemHelp : null;
                var bottom = help ? help.y + help.height : y + control.height + 4;
                if (bottom > scroll.contentY + scroll.height)
                    scroll.contentY = Math.min(top, bottom - scroll.height);
                else if (top < scroll.contentY) scroll.contentY = top;
            }

            ColumnLayout {
                id: fields
                width: form.availableWidth
                spacing: root.width < 425 ? 4 : 3
                RowLayout {
                    Layout.fillWidth: true
                    Button {
                        id: pasteButton
                        text: "Paste settings"
                        horizontalPadding: 10
                        Accessible.description: pasteHelp.text
                        onActiveFocusChanged: form.reveal(this)
                        onClicked: root.pasteSettings()
                    }
                    Label {
                        id: pasteHelp
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: root.pristine ? "Fills all fields."
                              : root.justPasted ? "Settings pasted."
                              : root.width < 360 ? "Asks first." : "Asks before replacing."
                    }
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 0 }
                Label { text: "Systems per page"; font.bold: true }
                TextField {
                    id: pages
                    onTextChanged: root.edited()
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
                    onHeightChanged: if (row.activeFocus) Qt.callLater(form.reveal, row)
                    color: font.bold ? root.errorInk : palette.windowText
                    text: {
                        if (root.addingCount) return "Add the next count, e.g. 4,5.";
                        if (!root.validPages)
                            return root.width < 360 ? "Whole counts ≥ 1, like 4,5." : "Use whole numbers ≥ 1, like 4,5.";
                        if (!root.counts) return "Example · 4,5 means 4 then 5.";
                        var values = root.counts.replace(/\s/g, "").split(",");
                        if (values.length === 1)
                            return values[0].length > 4 ? "Same count on every page."
                                 : values[0] + (values[0] === "1" ? " system" : " systems") + " on every page.";
                        if (values.length === 2 && values[0].length + values[1].length <= 6)
                            return values[0] + " on page 1, then " + values[1] + " each.";
                        return "The last count repeats.";
                    }
                }
                ToolSeparator {
                    orientation: Qt.Horizontal
                    Layout.fillWidth: true
                    verticalPadding: 1
                    // Start the target controls below the compact page-count view.
                    Layout.bottomMargin: root.height < 350
                        ? Math.max(0, form.availableHeight - pageHelp.y - pageHelp.height - 2 * fields.spacing) : 0
                }
                RowLayout {
                    id: targetRow
                    // An offscreen error can shrink the viewport after a jump.
                    onYChanged: if (row.activeFocus && form.contentItem.contentY > y) form.contentItem.contentY = y
                    Layout.fillWidth: true
                    spacing: 12
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: root.width < 360 ? "<b>Target system</b>" : "<b>Target system</b> for move and gap"
                    }
                    SpinBox {
                        id: row
                        onDisplayTextChanged: root.edited()
                        Layout.preferredWidth: root.width < 425 ? 95 : 164
                        from: 0
                        value: 1
                        to: 9999
                        editable: true
                        live: true
                        // Retain invalid text across focus changes. The native
                        // integer validator can silently fix "3," to "3" on blur.
                        validator: null
                        property string invalidDraft: "0"
                        function parse(text) {
                            return /^[0-9]{1,4}$/.test(text) ? Number(text) : 0;
                        }
                        valueFromText: function (text, locale) {
                            var n = parse(text);
                            if (!n) invalidDraft = text;
                            return n;
                        }
                        textFromValue: function (n, locale) {
                            return n ? String(n) : invalidDraft;
                        }
                        Accessible.name: "Target system from the start of the score for move and gap"
                        Accessible.description: systemHelp.text
                        onActiveFocusChanged: form.reveal(this)
                    }
                }
                Label {
                    id: systemHelp
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    visible: !!text
                    font.bold: !!root.systemIssue
                    color: font.bold ? root.errorInk : palette.windowText
                    text: root.targetsSystem ? root.systemIssue
                          : !root.validPages ? "No move or gap selected."
                          : root.counts ? "Only systems per page will change."
                          : row.value !== 1 ? "Choose a move or gap to use this system." : ""
                    onVisibleChanged: if (row.activeFocus) Qt.callLater(form.reveal, row)
                }
                GridLayout {
                    id: systemFields
                    Layout.fillWidth: true
                    columns: width < 450 ? 1 : 2
                    columnSpacing: 12
                    Label { text: "Move a measure"; font.bold: true }
                    ComboBox {
                        id: move
                        onCurrentIndexChanged: root.edited()
                        Layout.fillWidth: true
                        Accessible.name: "Move a measure"
                        Accessible.description: systemHelp.text || root.describeLayout("", row.value, currentIndex, "", 0)
                        model: ["No move", "Take first · next → target", "Send last · target → next"]
                        displayText: !row.value || !currentIndex ? currentText
                                     : currentIndex === 1 ? "Take first · system " + (row.value + 1) + " → " + row.value
                                     : "Send last · system " + row.value + " → " + (row.value + 1)
                        onActiveFocusChanged: form.reveal(this)
                    }
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 1 }
                CheckBox {
                    id: gap
                    onCheckedChanged: root.edited()
                    Layout.fillWidth: true
                    readonly property string selectedGap: checked && !root.systemIssue
                        ? "System " + row.value + " · gap above " + root.labelForStaff(staff.value) : ""
                    text: selectedGap ? (root.width < 360 ? "Gap above staff " + staff.value : selectedGap)
                          : root.width < 360 && row.value > 0 ? "Set gap on system " + row.value : "Set gap above staff"
                    Accessible.name: selectedGap || text
                    Layout.minimumWidth: 0
                    enabled: root.gapTargets.length > 0
                    onActiveFocusChanged: form.reveal(this)
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    ColumnLayout {
                        Layout.fillWidth: systemFields.columns === 2
                        Label { text: "Staff"; font.bold: true }
                        SpinBox {
                            id: staff
                            onValueChanged: root.edited()
                            Layout.fillWidth: true
                            from: 2
                            to: Math.max(2, root.staffCount)
                            enabled: gap.checked
                            Accessible.name: "Staff number from the top"
                            onActiveFocusChanged: form.reveal(this)
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: systemFields.columns === 1
                        Layout.preferredWidth: 164
                        Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: "Minimum gap (sp)"
                            font.bold: true
                        }
                        TextField {
                            id: distance
                            onTextChanged: root.edited()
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
                    font.bold: !root.validGap || !root.validStaff
                    color: font.bold ? root.errorInk : palette.windowText
                    onHeightChanged: if (distance.activeFocus) Qt.callLater(form.reveal, distance)
                    text: !root.validStaff ? "Eligible staff numbers · " + root.gapTargets.join(", ")
                          : !root.validGap ? "Invalid gap. Enter a value above 0 sp, such as 9.5."
                          : root.staffCount < 2 ? "Gaps need two staves."
                          : !gap.enabled ? "A gap needs a numbered staff with a visible staff above it."
                          : "1 sp is the distance between adjacent staff lines."
                }
                ColumnLayout {
                    id: preview
                    // Avoid a partial heading at the bottom of the initial view.
                    Layout.topMargin: {
                        var room = form.availableHeight - gapHelp.y - gapHelp.height - fields.spacing;
                        return room > 0 && room < intent.y ? room : 0;
                    }
                    spacing: root.width < 360 && confirmMove.visible ? 0 : root.width < 425 ? 2 : 4
                    visible: !!root.requestSummary
                    Layout.fillWidth: true
                    ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 1 }
                    Label { text: "On apply"; font.bold: true }
                    Label {
                        id: intent
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        text: root.requestSummary
                    }
                    Label {
                        id: moveHelp
                        Layout.fillWidth: true
                        visible: confirmMove.visible
                        wrapMode: Text.WordWrap
                        color: root.warningInk
                        text: root.width < 360 ? "It may have moved. Check first.\nSelect the box to enable Apply."
                              : "Review the score. The measure may have moved.\nIf still needed, select the box to enable Apply."
                    }
                    CheckBox {
                        id: confirmMove
                        visible: root.pastedMove && move.currentIndex > 0
                        text: "This move is still needed"
                        topPadding: 0
                        bottomPadding: Math.max(2, 25 - implicitContentHeight)
                        Accessible.description: moveHelp.text
                        onActiveFocusChanged: if (activeFocus) form.contentItem.contentY = form.endY
                        // Focusing the confirmation can skip a long pasted summary.
                        onToggled: {
                            if (checked && form.previewY + 1 < form.endY) {
                                form.contentItem.contentY = form.previewY;
                                applyButton.forceActiveFocus(Qt.TabFocusReason);
                            }
                        }
                    }
                }
            }
        }

        Button {
            id: jumpButton
            readonly property bool returning: form.contentItem.contentY + 1 >= Math.min(form.endY, pages.y + pages.height)
            visible: form.visible && form.endY > 0 && (form.compact || !root.hasChanges)
            readonly property bool fixPages: returning && !root.validPages
            readonly property int selections: (move.currentIndex > 0 ? 1 : 0) + (gap.checked ? 1 : 0)
            text: {
                if (fixPages) return root.incompleteCount ? "↑ Add count after comma" : "↑ Fix systems per page";
                if (!returning) return "Moves and gaps" + (selections ? " (" + selections + ")" : "") + " ↓";
                var shortCount = root.width >= 320 && root.counts && root.counts.length <= 3;
                return "↑ Systems per page" + (shortCount ? " · " + root.counts : "");
            }
            palette.buttonText: fixPages ? root.errorInk : pages.palette.buttonText
            flat: true
            verticalPadding: 0
            horizontalPadding: 0
            font.underline: true
            Accessible.description: root.disabledReason + " " + (returning ? "Return to systems per page."
                                                                          : "Go to the target system, move and gap controls.")
            onClicked: {
                if (returning) {
                    pages.forceActiveFocus(Qt.TabFocusReason);
                    if (root.incompleteCount) pages.cursorPosition = pages.length;
                    form.contentItem.contentY = 0;
                } else {
                    row.forceActiveFocus(Qt.TabFocusReason);
                    form.contentItem.contentY = Math.min(form.endY, targetRow.y);
                }
            }
        }
        Label {
            id: status
            // Keep the reason in sight if the inline hint has scrolled away.
            visible: form.visible && (!!root.pasteError || (!!root.disabledReason && (root.hasChanges || !jumpButton.visible)
                     && (root.validPages || (form.contentItem.contentY > pageHelp.y && !jumpButton.visible))))
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: root.pasteError || (root.validPages ? "" : "Systems per page · ") + root.disabledReason
            color: root.pasteError || root.hasChanges ? root.errorInk : palette.windowText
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
                height: Math.max(implicitHeight, results.availableHeight)
                spacing: 9
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.bold: true
                    font.pixelSize: 21
                    id: outcomeTitle
                    color: root.failed ? root.errorInk : root.warningInk
                    text: root.failed ? "Rebuild failed" : "Completed with " + (root.otherWarnings.length + 1)
                          + (root.otherWarnings.length ? " warnings" : " warning")
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: root.outcome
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
                Label {
                    id: scoreStatus
                    visible: root.failed
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: "The score may have changed."
                    font.bold: true
                }
                Label {
                    id: reviewStep
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.bold: !root.failed
                    text: {
                        if (!root.failed) return "1. Close and compare the score before saving.";
                        var target = move.currentIndex ? "systems " + row.value + " and " + (row.value + 1)
                                   : gap.checked ? "system " + row.value : "system breaks and page counts";
                        if (gap.checked) target += ", including the gap above staff " + staff.value;
                        return "1. Close and look for changes in " + target + ".";
                    }
                }
                Label {
                    id: overlayStep
                    visible: root.failed
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: "2. " + (root.targetsSystem ? "Check page breaks. " : "")
                          + "Look for missing or duplicate numbers in the Jianpu overlay."
                }
                Label {
                    id: undoStep
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: (root.failed ? "3. " : "2. ") + "Use Undo only if this rebuild changed the score and is still the latest edit."
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 0 }
                Label { text: "Requested layout"; font.bold: true }
                TextEdit {
                    id: settings
                    Layout.fillWidth: true
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    color: palette.windowText
                    text: root.requestSummary
                }
                Label {
                    id: reuseHelp
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: "To reuse this layout, copy settings before closing. After review, reopen Adjust Layout and choose Paste settings."
                }
                Item { Layout.fillHeight: true }
            }
        }
        GridLayout {
            Layout.alignment: Qt.AlignRight
            columns: root.width < 290 ? 1 : 2
            Button {
                id: cancelButton
                visible: !!root.pendingSettings
                text: "Cancel"
                Accessible.description: "Keep the current settings."
                horizontalPadding: 12
                onClicked: root.cancelPaste()
            }
            Button {
                id: reviewPasteButton
                visible: replacement.needsReview
                text: "Review more"
                Accessible.description: "Read the copied settings and any options that will be cleared before replacing."
                horizontalPadding: 12
                onClicked: replacement.reviewNext()
            }
            Button {
                id: replaceButton
                enabled: !!root.pendingSettings && !replacement.needsReview
                visible: enabled
                text: "Replace in form"
                Accessible.description: replaceHelp.text + " " + copiedHeading.text + " " + copiedSummary.text + " " + root.clearedSettings
                horizontalPadding: 12
                onClicked: if (enabled) root.fillForm(root.pendingSettings)
            }
            Button {
                id: copyButton
                visible: !!root.outcome
                text: "Copy settings"
                Accessible.description: "Copy layout values without score or staff names."
                horizontalPadding: 12
                onClicked: {
                    if (!root.outcome) return;
                    var data = root.settingsText();
                    if (!root.parseSettings(data)) {
                        text = "Too large to paste";
                        return;
                    }
                    var editor = transfer.createObject(root, { text: data });
                    editor.selectAll();
                    editor.copy();
                    editor.destroy();
                    text = "Settings copied";
                }
            }
            Button {
                id: closeButton
                highlighted: !!root.outcome
                horizontalPadding: 12
                visible: !root.pendingSettings
                text: root.outcome && root.width >= 425 ? "Close and review score" : "Close"
                Accessible.name: root.outcome ? "Close and review score" : "Close"
                Accessible.description: root.outcome
                onClicked: quit()
            }
            Button {
                id: applyButton
                horizontalPadding: 12
                // Keep the last action label while invalid counts hide the preview.
                readonly property string validAction: !root.validPages ? "" : form.reviewing ? "Review more"
                                                      : form.needsReview ? "Review changes" : "Apply and rebuild"
                onValidActionChanged: if (validAction) text = validAction
                highlighted: true
                visible: !root.outcome && !root.pendingSettings
                enabled: !root.outcome && !root.pendingSettings && !root.disabledReason && (!confirmMove.visible || confirmMove.checked || form.needsReview)
                Accessible.description: root.disabledReason || (confirmMove.visible && !confirmMove.checked
                                        ? moveHelp.text : root.requestSummary)
                onActiveFocusChanged: {
                    if (activeFocus && enabled && (focusReason === Qt.TabFocusReason || focusReason === Qt.BacktabFocusReason))
                        form.contentItem.contentY = form.previewY;
                }
                onClicked: {
                    if (!enabled) return;
                    // Mouse focus must not turn the review click into an edit.
                    if (form.needsReview) {
                        form.reviewNext();
                        return;
                    }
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
                        var page = warnings.findIndex(function (w) { return w.includes("systems per page limited"); });
                        if (page < 0) page = warnings.findIndex(function (w) { return w.includes("pageStarts"); });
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
