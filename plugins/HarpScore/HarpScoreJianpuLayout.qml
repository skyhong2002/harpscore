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
    Keys.onEscapePressed: quit()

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
    property bool pastedMove: false
    property string outcome: ""
    property var otherWarnings: []
    property bool failed: false
    readonly property string counts: pages.text.trim()
    readonly property bool validPages: !counts || (/^[1-9][0-9]*(\s*,\s*[1-9][0-9]*)*$/.test(counts)
                                                 && counts.split(",").every(function (n) { return isFinite(Number(n)); }))
    readonly property bool addingCount: pages.activeFocus && /^[1-9][0-9]*(\s*,\s*[1-9][0-9]*)*\s*,$/.test(counts)
    readonly property bool validGap: !gap.checked || (/^[0-9]+(\.[0-9]+)?$/.test(distance.text.trim())
                                                    && isFinite(Number(distance.text)) && Number(distance.text) > 0)
    readonly property bool validStaff: !gap.checked || gapTargets.includes(staff.value)
    readonly property string staffLabel: "staff " + staff.value + (staffNames[staff.value] ? " (" + staffNames[staff.value] + ")" : "")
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
        if (!pristine || outcome) return;
        var editor = transfer.createObject(root);
        editor.paste();
        var draft = parseSettings(editor.text);
        editor.destroy();
        if (!draft) {
            pasteError = "Use settings copied from Adjust Layout.";
            return;
        }
        if ((draft.gap && !gapTargets.includes(draft.staff))
                || (measureCount && draft.system + (draft.move ? 2 : 0) > measureCount)) {
            pasteError = "The copied system or staff does not fit this score. Enter the settings manually.";
            return;
        }
        edited();
        pages.text = draft.pages;
        row.value = draft.system;
        move.currentIndex = draft.move;
        pastedMove = !!draft.move;
        if (draft.gap) {
            gap.checked = true;
            staff.value = draft.staff;
            distance.text = draft.gap;
        }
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

    readonly property string requestSummary: {
        var summary = [];
        if (disabledReason) return "";
        if (counts) summary.push("Systems per page · " + counts.split(",").map(Number).join(", "));
        if (move.currentIndex === 1) summary.push("Take the first measure of system " + (row.value + 1) + " into system " + row.value + ".");
        if (move.currentIndex === 2) summary.push("Send the last measure of system " + row.value + " to system " + (row.value + 1) + ".");
        if (gap.checked) summary.push("System " + row.value + " · at least " + distance.text.trim() + " sp above " + staffLabel);
        return summary.join("\n");
    }

    onRequestSummaryChanged: if (pastedMove) confirmMove.checked = false

    function explain(reason) {
        reason = reason.split("\n")[0].replace(/\s+\S*@file:.*$/, "");
        if (reason.includes("move would leave an empty system")) {
            if (!move.currentIndex) return "MuseScore reported an empty system. Check the score’s system breaks.";
            var source = move.currentIndex === 1 ? row.value + 1 : row.value;
            return "Rebuild stopped because system " + source + " would be empty. Move a measure from a system with at least two measures.";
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
            id: form
            focus: true
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !root.outcome
            clip: true
            contentWidth: availableWidth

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
                var top = Math.max(0, y - 32);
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
                        enabled: root.pristine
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
                        text: root.pristine ? "Fills the whole form."
                              : root.justPasted ? "Settings pasted. Review below."
                              : "Edited. Reopen to paste."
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
                    font.bold: !root.validPages
                    onHeightChanged: if (row.activeFocus) Qt.callLater(form.reveal, row)
                    color: root.validPages ? palette.windowText : root.errorInk
                    text: root.addingCount ? "Add the next count, e.g. 4,5."
                          : root.validPages ? "4,5 = 4 on page 1, then 5 each."
                          : "Use whole numbers ≥ 1, like 4,5."
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 1 }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: "<b>Target system</b> for move and gap"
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
                          : root.counts && root.validPages ? "Only systems per page will change."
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
                        Accessible.description: systemHelp.text || "System " + row.value
                        model: ["No move", "Take first from next system", "Send last to next system"]
                        onActiveFocusChanged: form.reveal(this)
                    }
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 1 }
                CheckBox {
                    id: gap
                    onCheckedChanged: root.edited()
                    Layout.fillWidth: true
                    text: checked && !root.systemIssue ? "System " + row.value + " · gap above " + root.staffLabel : "Set gap above staff"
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
                    spacing: root.width < 425 ? 2 : 4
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
                        text: "Review the score. The measure may have moved.\nIf still needed, select the box to enable Apply."
                    }
                    CheckBox {
                        id: confirmMove
                        visible: root.pastedMove && move.currentIndex > 0
                        text: "This move is still needed"
                        topPadding: 0
                        bottomPadding: 10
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

        Label {
            id: status
            // Keep the reason in sight if the inline hint has scrolled away.
            visible: !root.outcome && !!root.disabledReason
                     && (root.validPages || form.contentItem.contentY >= pageHelp.y + pageHelp.height)
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: root.pasteError || (!root.hasChanges && form.contentItem.contentY + 1 < form.endY
                    ? "Scroll down for moves and gaps ↓" : root.disabledReason)
            color: root.pasteError ? root.errorInk : palette.windowText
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
                Label { visible: root.failed; text: "Score status unconfirmed"; font.bold: true }
                Label {
                    id: reviewStep
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.bold: true
                    text: {
                        if (!root.failed) return "1. Close and compare the score before saving.";
                        var target = move.currentIndex ? "systems " + row.value + " and " + (row.value + 1)
                                   : gap.checked ? "system " + row.value : "system breaks and page counts";
                        if (gap.checked) target += ", including the gap above staff " + staff.value;
                        return "1. Close and check " + target + ".";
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
                GridLayout {
                    id: copyRow
                    Layout.fillWidth: true
                    columns: width < 425 ? 1 : 2
                    columnSpacing: 12
                    Button {
                        id: copyButton
                        text: "Copy settings"
                        Accessible.description: "Copy layout values without score or staff names."
                        horizontalPadding: 12
                        onActiveFocusChanged: {
                            if (activeFocus)
                                results.contentItem.contentY = Math.min(copyRow.y, Math.max(0, results.contentHeight - results.availableHeight));
                        }
                        onClicked: {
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
                    Label {
                        id: reuseHelp
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: "Optional. Copy before closing. Reopen Adjust Layout after review to use Paste settings."
                    }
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
                text: form.reviewing ? "Review more" : form.needsReview ? "Review changes" : "Apply and rebuild"
                highlighted: true
                visible: !root.outcome
                enabled: !root.outcome && !root.disabledReason && (!confirmMove.visible || confirmMove.checked || form.needsReview)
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
