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
    // Localize the dialog, never the portable clipboard syntax.
    readonly property bool chinese: /^zh_(TW|HK|MO)$/.test(Qt.locale().name)
    function ui(english, traditional) {
        return chinese ? traditional : english;
    }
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
    readonly property string countDraft: validPages ? counts.replace(/\s/g, "")
                                        : counts + (incompleteCount ? root.ui(" (incomplete)", "（未完成）") : root.ui(" (invalid)", "（無效）"))
    readonly property bool validGap: !gap.checked || (/^[0-9]+(\.[0-9]+)?$/.test(distance.text.trim())
                                                    && isFinite(Number(distance.text)) && Number(distance.text) > 0)
    readonly property bool validStaff: !gap.checked || gapTargets.includes(staff.value)
    readonly property bool incompleteDecimal: gap.checked && /^[0-9]+\.$/.test(distance.text.trim()) && isFinite(Number(distance.text))
    readonly property bool addingDecimal: incompleteDecimal && validStaff && validPages && !systemIssue && distance.activeFocus
    readonly property string decimalHint: Number(distance.text) === 0 ? ui("Add a digit, e.g. 0.5.", "請補數字，例如 0.5。")
                                         : root.width < 290 ? ui("Add digit or delete dot.", "補數字或刪除小數點。")
                                         : ui("Add a digit or remove the dot.", "小數點後補數字或刪除小數點。")
    function labelForStaff(number) {
        return root.ui("staff " + number, "第 " + number + " 譜表") + (staffNames[number] ? " (" + staffNames[number] + ")" : "");
    }
    readonly property bool targetsSystem: move.currentIndex > 0 || gap.checked
    readonly property int editCount: (counts ? 1 : 0) + (move.currentIndex > 0 ? 1 : 0) + (gap.checked ? 1 : 0)
    readonly property bool hasChanges: editCount > 0
    readonly property bool promptMove: confirmMove.visible && !confirmMove.checked && !form.needsReview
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
            pasteError = root.ui("Nothing pasted. Use settings copied from Adjust Layout.", "未貼上。請使用從「調整版面」複製的設定。");
            return;
        }
        if ((draft.gap && !gapTargets.includes(draft.staff))
                || (measureCount && draft.system + (draft.move ? 2 : 0) > measureCount)) {
            pasteError = root.ui("Nothing pasted. The system or staff does not fit this score.", "未貼上。大行或譜表不適用於此樂譜。");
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
            return root.ui("Enter a system number from 1 to 9999.", "大行編號須介於 1 與 9999。");
        if (!measureCount) return "";
        if (move.currentIndex && row.value + 2 > measureCount)
            return root.ui("Too few measures for this move. Choose an earlier system or select No move.", "小節數不足。請選前面的大行或「不移動」。");
        if (gap.checked && row.value > measureCount)
            return chinese ? "第 " + row.value + " 大行超出全曲小節數，請選前面的大行。"
                           : "System " + row.value + " exceeds the number of measures. Choose an earlier system.";
        return "";
    }

    readonly property string disabledReason: !validPages ? pageHelp.text
                                             : systemIssue ? root.ui("Check the selected system.", "請檢查所選大行。")
                                             : !validStaff ? root.ui("Choose a numbered staff with a visible staff above it.", "請選用簡譜且上方有可見譜表的聲部。")
                                             : incompleteDecimal ? decimalHint
                                             : !validGap ? ui("Set gap > 0 sp, e.g. 9.5", "部距須大於 0 sp，例如 9.5")
                                             : !hasChanges ? root.ui("Choose a change to rebuild.", "請先選擇要變更的項目。") : ""

    function describeLayout(pageCounts, system, direction, gapSize, staffNumber, previousCount) {
        var summary = [];
        if (pageCounts) summary.push(root.ui("Systems per page", "每頁大行數") + (previousCount || " · ") + pageCounts.replace(/\s/g, ""));
        if (chinese) {
            if (direction === 1) summary.push("第 " + (system + 1) + " 大行首小節移入第 " + system + " 大行。");
            if (direction === 2) summary.push("第 " + system + " 大行末小節移至第 " + (system + 1) + " 大行。");
            if (gapSize) summary.push("第 " + system + " 大行 · " + labelForStaff(staffNumber) + " 上方至少 " + gapSize + " sp");
            return summary.join("\n");
        }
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
                if (chinese) details.push("清除" + (take ? "首" : "末") + "小節移動 · " + move.systemsFor(move.currentIndex));
                else details.push("Clears move of " + (take ? "first" : "last") + " measure",
                             "from system " + (take ? system + 1 : system) + " to " + (take ? system : system + 1) + ".");
            }
            if (gap.checked) details.push(chinese ? "清除第 " + staff.value + " 譜表的 " + distance.text.trim() + " sp 部距。" : "Clears gap " + distance.text.trim() + " sp, staff " + staff.value + ".");
            if (system !== 1) details.push(chinese ? "所選大行 " + system + " → 1。" : "Selected system " + system + " → 1.");
            // Allow for the scrollbar even when swapping the text changes its visibility.
            if (details.every(function (line) { return noticeMetrics.advanceWidth(line) <= replacement.parent.width - 14; }))
                return details.join("\n");
        }
        var changes = [];
        if (counts && !draft.pages) changes.push(root.ui("page counts", "每頁大行數"));
        if (move.currentIndex && !draft.move) changes.push(root.ui("measure move", "小節移動"));
        if (gapEdited && !draft.gap) changes.push(root.ui("staff gap", "部距"));
        var notice = changes.length ? (chinese ? "將清除" + changes.join("、") + "。" : "Clears the " + changes.join(" and ") + ".") : "";
        if (!draft.move && !draft.gap && row.value !== 1)
            notice += (notice ? " " : "") + root.ui("Resets the selected system to 1.", "所選大行重設為第 1 大行。");
        return notice;
    }

    readonly property string requestSummary: disabledReason ? "" : describeLayout(counts, row.value, move.currentIndex,
                                                                               gap.checked ? distance.text.trim() : "", staff.value)

    onRequestSummaryChanged: if (pastedMove) confirmMove.checked = false

    function explain(reason) {
        reason = reason.split("\n")[0].replace(/\s+\S*@file:.*$/, "");
        if (reason.includes("move would leave an empty system")) {
            if (!move.currentIndex) return root.ui("A system would have no measures. Check line breaks.", "有個大行會沒有小節。請檢查換行位置。");
            var source = move.currentIndex === 1 ? row.value + 1 : row.value;
            return chinese ? "第 " + source + " 大行將沒有小節。移出前須有至少兩個小節。" : "System " + source + " would be empty. Move from a system with at least two measures.";
        }
        if (reason.includes("move needs two adjacent systems"))
            return chinese ? "第 " + row.value + " 大行之後沒有大行。請選前面的大行。" : "System " + row.value + " needs a following system. Choose an earlier system.";
        if (reason.includes("gap needs a numbered staff"))
            return chinese ? "請檢查第 " + row.value + " 大行的第 " + staff.value + " 譜表。簡譜譜表上方須有可見譜表。"
                           : "Check staff " + staff.value + " in system " + row.value
                   + ". Select a numbered staff with a visible staff above it.";
        if (reason.includes("requested layout does not fit"))
            return chinese ? "版面超出可用寬度。請檢查" + (targetsSystem ? "第 " + row.value + " 大行附近的" : "") + "換行位置。"
                           : "The new layout exceeds the available width. Check the breaks"
                   + (targetsSystem ? " near system " + row.value : "") + ".";
        if (reason.includes("wrapped additional systems"))
            return root.ui("MuseScore wrapped extra systems. Check the system breaks.", "MuseScore 額外換行，請檢查換行位置。");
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
                if (chinese) return "第 " + first + " 頁有 " + count + " 大行，預計為 " + expected + " 大行。請核對換頁位置與可用空間。"
                                    + (affected.length ? "另請檢查第 " + affected.join("、") + " 頁。" : "");
                return "Page " + first + " has " + count + (count === 1 ? " system" : " systems")
                       + " instead of " + expected + ". Check page breaks and available space."
                       + (affected.length ? " Also check " + (affected.length === 1 ? "page " : "pages ")
                          + affected.join(", ") + "." : "");
            }
            if (chinese) return "無法依指定大行數排版。請檢查換頁位置，並減少每頁大行數。";
            return (requested.length ? "The requested layout did not fit." : "MuseScore wrapped extra systems.")
                   + " Check page breaks and try fewer systems per page.";
        }
        if (chinese && reason) {
            if (reason.includes("cannot move a section or no-break mark"))
                return "無法移動分段或禁止換行記號。請檢查所選大行。";
            if (reason.includes("move conflicts with another break"))
                return "移動小節會與其他換行記號衝突。請檢查兩個大行的換行位置。";
            if (reason.includes("cannot insert staff spacer"))
                return "無法插入譜表間距。請檢查所選大行和譜表。";
            if (reason.includes("no harmonica parts found"))
                return "找不到口琴聲部。請先在 HarpScore Ensemble 設定樂器。";
            var dynamic = /^Chord dynamic on staff (\d+) at tick (\d+): check clearance below symbols$/.exec(reason);
            if (dynamic) return "請檢查第 " + dynamic[1] + " 譜表的和弦口琴力度記號（tick " + dynamic[2] + "），確認符號下方留白足夠。";
            return "MuseScore 訊息：" + reason;
        }
        return reason || root.ui("Check the plugin report for details.", "請查看外掛報告。");
    }

    component ComparedValue: Label {
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: root.width < 425 ? 12 : 18
        spacing: 10

        ScrollView {
            id: replacement
            readonly property bool sideBySide: root.width >= 425 && !!root.pendingSettings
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

            function gapDescription(system, staffNumber, size) {
                return root.chinese ? "第 " + system + " 大行 · 部距 ≥ " + size + " sp\n" + root.labelForStaff(staffNumber) + " 上方"
                                    : "System " + system + " · gap ≥ " + size + " sp\nabove " + root.labelForStaff(staffNumber);
            }

            function reviewNext() {
                var overlap = sideBySide ? Math.ceil(noticeMetrics.height)
                                         : Math.ceil(copiedSummary.height / Math.max(1, copiedSummary.lineCount));
                contentItem.contentY = Math.min(endY, contentItem.contentY + Math.max(1, availableHeight - overlap));
            }

            ColumnLayout {
                width: replacement.availableWidth
                spacing: root.height < 350 ? (root.chinese ? 3 : 6) : 12
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.bold: true
                    font.pixelSize: 21
                    text: root.ui("Replace current settings?", "要取代目前設定嗎？")
                }
                Label {
                    id: replaceHelp
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: root.ui("Only the form changes until you apply.", "套用前只會更改表單。")
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 0 }
                GridLayout {
                    Layout.fillWidth: true
                    columns: replacement.sideBySide ? 3 : 1
                    rowSpacing: replacement.sideBySide ? 12 : 3
                    columnSpacing: 10
                    ComparedValue {
                        text: root.ui("Current settings", "目前設定")
                        font.bold: true
                    }
                    Label { visible: replacement.sideBySide; text: "→"; font.bold: true }
                    ComparedValue {
                        visible: replacement.sideBySide
                        text: root.ui("New settings", "新設定")
                        font.bold: true
                    }
                    ComparedValue {
                        id: currentPages
                        visible: !!root.counts || (replacement.sideBySide && !!root.pendingSettings.pages)
                        color: root.validPages ? palette.windowText : root.errorInk
                        text: !root.counts ? root.ui("No page counts", "未指定每頁大行數")
                              : root.ui("Systems per page", "每頁大行數")
                                + (replacement.sideBySide && !root.validPages ? "\n" : " · ") + root.countDraft
                    }
                    Label { visible: newPages.visible; text: "→" }
                    ComparedValue {
                        id: newPages
                        visible: replacement.sideBySide && currentPages.visible
                        text: root.pendingSettings && root.pendingSettings.pages
                              ? root.ui("Systems per page · ", "每頁大行數 · ") + root.pendingSettings.pages
                              : root.ui("No page counts", "未指定每頁大行數")
                    }
                    ComparedValue {
                        id: currentTarget
                        visible: !!root.systemIssue || (!root.targetsSystem && row.value !== 1)
                                 || (replacement.sideBySide && row.value !== root.pendingSettings.system)
                        color: root.systemIssue ? root.errorInk : palette.windowText
                        text: root.ui("Selected system · ", "所選大行 · ") + (row.contentItem.text || root.ui("empty", "空白"))
                              + (root.systemIssue ? " · " + root.systemIssue : root.targetsSystem ? "" : root.ui(" (unused)", "（未使用）"))
                    }
                    Label { visible: newTarget.visible; text: "→" }
                    ComparedValue {
                        id: newTarget
                        visible: replacement.sideBySide && currentTarget.visible
                        text: root.pendingSettings ? root.ui("Selected system · ", "所選大行 · ") + root.pendingSettings.system : ""
                    }
                    ComparedValue {
                        id: currentMove
                        visible: move.currentIndex > 0 || (replacement.sideBySide && !!root.pendingSettings.move)
                        text: !move.currentIndex ? root.ui("No move", "不移動")
                              : row.value ? root.describeLayout("", row.value, move.currentIndex, "", 0) : move.currentText
                    }
                    Label { visible: newMove.visible; text: "→" }
                    ComparedValue {
                        id: newMove
                        visible: replacement.sideBySide && currentMove.visible
                        text: root.pendingSettings && root.pendingSettings.move
                              ? root.describeLayout("", root.pendingSettings.system, root.pendingSettings.move, "", 0)
                              : root.ui("No move", "不移動")
                    }
                    ComparedValue {
                        id: currentGap
                        visible: root.gapEdited || (replacement.sideBySide && !!root.pendingSettings.gap)
                        color: root.validGap && root.validStaff ? palette.windowText : root.errorInk
                        text: !root.gapEdited ? root.ui("No staff gap set", "未設定部距")
                              : replacement.sideBySide && gap.checked && !root.systemIssue && root.validGap && root.validStaff
                                ? replacement.gapDescription(row.value, staff.value, distance.text.trim())
                              : root.chinese ? (row.value ? "第 " + row.value + " 大行 · " : "") + root.labelForStaff(staff.value)
                              + " 上方最小部距 " + (distance.text.trim() ? distance.text.trim() + " sp" : "空白")
                              + (root.validGap ? "" : "（部距無效）") + (root.validStaff ? "" : "（譜表不適用）")
                              + (gap.checked ? "" : "（未勾選）")
                              : (row.value ? "System " + row.value + " · " : "") + "Minimum gap "
                              + (distance.text.trim() ? distance.text.trim() + " sp" : "empty")
                              + (root.validGap ? "" : " (invalid gap)") + " above " + root.labelForStaff(staff.value)
                              + (root.validStaff ? "" : " (ineligible staff)") + (gap.checked ? "" : " (off)")
                    }
                    Label { visible: newGap.visible; text: "→" }
                    ComparedValue {
                        id: newGap
                        visible: replacement.sideBySide && currentGap.visible
                        text: root.pendingSettings && root.pendingSettings.gap
                              ? replacement.gapDescription(root.pendingSettings.system, root.pendingSettings.staff, root.pendingSettings.gap)
                              : root.ui("No staff gap set", "未設定部距")
                    }
                    Label {
                        visible: !replacement.sideBySide && !root.hasChanges && !currentTarget.visible && !root.gapEdited
                        text: root.ui("No changes selected", "尚未選擇變更項目")
                    }
                }
                ToolSeparator { visible: !replacement.sideBySide || removalNotice.visible; orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 0 }
                Label {
                    id: copiedHeading
                    visible: !replacement.sideBySide
                    text: {
                        var heading = copiedSummary.comparePages ? root.ui("Current → New", "目前 → 新值") : root.ui("Copied settings", "複製的設定");
                        var scoped = heading + root.ui(" · Form only", " · 只改表單");
                        return root.height < 350 && noticeMetrics.advanceWidth(scoped) <= replacement.parent.width - 14
                               ? scoped : heading;
                    }
                    font.bold: true
                }
                Label {
                    id: copiedSummary
                    visible: !replacement.sideBySide
                    // Repeat short drafts alongside the new count when the original is offscreen.
                    readonly property bool comparePages: root.width < 425 && !!root.pendingSettings
                        && !!root.pendingSettings.pages && !!root.counts && root.pendingSettings.pages !== root.countDraft
                        && root.counts.length + root.pendingSettings.pages.length <= 16 && /^[0-9, ]+$/.test(root.counts)
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    readonly property string plainSummary: {
                        var draft = root.pendingSettings;
                        if (!draft) return "";
                        var previous = comparePages ? (root.validPages ? " · " : "\n") + root.countDraft + " → " : "";
                        return root.describeLayout(draft.pages, draft.system, draft.move, draft.gap, draft.staff, previous);
                    }
                    Accessible.name: plainSummary
                    textFormat: comparePages && !root.validPages ? Text.StyledText : Text.PlainText
                    text: {
                        if (textFormat === Text.PlainText) return plainSummary;
                        // Only the old count is invalid. Keep score-supplied names literal.
                        var safe = plainSummary.replace(/&/g, "&amp;").replace(/</g, "&lt;")
                                               .replace(/>/g, "&gt;").replace(/\n/g, "<br>");
                        return safe.replace(root.countDraft, '<font color="' + root.errorInk + '">$&</font>');
                    }
                }
                Label {
                    id: removalNotice
                    FontMetrics { id: noticeMetrics; font: removalNotice.font }
                    visible: !!text
                    Layout.fillWidth: true
                    Layout.topMargin: root.height < 350 && lineCount < 4 && !root.chinese ? 12 : 0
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
            onEndYChanged: {
                if (confirmMove.activeFocus) contentItem.contentY = endY;
                // A wrapped page error changes the scroll range after leaving the field.
                else if (compact && !root.validPages && row.activeFocus) contentItem.contentY = Math.min(endY, targetRow.y);
                else if (gapFix.visible) Qt.callLater(revealGapError);
            }
            readonly property real previewY: Math.min(preview.y + intent.y, endY)
            readonly property bool needsReview: preview.visible && availableHeight > 0 && contentItem.contentY + 1 < endY
            readonly property bool reviewing: needsReview && contentItem.contentY + 1 >= previewY

            function reviewNext() {
                // Keep one line of context between successive pages of a long request.
                contentItem.contentY = reviewing
                    ? Math.min(endY, contentItem.contentY + Math.max(1, availableHeight - Math.ceil(intent.height / intent.lineCount)))
                    : previewY;
            }

            // Keep the invalid value in view while focus moves to its correction.
            function revealGapError() {
                if (!gapFix.visible || root.height >= 350 || !(distance.activeFocus || gapFix.activeFocus
                        || (jumpButton.activeFocus && jumpButton.returning))) return;
                if (gap.mapToItem(form, 0, 0).y < 0 || distance.mapToItem(form, 0, distance.height).y > availableHeight)
                    contentItem.contentY = Math.min(endY, gap.mapToItem(fields, 0, 0).y);
            }

            function reveal(control) {
                if (!control.activeFocus) return;
                var y = control.mapToItem(fields, 0, 0).y;
                var top = control === row ? targetRow.y : control === gap && gap.checked ? y : Math.max(0, y - 32);
                var scroll = form.contentItem;
                var help = (control === distance || (control === gap && gap.checked)) && gapHelp.visible ? gapHelp : control === pages ? pageHelp
                         : control === row && systemHelp.visible ? systemHelp : null;
                var bottom = help ? help.mapToItem(fields, 0, help.height).y : y + control.height + 4;
                if (bottom > scroll.contentY + scroll.height)
                    scroll.contentY = Math.min(top, bottom - scroll.height);
                else if (top < scroll.contentY) scroll.contentY = top;
            }

            ColumnLayout {
                id: fields
                width: form.availableWidth
                spacing: root.height < 350 ? 4 : systemFields.columns === 2 ? 3 : 5
                RowLayout {
                    Layout.fillWidth: true
                    Button {
                        id: pasteButton
                        text: root.ui("Paste settings", "貼上設定")
                        horizontalPadding: 10
                        Accessible.description: pasteHelp.text + (root.pristine ? root.ui(" Fills all fields.", "將填入整份表單。") : root.ui(" Asks before replacing.", "取代前會先確認。"))
                        onActiveFocusChanged: form.reveal(this)
                        onClicked: root.pasteSettings()
                    }
                    Label {
                        id: pasteHelp
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: root.justPasted ? root.ui("Settings pasted.", "已貼上設定。")
                              : root.width < 360 ? root.ui("Form only.", "只改表單。") : root.ui("Only fills the form.", "只會填入表單。")
                    }
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 0 }
                Label {
                    text: root.ui("Systems per page", "每頁大行數")
                    font.bold: true
                    Layout.topMargin: root.height < 350 ? 0 : 3
                }
                TextField {
                    id: pages
                    onTextChanged: root.edited()
                    Layout.fillWidth: true
                    focus: true
                    Accessible.name: root.ui("Systems per page", "每頁大行數")
                    Accessible.description: pageHelp.text
                    placeholderText: root.width < 290 ? root.ui("Keep page breaks", "保留換頁位置") : root.ui("Keep current page breaks", "保留目前換頁位置")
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
                        if (root.chinese) {
                            if (root.addingCount) return "請補上大行數，例如 4,5。";
                            if (root.incompleteCount) return "請在逗號後補數字或刪除逗號。";
                            if (!root.validPages) return "須為正整數，例如 4,5。";
                            if (!root.counts) return root.width < 290 ? "4,5 即首頁 4、之後 5。"
                                                    : root.width < 360 ? "4,5 即首頁 4、其後 5 大行。" : "4,5 表示首頁 4 大行，之後 5 大行。";
                            var numbers = root.counts.split(",");
                            if (numbers.length === 1 && root.counts.length <= 4) return "每頁 " + root.counts + " 大行。";
                            if (numbers.length === 2 && root.counts.length <= 7)
                                return "首頁 " + numbers[0] + " 大行，之後每頁 " + numbers[1] + " 大行。";
                            return "之後各頁沿用最後的大行數。";
                        }
                        if (root.addingCount) return "Add the next count, e.g. 4,5.";
                        if (root.incompleteCount) return "Add a count or remove the comma.";
                        if (!root.validPages)
                            return root.width < 360 ? "Whole counts ≥ 1, like 4,5." : "Use whole numbers ≥ 1, like 4,5.";
                        if (!root.counts) return root.width < 290 ? "4,5 → 4 first, then 5/page."
                                                  : root.width < 480 ? "4,5 → 4 on page 1, then 5 each."
                                                  : "4,5 → 4 on page 1, then 5 on each later page.";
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
                    visible: root.height < 350
                    verticalPadding: 1
                    // Start the target controls below the compact page-count view.
                    Layout.bottomMargin: root.height < 350
                        ? Math.max(0, form.availableHeight - pageHelp.y - pageHelp.height - 2 * fields.spacing) : 0
                }
                Frame {
                    id: targetRow
                    Layout.fillWidth: true
                    Layout.topMargin: root.height < 350 ? 0 : 10
                    // The summary disappears while a decimal is unfinished. Keep the gap fields in place.
                    Layout.bottomMargin: root.height < 350
                        ? Math.max(0, form.availableHeight - height
                            + (root.addingDecimal || gapFix.visible ? gap.mapToItem(targetRow, 0, 0).y : 0)) : 0
                    padding: root.height < 350 ? 3 : 10
                    onYChanged: if (row.activeFocus && form.contentItem.contentY > y) form.contentItem.contentY = y
                    background: Rectangle {
                        color: pages.palette.base
                        border.color: pages.palette.mid
                        radius: 5
                    }
                    contentItem: ColumnLayout {
                        spacing: root.height < 350 || systemFields.columns === 2 ? 3 : 5
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            Label {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: root.width < 290 ? root.ui("System", "大行") : root.ui("Selected system", "所選大行")
                                font.bold: true
                            }
                            SpinBox {
                                id: row
                                onDisplayTextChanged: root.edited()
                                Layout.preferredWidth: root.width < 425 ? 95 : 110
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
                                Accessible.name: root.ui("Selected system from the start of the score for move and gap", "從全曲第一大行起算，指定移動小節和部距調整的大行")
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
                            text: root.systemIssue || (root.height < 350 ? "" : root.ui("For the measure move and staff gap below.", "下方可移動小節或調整部距（譜表間距）。"))
                            onVisibleChanged: if (row.activeFocus) Qt.callLater(form.reveal, row)
                        }
                        GridLayout {
                            id: systemFields
                            Layout.fillWidth: true
                            columns: width < 420 ? 1 : 2
                            columnSpacing: 12
                            Label {
                                visible: !root.chinese || root.height >= 350 || systemFields.columns === 2
                                text: root.ui("Move a measure", "移動小節")
                                font.bold: true
                            }
                            ComboBox {
                                id: move
                                onCurrentIndexChanged: root.edited()
                                FontMetrics { id: moveMetrics; font: move.font }
                                function systemsFor(direction) {
                                    return direction === 1 ? (row.value + 1) + " → " + row.value
                                                           : row.value + " → " + (row.value + 1);
                                }
                                function option(direction) {
                                    if (direction < 0) return "";
                                    if (!row.value || !direction) return model[direction];
                                    var action = direction === 1 ? "Take first · " : "Send last · ";
                                    var systems = systemsFor(direction);
                                    if (root.chinese) return (direction === 1 ? "移入首小節 · " : "移出末小節 · ") + systems;
                                    var full = action + "system " + systems;
                                    return moveMetrics.advanceWidth(full) <= availableWidth ? full : action + systems;
                                }
                                delegate: ItemDelegate {
                                    required property int index
                                    width: move.width
                                    text: move.option(index)
                                    horizontalPadding: 6
                                    highlighted: move.highlightedIndex === index
                                }
                                Layout.fillWidth: true
                                Accessible.name: root.ui("Move a measure", "移動小節")
                                Accessible.description: root.systemIssue || (currentIndex
                                    ? root.describeLayout("", row.value, currentIndex, "", 0) : systemHelp.text)
                                model: [root.ui("No move", "不移動"), root.ui("Take first · next → selected", "從下一大行移入首小節"), root.ui("Send last · selected → next", "移出末小節至下一大行")]
                                displayText: option(currentIndex)
                                onActiveFocusChanged: form.reveal(this)
                            }
                        }
                        CheckBox {
                            id: gap
                            verticalPadding: root.chinese && root.height < 350 ? 0 : padding
                            onCheckedChanged: root.edited()
                            onToggled: {
                                forceActiveFocus(Qt.TabFocusReason);
                                Qt.callLater(form.reveal, gap);
                            }
                            Layout.fillWidth: true
                            readonly property string selectedGap: checked && !root.systemIssue
                                ? (root.chinese ? "第 " + row.value + " 大行 · " + root.labelForStaff(staff.value) + " 上方"
                                                : "System " + row.value + " · gap above " + root.labelForStaff(staff.value)) : ""
                            FontMetrics { id: gapMetrics; font: gap.font }
                            readonly property real labelWidth: availableWidth - (indicator ? indicator.width + spacing : 0)
                            readonly property bool compactLabel: root.width < 425 || gapMetrics.advanceWidth(selectedGap) > labelWidth
                            text: {
                                if (root.chinese) {
                                    if (!selectedGap) return row.value ? "設定第 " + row.value + " 大行的部距" : "設定部距";
                                    if (root.width < 290) return "大行 " + row.value + " · 譜表 " + staff.value + " 上方";
                                    return compactLabel ? "第 " + row.value + " 大行 · 第 " + staff.value + " 譜表上方" : selectedGap;
                                }
                                if (!selectedGap) return row.value > 0 ? "Set gap on system " + row.value : root.ui("Set staff gap", "設定部距");
                                if (!compactLabel) return selectedGap;
                                var target = "System " + row.value + " · above staff " + staff.value;
                                if (gapMetrics.advanceWidth(target) <= labelWidth) return target;
                                return "Sys. " + row.value + " · staff " + staff.value;
                            }
                            Accessible.name: selectedGap || text
                            Layout.minimumWidth: 0
                            enabled: root.gapTargets.length > 0
                            onActiveFocusChanged: form.reveal(this)
                        }
                        RowLayout {
                            id: gapFields
                            visible: gap.checked
                            Layout.fillWidth: true
                            spacing: 12
                            ColumnLayout {
                                Layout.fillWidth: systemFields.columns === 2
                                Label {
                                    id: staffLabel
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 0
                                    Layout.minimumWidth: 0
                                    text: gap.compactLabel && root.staffNames[staff.value]
                                          ? root.ui("Staff · ", "譜表 · ") + root.staffNames[staff.value] : root.ui("Staff", "譜表")
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    font.bold: true
                                }
                                SpinBox {
                                    id: staff
                                    onValueChanged: root.edited()
                                    Layout.fillWidth: true
                                    from: 2
                                    to: Math.max(2, root.staffCount)
                                    enabled: gap.checked
                                    Accessible.name: root.ui("Staff number from the top", "從最上方起算的譜表編號")
                                    Accessible.description: root.labelForStaff(value)
                                    onActiveFocusChanged: form.reveal(this)
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: systemFields.columns === 1
                                Layout.preferredWidth: 164
                                Label {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: root.width < 290 ? root.ui("Gap (sp)", "部距 (sp)") : root.width < 360 ? root.ui("Min. gap (sp)", "最小部距 (sp)") : root.ui("Minimum gap (sp)", "最小部距 (sp)")
                                    font.bold: true
                                }
                                TextField {
                                    id: distance
                                    onTextChanged: root.edited()
                                    Layout.fillWidth: true
                                    enabled: gap.checked
                                    text: "9"
                                    Accessible.name: root.ui("Minimum gap in staff spaces", "最小部距，單位為譜距")
                                    Accessible.description: gapFix.visible ? root.disabledReason : gapHelp.text
                                    onActiveFocusChanged: form.reveal(this)
                                }
                            }
                        }
                        Label {
                            id: gapHelp
                            Layout.fillWidth: true
                            visible: (root.height >= 350 || gap.checked || !gap.enabled)
                                     && (!gapFix.visible || gapFix.compact)
                            onYChanged: if (gap.activeFocus && gap.checked) form.reveal(gap)
                            wrapMode: Text.WordWrap
                            font.bold: (!root.validGap && !root.addingDecimal && !gapFix.visible) || !root.validStaff
                            color: font.bold || gapFix.visible ? root.errorInk : palette.windowText
                            onHeightChanged: if (distance.activeFocus) Qt.callLater(form.reveal, distance)
                            text: !root.validStaff ? root.ui("Eligible staff numbers · ", "可選譜表 · ") + root.gapTargets.join(", ")
                                  : root.incompleteDecimal ? root.decimalHint
                                  : gapFix.visible ? root.ui("Gap > 0 sp, e.g. 9.5", "部距須大於 0，例如 9.5")
                                  : !root.validGap ? root.ui("Invalid gap. Enter a value above 0 sp, such as 9.5.", "請輸入大於 0 的部距，例如 9.5。")
                                  : root.staffCount < 2 ? root.ui("Gaps need two staves.", "調整部距至少需要兩個譜表。")
                                  : !gap.enabled ? root.ui("A gap needs a numbered staff with a visible staff above it.", "簡譜譜表的上方須有可見譜表。")
                                  : !gap.checked ? root.ui("Check to choose a staff and minimum gap.", "勾選後可指定譜表與最小部距。")
                                  : root.chinese && root.width < 290 ? "1 sp 為相鄰線距。"
                                  : root.width < 360 ? root.ui("1 sp = one line spacing.", "1 sp 等於相鄰兩線的距離。")
                                  : root.ui("1 sp is the distance between adjacent staff lines.", "1 sp 等於五線譜相鄰兩線的距離。")
                        }
                    }
                }
                Label {
                    id: emptyHelp
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    visible: !form.compact && !root.hasChanges && !root.pasteError
                    wrapMode: Text.WordWrap
                    text: root.ui("Choose page counts, a move or a gap to rebuild.", "請設定每頁大行數、小節移動或部距，再套用重建。")
                }
                ColumnLayout {
                    id: preview
                    // A short reviewed summary should start at its heading, clear of the gap hint.
                    Layout.bottomMargin: root.height < 350 && gap.checked && !confirmMove.visible
                                         ? Math.max(0, form.availableHeight - implicitHeight) : 0
                    // Avoid a partial heading at the bottom of the initial view.
                    Layout.topMargin: {
                        var room = form.availableHeight - targetRow.y - targetRow.height - fields.spacing;
                        return room > 0 && room < intent.y ? room : 0;
                    }
                    spacing: root.width < 360 && confirmMove.visible ? 0 : root.width < 425 ? 2 : 4
                    visible: !!root.requestSummary
                    Layout.fillWidth: true
                    ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 1 }
                    Label { text: root.ui("On apply", "套用後"); font.bold: true }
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
                        text: root.width < 290 ? root.ui("It may have moved.\nCheck before applying.", "小節可能已移動。\n請先核對再勾選。")
                              : root.width < 360 ? root.ui("It may have moved. Check first.\nSelect the box to enable Apply.", "小節可能已移動，請核對。\n仍須移動時才勾選。")
                              : root.ui("Review the score. The measure may have moved.\nIf still needed, select the box to enable Apply.", "小節可能已移動，請核對樂譜。\n確認仍須移動後，勾選下方選項才能套用。")
                    }
                    CheckBox {
                        id: confirmMove
                        visible: root.pastedMove && move.currentIndex > 0
                        text: root.width < 290 ? root.ui("Move still needed", "仍須移動此小節")
                              : root.ui("This move is still needed", "確認仍須移動此小節")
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

        RowLayout {
            id: navigation
            Layout.fillWidth: true
            visible: form.visible && ((form.endY > 0 && form.compact) || (!confirmLink.wide && confirmMove.visible && !confirmMove.checked))
            Button {
                id: jumpButton
                visible: form.compact && form.endY > 0
                implicitWidth: Math.ceil(implicitContentWidth)
                onActiveFocusChanged: if (activeFocus && gapFix.visible) Qt.callLater(form.revealGapError)
                FontMetrics { id: jumpMetrics; font: jumpButton.font }
                readonly property bool returning: form.contentItem.contentY + 1 >= Math.min(form.endY, pages.y + pages.height)
                readonly property bool fixPages: returning && !root.validPages
                text: {
                    if (fixPages) return root.incompleteCount ? root.ui("↑ Add count after comma", "↑ 請補上逗號後的大行數") : root.ui("↑ Fix systems per page", "↑ 請修正每頁大行數");
                    if (gapFix.visible && gapFix.compact && !returning) return root.ui("Gap ↓", "部距 ↓");
                    if (confirmLink.visible && returning)
                        return root.width < 300 ? root.ui("↑ Pages", "↑ 分頁") : root.ui("↑ Page counts", "↑ 每頁大行數");
                    if (root.width < 300 && returning) return root.ui("↑ Page counts", "↑ 每頁大行數");
                    if (root.width < 300 && !root.hasChanges) return root.ui("Moves / gaps ↓", "小節與部距 ↓");
                    if (!returning) {
                        if (root.systemIssue) return root.ui("Check selected system ↓", "檢查所選大行 ↓");
                        if (move.currentIndex) {
                            if (root.chinese) return (move.currentIndex === 1 ? "移入" : "移出") + " · "
                                + move.systemsFor(move.currentIndex) + (gap.checked ? " + 部距" : "") + " ↓";
                            var label = (move.currentIndex === 1 ? "Take first · " : "Send last · ")
                                        + move.systemsFor(move.currentIndex) + (gap.checked ? " + gap" : "") + " ↓";
                            if (jumpMetrics.advanceWidth(label) <= form.width) return label;
                            return gap.checked ? root.ui("Move and gap ↓", "小節與部距 ↓") : root.ui("Measure move ↓", "移動小節 ↓");
                        }
                        if (root.chinese && gap.checked) return "第 " + staff.value + " 譜表上方部距 ↓";
                        return gap.checked ? "Gap above staff " + staff.value + " ↓" : root.ui("Moves and gaps ↓", "小節、部距（譜表間距）↓");
                    }
                    var shortCount = root.width >= 320 && root.counts && root.countDraft.length <= 3;
                    return root.ui("↑ Systems per page", "↑ 每頁大行數") + (shortCount ? " · " + root.countDraft : "");
                }
                palette.buttonText: fixPages ? root.errorInk : pages.palette.buttonText
                flat: true
                verticalPadding: 0
                horizontalPadding: 0
                font.underline: true
                Accessible.description: root.disabledReason + " " + (returning ? root.ui("Return to systems per page.", "返回每頁大行數。")
                                                                              : root.ui("Go to the selected system, move and gap controls.", "前往所選大行、小節移動與部距。"))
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
            Item { Layout.fillWidth: true }
            Label {
                id: emptyHint
                visible: !move.popup.visible && !root.pasteError && !root.hasChanges
                         && jumpButton.implicitWidth + implicitWidth + 8 <= navigation.parent.width
                text: root.chinese ? "未變更" : root.width < 300 ? "No edits" : "No edits yet"
            }
            Button {
                id: editHint
                readonly property real room: navigation.parent.width - jumpButton.implicitWidth - 8
                visible: jumpButton.visible && jumpButton.returning && !move.popup.visible && !root.pasteError
                         && !!root.requestSummary && !confirmLink.visible && implicitWidth <= room
                text: root.chinese ? root.editCount + " 項變更" : root.editCount + (root.editCount === 1 ? " edit" : " edits")
                flat: true
                horizontalPadding: 0
                verticalPadding: 0
                implicitWidth: Math.ceil(implicitContentWidth)
                font.underline: true
                Accessible.name: root.ui("Review ", "檢閱 ") + text
                Accessible.description: root.requestSummary
                onClicked: form.contentItem.contentY = form.previewY
            }
            Button {
                id: confirmLink
                readonly property bool wide: root.width >= 480
                parent: wide ? wideConfirm : navigation
                visible: root.promptMove
                text: root.ui(root.width < 290 ? "Confirm move" : "Confirm move first", "請先確認移動")
                flat: true
                horizontalPadding: 0
                verticalPadding: 0
                font.underline: true
                palette.buttonText: root.warningInk
                Accessible.description: moveHelp.text
                onClicked: {
                    confirmMove.forceActiveFocus(Qt.TabFocusReason);
                    form.contentItem.contentY = form.endY;
                }
            }
        }
        Button {
            id: gapFix
            readonly property bool compact: root.height < 350 && form.endY > 0
            parent: compact ? navigation : gapHelp.parent
            onVisibleChanged: if (visible) Qt.callLater(form.revealGapError)
            onActiveFocusChanged: if (activeFocus) Qt.callLater(form.revealGapError)
            visible: form.visible && !root.pasteError && root.validPages && !root.systemIssue
                     && root.validStaff && !root.validGap && !root.addingDecimal
            text: compact ? root.ui("Fix gap", "修正部距") : root.disabledReason
            implicitWidth: Math.ceil(implicitContentWidth)
            Accessible.description: root.disabledReason + " " + root.ui("Return to the minimum gap field.", "回到最小部距欄位。")
            flat: true
            horizontalPadding: 0
            verticalPadding: 0
            font.underline: true
            palette.buttonText: root.errorInk
            onClicked: {
                distance.forceActiveFocus(Qt.TabFocusReason);
                if (root.addingDecimal) distance.cursorPosition = distance.length;
                else distance.selectAll();
                Qt.callLater(function () {
                    if (root.addingDecimal && root.height < 350)
                        form.contentItem.contentY = Math.min(form.endY, gap.mapToItem(fields, 0, 0).y);
                    else form.reveal(distance);
                });
            }
        }
        Label {
            id: status
            // Keep the reason in sight if the inline hint has scrolled away.
            visible: form.visible && !gapFix.visible && !emptyHelp.visible
                     && (!!root.pasteError || (!!root.disabledReason && !root.addingDecimal && (root.hasChanges || !jumpButton.visible)
                     && (root.validPages || (form.contentItem.contentY > pageHelp.y && !jumpButton.visible))))
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: root.pasteError || (root.validPages ? "" : root.ui("Systems per page · ", "每頁大行數 · ")) + root.disabledReason
            color: root.pasteError || root.hasChanges ? root.errorInk : palette.windowText
        }
        ScrollView {
            id: results
            ScrollBar.vertical.policy: contentHeight > availableHeight ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            rightPadding: contentHeight > availableHeight ? 14 : 0
            // Keep the focused action and its context in view after a resize or disclosure.
            function revealAction() {
                if (!more.activeFocus && !copyButton.activeFocus) return;
                var top = more.activeFocus ? more.y : requestedHeader.y;
                contentItem.contentY = Math.min(top, Math.max(0, contentHeight - availableHeight));
            }
            onContentHeightChanged: revealAction()
            onAvailableHeightChanged: Qt.callLater(revealAction)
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
                    text: root.failed ? root.ui("Rebuild failed", "重建失敗") : root.chinese ? "已完成，有 " + (root.otherWarnings.length + 1) + " 則警告" : "Completed with " + (root.otherWarnings.length + 1)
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
                    text: (checked ? "▾ " : "▸ ") + root.ui("Other warnings (", "其他警告 (") + root.otherWarnings.length + ")"
                    Accessible.name: root.chinese ? (checked ? "收合" : "展開") + "其他警告，共 " + root.otherWarnings.length + " 則" : (checked ? "Hide" : "Show") + " other warnings (" + root.otherWarnings.length + ")"
                    onActiveFocusChanged: if (activeFocus) results.revealAction()
                    onToggled: Qt.callLater(results.revealAction)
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
                    text: root.ui("The score may have changed.", "樂譜可能已變動。")
                    font.bold: true
                }
                Label {
                    id: reviewStep
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.bold: !root.failed
                    text: {
                        if (!root.failed) return root.ui("1. Close and check the score before saving.", "1. 關閉視窗，核對樂譜後再儲存。");
                        if (root.chinese) {
                            var steps = move.currentIndex ? "請確認第 " + row.value + "、" + (row.value + 1) + " 大行間是否已有小節移動。" : "";
                            if (gap.checked) steps += "請檢查第 " + row.value + " 大行第 " + staff.value + " 譜表上方的部距。";
                            return "1. 關閉視窗後，" + (steps || "請核對換行位置與每頁大行數。");
                        }
                        var check = move.currentIndex ? "systems " + row.value + " and " + (row.value + 1) + " for a moved measure."
                                  : gap.checked ? "system " + row.value + " for a changed gap above staff " + staff.value + "."
                                  : "system breaks and page counts.";
                        if (move.currentIndex && gap.checked)
                            check += " Check the gap above staff " + staff.value + " in system " + row.value + ".";
                        return "1. Close and check " + check;
                    }
                }
                Label {
                    id: overlayStep
                    visible: root.failed
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: root.chinese ? "2. " + (root.targetsSystem ? "檢查換頁位置。" : "") + "確認簡譜數字沒有遺漏或重複。"
                          : "2. " + (root.targetsSystem ? "Check page breaks. " : "")
                          + "Look for missing or duplicate Jianpu numbers."
                }
                Label {
                    id: undoStep
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: (root.failed ? "3. " : "2. ") + root.ui("Use Undo only if this rebuild changed the score and is still the latest edit. If unsure, compare with a saved copy first.", "只有這次重建確實改了譜，且仍是最新一筆編輯時，才使用復原。若不確定，請先和之前儲存的副本比對。")
                }
                ToolSeparator { orientation: Qt.Horizontal; Layout.fillWidth: true; verticalPadding: 0 }
                GridLayout {
                    id: requestedHeader
                    Layout.fillWidth: true
                    columns: results.availableWidth >= 375 ? 2 : 1
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: root.ui("Requested layout", "本次要求的版面")
                        font.bold: true
                    }
                    Button {
                        id: copyButton
                        onActiveFocusChanged: if (activeFocus) results.revealAction()
                        text: root.ui("Copy settings", "複製設定")
                        Accessible.description: root.ui("Copy layout values without score or staff names.", "只複製版面設定，不含樂譜或聲部名稱。")
                        horizontalPadding: 12
                        onClicked: {
                            if (!root.outcome) return;
                            var data = root.settingsText();
                            if (!root.parseSettings(data)) {
                                text = root.ui("Too large to paste", "設定過長，無法貼上");
                                return;
                            }
                            var editor = transfer.createObject(root, { text: data });
                            editor.selectAll();
                            editor.copy();
                            editor.destroy();
                            text = root.ui("Settings copied", "已複製設定");
                        }
                    }
                }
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
                    text: root.ui("To reuse, reopen Adjust Layout after review and choose Paste settings.", "如需沿用，核對樂譜後重開「調整版面」，再選「貼上設定」。")
                }
                Item { Layout.fillHeight: true }
            }
        }
        GridLayout {
            Layout.alignment: Qt.AlignRight
            // Reserve the longer final action to avoid shifting the footer during review.
            readonly property bool tightForm: form.visible && root.width < 290
            columns: wideConfirm.visible ? 3
                     : root.width >= 290 || (tightForm && closeButton.implicitContentWidth + 28 + columnSpacing
                     + jumpMetrics.advanceWidth(root.ui("Apply and rebuild", "套用並重建")) <= form.width) ? 2 : 1
            RowLayout {
                id: wideConfirm
                visible: confirmLink.wide && root.promptMove
            }
            Button {
                id: cancelButton
                visible: !!root.pendingSettings
                text: root.ui("Cancel", "取消")
                Accessible.description: root.ui("Keep the current settings.", "保留目前設定。")
                horizontalPadding: 12
                onClicked: root.cancelPaste()
            }
            Button {
                id: reviewPasteButton
                visible: replacement.needsReview
                text: root.ui("Review more", "繼續檢閱")
                Accessible.description: root.ui("Read the copied settings and any options that will be cleared before replacing.", "取代前請核對複製的設定及將被清除的選項。")
                horizontalPadding: 12
                onClicked: replacement.reviewNext()
            }
            Button {
                id: replaceButton
                enabled: !!root.pendingSettings && !replacement.needsReview
                visible: enabled
                text: root.ui("Replace in form", "取代表單設定")
                Accessible.description: replaceHelp.text + " " + copiedHeading.text + " " + copiedSummary.plainSummary + " " + root.clearedSettings
                horizontalPadding: 12
                onClicked: if (enabled) root.fillForm(root.pendingSettings)
            }
            Button {
                id: closeButton
                highlighted: !!root.outcome
                horizontalPadding: parent.tightForm ? 6 : 12
                Layout.preferredWidth: parent.tightForm ? implicitContentWidth + 14 : implicitWidth
                visible: !root.pendingSettings
                text: root.outcome && root.width >= 425 ? root.ui("Close and review score", "關閉並核對樂譜") : root.ui("Close", "關閉")
                Accessible.name: root.outcome ? root.ui("Close and review score", "關閉並核對樂譜") : root.ui("Close", "關閉")
                Accessible.description: root.outcome
                onClicked: quit()
            }
            Button {
                id: applyButton
                horizontalPadding: parent.tightForm ? 6 : 12
                // Keep the last action label while invalid counts hide the preview.
                readonly property string validAction: !root.validPages ? "" : form.reviewing ? root.ui("Review more", "繼續檢閱")
                                                      : form.needsReview || (form.compact && !preview.visible)
                                                        ? root.ui("Review changes", "檢閱變更") : root.ui("Apply and rebuild", "套用並重建")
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
