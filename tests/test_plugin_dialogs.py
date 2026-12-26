"""Optional Qt Quick interaction tests. Run with PySide6-Essentials installed.

Load the real dialogs and JS. Stand in for MuseScore's current score and
capture the rebuild request without invoking the engraving engine.
"""
import faulthandler
import json
import os
from pathlib import Path
import shutil
import tempfile
import unittest

try:
    from PySide6.QtCore import QLocale, Qt, QUrl
    from PySide6.QtGui import QGuiApplication
    from PySide6.QtQml import QQmlEngine, QQmlExpression
    from PySide6.QtQuick import QQuickView
    from PySide6.QtTest import QTest
except ImportError:
    QQuickView = None


PLUGIN = Path(__file__).resolve().parents[1] / "plugins" / "HarpScore"


@unittest.skipUnless(QQuickView, "PySide6-Essentials is needed to exercise Qt Quick")
class DialogTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        os.environ.setdefault("QT_QUICK_BACKEND", "software")
        os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Fusion")
        cls.addClassCleanup(QLocale.setDefault, QLocale())
        QLocale.setDefault(QLocale("en_US"))
        cls.app = QGuiApplication.instance() or QGuiApplication([])

    def open_dialog(self, name="HarpScoreJianpuLayout", count=5, *, piano=(), hidden=(), saved=""):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name)
        module = root / "MuseScore"
        module.mkdir()
        (module / "qmldir").write_text("module MuseScore\nMuseScore 3.0 MuseScore.qml\n")
        (module / "MuseScore.qml").write_text("""
import QtQuick
Item {
    property string title
    property string description
    property string categoryCode
    property string pluginType
    property bool requiresScore
    property string version
    property bool closed: false
    function quit() { closed = true }
    function fraction(a, b) { return a / b }
    property var curScore: ({
        names: [],
        startCmd: function() {},
        endCmd: function() {},
        replaceInstrument: function() {},
        setInstrumentName: function(part, time, name) { this.names.push(name) },
        setInstrumentAbbreviature: function() {},
        nstaves: %d,
        nmeasures: 8,
        staves: %s,
        parts: %s
    })
}""" % (count, json.dumps([{"show": i not in hidden} for i in range(1, count + 1)]),
        json.dumps([{"instrumentId": "piano" if i in piano else "harmonica-c16c",
                     "longName": "Piano" if i in piano else "Chromatic",
                     "show": i not in hidden, "startTrack": (i - 1) * 4}
                    for i in range(1, count + 1)])))
        (root / "HarpScoreJianpu.qml").write_text("""
import MuseScore 3.0
MuseScore {
    property bool layoutDialog
    property var report: ({errors: [], warnings: []})
    property var received: null
    // Null when the host cannot be read, as in a real rebuild.
    property var state: null
    property var stateAfter: null
    property int runs: 0
    function scoreState() { return state }
    function convertScore(options) { received = options; runs++; state = stateAfter }
    function resetRun() { report = {errors: [], warnings: []} }
    property string saved: ""
    property bool canSave: true
    function saveRequest(text) { if (canSave) saved = text; return canSave }
    function savedRequest() { return "SAVED" }
    property var rows: ({fixed: false, rows: []})
    function currentRows() { return rows }
}""")
        base = root / "HarpScoreJianpu.qml"
        base.write_text(base.read_text().replace('"SAVED"', json.dumps(saved)))
        for filename in (name + ".qml", "jianpu-core.js"):
            shutil.copy(PLUGIN / filename, root)
        self.view = QQuickView()
        self.view.setResizeMode(QQuickView.SizeRootObjectToView)
        self.addCleanup(self.view.close)
        self.view.engine().addImportPath(str(root))
        self.view.setSource(QUrl.fromLocalFile(str(root / (name + ".qml"))))
        self.assertIsNotNone(self.view.rootObject(), self.view.errors())
        self.view.show()
        self.view.requestActivate()
        self.app.processEvents()

    def qml(self, code):
        obj = self.view.rootObject()
        expression = QQmlExpression(QQmlEngine.contextForObject(obj), obj, code)
        value, _ = expression.evaluate()
        self.assertFalse(expression.hasError(), expression.error().toString())
        self.app.processEvents()
        return value

    def test_large_ensemble_follows_keyboard_focus(self):
        self.open_dialog("HarpScoreEnsemble", 18)
        self.assertGreater(self.qml("list.contentHeight"), self.qml("list.height"))
        for _ in range(18):
            QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertGreater(self.qml("list.contentY"), 0)
        QTest.keyClick(self.view, Qt.Key_Down)
        self.assertEqual(self.qml("partModel.get(17).roleIndex"), 2)
        self.assertEqual(self.qml("partModel.get(0).roleIndex"), 1)
        QTest.keyClick(self.view, Qt.Key_Escape)
        self.assertTrue(self.qml("closed"))

    def test_preview_updates_before_applying_roles(self):
        self.open_dialog("HarpScoreEnsemble", 3)
        self.assertEqual(json.loads(self.qml("JSON.stringify(assignedNames)")), ["C H. 1", "C H. 2", "C H. 3"])
        self.qml('partModel.setProperty(0, "roleIndex", 3); partModel.setProperty(1, "roleIndex", 0)')
        self.assertEqual(json.loads(self.qml("JSON.stringify(assignedNames)")), ["DB H.", "Chromatic", "C H."])
        self.qml("applyButton.clicked()")
        self.assertEqual(json.loads(self.qml("JSON.stringify(curScore.names)")), ["DB H.", "C H."])

    def test_empty_ensemble(self):
        self.open_dialog("HarpScoreEnsemble", 0)
        self.assertFalse(self.qml("applyButton.enabled"))

    def test_chinese_role_labels_keep_instrument_ids_and_score_names(self):
        self.addCleanup(QLocale.setDefault, QLocale())
        QLocale.setDefault(QLocale("zh_TW"))
        self.open_dialog("HarpScoreEnsemble", 3)
        self.assertEqual(json.loads(self.qml("JSON.stringify(roleLabels)")),
                         ["保留原設定", "半音階口琴", "和弦口琴", "低音口琴"])
        self.assertIn("保留原設定", self.qml("instructions.text"))
        self.assertEqual(self.qml("applyButton.text"), "套用角色")
        self.qml('partModel.setProperty(0, "roleIndex", 3); partModel.setProperty(1, "roleIndex", 0)')
        self.assertEqual(json.loads(self.qml("JSON.stringify(assignedNames)")), ["DB H.", "Chromatic", "C H."])
        self.assertEqual(self.qml("instrumentFor[roles[3]]"), "bass-harmonica")
        self.click_control("applyButton")
        self.assertEqual(json.loads(self.qml("JSON.stringify(curScore.names)")), ["DB H.", "C H."])
        self.view.close()
        self.open_dialog("HarpScoreEnsemble", 0)
        self.assertIn("沒有可指定的聲部", self.qml("instructions.text"))
        self.assertFalse(self.qml("applyButton.enabled"))

    def test_single_staff(self):
        self.open_dialog(count=1)
        self.assertFalse(self.qml("gap.enabled"))
        self.assertFalse(self.qml("applyButton.enabled"))
        QTest.keyClick(self.view, Qt.Key_4)
        self.assertTrue(self.qml("applyButton.enabled"))

    def test_incomplete_count_keeps_the_hint_and_disables_apply(self):
        self.open_dialog()
        before = self.qml("pageHelp.height")
        self.qml('pages.text = "4,"')
        self.assertTrue(self.qml("addingCount"))
        self.assertTrue(self.qml("!pageHelp.font.bold && pageHelp.color === pageHelp.palette.windowText"))
        self.assertFalse(self.qml("applyButton.enabled"))
        self.assertEqual(self.qml("applyButton.text"), "Apply and rebuild")
        self.assertEqual(self.qml("pageHelp.height"), before)
        self.assertIn("4,5", self.qml("pageHelp.text"))
        self.assertFalse(self.qml("status.visible"))
        self.assertFalse(self.qml("preview.visible"))
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("row.activeFocus"))
        self.assertFalse(self.qml("addingCount"))
        self.assertTrue(self.qml("pageHelp.font.bold && pageHelp.color === errorInk && !applyButton.enabled"))
        self.assertIn("remove the comma", self.qml("pageHelp.text"))

    def test_only_a_valid_count_prefix_gets_neutral_guidance_while_typing(self):
        self.open_dialog()
        for draft in ("0,", "4,,", "4,0", "4,x"):
            with self.subTest(draft=draft):
                self.qml(f'pages.text = "{draft}"')
                self.assertTrue(self.qml("pages.activeFocus && !addingCount && !applyButton.enabled"))
                self.assertTrue(self.qml("pageHelp.font.bold && pageHelp.color === errorInk"))
        self.qml('pages.text = "4, 5,"')
        self.assertTrue(self.qml("addingCount && !applyButton.enabled && !pageHelp.font.bold"))
        self.assertEqual(self.qml("pageHelp.color"), self.qml("pageHelp.palette.windowText"))

    def test_invalid_count_does_not_promise_to_change_the_score_on_tab(self):
        self.open_dialog()
        self.view.resize(425, 380)
        QTest.keyClick(self.view, Qt.Key_4)
        QTest.qWait(50)
        top = self.qml("move.mapToItem(form, 0, 0).y")
        QTest.keyClick(self.view, Qt.Key_Comma)
        QTest.keyClick(self.view, Qt.Key_Tab)
        QTest.qWait(50)
        self.assertTrue(self.qml("row.activeFocus && !systemHelp.visible && !applyButton.enabled"))
        self.assertEqual(self.qml("move.mapToItem(form, 0, 0).y"), top)
        for field in ("row.Accessible.description", "move.Accessible.description"):
            self.assertEqual(self.qml(field), "For the measure move and staff gap below.")
        self.assertIn("remove the comma", self.qml("pageHelp.text"))
        self.assertTrue(self.qml("received === null"))

    def test_page_hint_describes_the_entry_in_one_line(self):
        self.open_dialog()
        for width, height in [(320, 240), (425, 380)]:
            self.view.resize(width, height)
            for counts, hint in [("", "4,5 → 4 on page 1, then 5 each."), ("1", "1 system on every page."),
                                 ("4", "4 systems on every page."), ("3, 7", "3 on page 1, then 7 each."),
                                 ("3,7,8", "The last count repeats."), ("123456789", "Same count on every page.")]:
                with self.subTest(width=width, counts=counts):
                    self.qml(f'pages.text = "{counts}"')
                    self.assertIn(hint, self.qml("pageHelp.text"))
                    self.assertEqual(self.qml("pages.Accessible.description"), self.qml("pageHelp.text"))
                    self.assertEqual(self.qml("pageHelp.lineCount"), 1)

    def test_validate_and_apply(self):
        self.open_dialog()
        self.qml('pages.text = "4,"; move.currentIndex = 2')
        self.assertFalse(self.qml("applyButton.enabled"))
        self.qml('pages.text = "4, 5"; gap.checked = true; distance.text = "0"')
        self.assertFalse(self.qml("applyButton.enabled"))
        self.qml('distance.text = "9.5"; row.value = 2; staff.value = 3')
        self.assertTrue(self.qml("applyButton.enabled"))
        self.qml("applyButton.clicked()")
        self.assertEqual(json.loads(self.qml("JSON.stringify(received)")),
                         {"systems": [4, 5], "moves": [[2, -1]], "gaps": [[2, 3, 9.5]]})
        self.assertTrue(self.qml("closed"))

    def test_do_not_repeat_a_move_after_a_warning(self):
        self.open_dialog()
        self.qml('move.currentIndex = 1; report.warnings.push("Review breaks"); applyButton.clicked()')
        self.assertEqual(self.qml("outcome"), "Review breaks")
        self.assertFalse(self.qml("applyButton.enabled"))
        self.assertTrue(self.qml("closeButton.activeFocus"))
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("closed"))

    def test_show_the_error_without_a_stack_trace(self):
        self.open_dialog()
        self.qml('move.currentIndex = 1; report.errors.push("Failed fn@file:///test.qml:5"); applyButton.clicked()')
        self.assertTrue(self.qml("failed"))
        self.assertEqual(self.qml("outcome"), "Failed")
        self.assertIn("system 2 into system 1", self.qml("requestSummary"))
        self.assertEqual(self.qml("closeButton.text"), "Close and review score")
        self.assertFalse(self.qml("applyButton.enabled"))

    def test_disabled_reason_stays_visible_in_small_dialog(self):
        self.open_dialog()
        self.view.resize(320, 240)
        QTest.qWait(30)
        self.qml("form.contentItem.contentY = form.endY")
        self.assertIn("Choose a change", self.qml("jumpButton.Accessible.description"))
        self.qml('pages.text = "4,"; form.contentItem.contentY = pageHelp.y + pageHelp.height')
        self.assertTrue(self.qml("jumpButton.visible && jumpButton.fixPages && !status.visible && !applyButton.enabled"))
        self.assertIn("4,5", self.qml("jumpButton.Accessible.description"))
        self.assertLessEqual(self.qml("jumpButton.mapToItem(root, 0, jumpButton.height).y"), 240)
        self.qml('pages.text = ""; gap.checked = true; distance.text = "0"')
        self.assertTrue(self.qml("gapFix.visible && !gapHelp.font.bold && !applyButton.enabled"))
        self.assertIn("Gap > 0 sp", self.qml("gapHelp.text"))
        self.assertEqual(self.qml("gapFix.text"), "Fix gap")
        self.assertLessEqual(self.qml("gapFix.mapToItem(root, 0, gapFix.height).y"), 240)
        self.qml('distance.text = "9"')
        self.assertTrue(self.qml("applyButton.enabled"))
        self.assertFalse(self.qml("status.visible"))

    def test_keyboard_reveals_each_field_in_small_dialog(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml("gap.checked = true")
        names = ["pages", "row", "move", "gap", "staff", "distance"]
        for direction, fields in [(Qt.Key_Tab, names), (Qt.Key_Backtab, names[::-1])]:
            for i, name in enumerate(fields):
                if i:
                    QTest.keyClick(self.view, direction)
                self.assertTrue(self.qml(f"{name}.activeFocus"), name)
                top = self.qml(f"{name}.mapToItem(form, 0, 0).y")
                self.assertGreaterEqual(top, 0, name)
                self.assertLessEqual(top + self.qml(f"{name}.height"), self.qml("form.availableHeight"), name)

    def test_impossible_move_is_editable_before_rebuild(self):
        self.open_dialog()
        self.qml('pages.text = "4,5"; row.value = 7; move.currentIndex = 1')
        self.assertIn("Too few measures", self.qml("systemIssue"))
        self.assertFalse(self.qml("applyButton.enabled"))
        self.assertTrue(self.qml("received === null"))
        self.qml("row.value = 2")
        self.assertTrue(self.qml("applyButton.enabled"))
        self.assertEqual(self.qml("pages.text"), "4,5")

    def test_layout_warning_identifies_the_page(self):
        self.open_dialog()
        self.qml('pages.text = "4,5"; report.pageStarts = [[1,3,5], [8]]; '
                 'report.warnings.push("Check Chord dynamics"); '
                 'report.warnings.push("systems per page limited by available height or existing breaks; check pageStarts"); '
                 'applyButton.clicked()')
        self.assertIn("Page 1 has 3 systems instead of 4", self.qml("outcome"))
        self.assertNotIn("pageStarts", self.qml("outcome"))
        self.assertIn("4,5", self.qml("requestSummary"))
        self.assertTrue(self.qml("more.visible"))
        self.assertEqual(self.qml("outcomeTitle.text"), "Completed with 2 warnings")
        self.assertLess(self.qml("more.y"), self.qml("reuseHelp.y"))
        self.qml("more.forceActiveFocus()")
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("more.checked"))
        self.assertEqual(self.qml("otherWarnings[0]"), "Check Chord dynamics")
        self.assertFalse(self.qml("applyButton.enabled"))

    def test_warning_disclosure_stays_in_view_on_tab_and_toggle(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('pages.text = "3"; report.pageStarts = [[1, 2], [3]]; '
                 'report.warnings = ["check pageStarts", "Check staff 2. ".repeat(40)]; '
                 'applyButton.clicked()')

        def assert_visible():
            self.app.processEvents()
            self.assertTrue(self.qml("more.activeFocus"))
            top = self.qml("more.mapToItem(results, 0, 0).y")
            self.assertGreaterEqual(top, 0)
            self.assertLessEqual(top + self.qml("more.height"), self.qml("results.availableHeight"))

        for direction in [Qt.Key_Tab, Qt.Key_Backtab]:
            self.assertTrue(self.qml("closeButton.activeFocus"))
            self.qml("results.contentItem.contentY = 0")
            # The scroll view and Copy settings can both precede the disclosure.
            for _ in range(3):
                QTest.keyClick(self.view, direction)
                if self.qml("more.activeFocus"):
                    break
            assert_visible()
            for checked in (True, False):
                QTest.keyClick(self.view, Qt.Key_Space)
                self.assertEqual(self.qml("more.checked"), checked)
                assert_visible()
            QTest.keyClick(self.view, Qt.Key_Tab)
            self.assertTrue(self.qml("copyButton.activeFocus"))
            QTest.keyClick(self.view, Qt.Key_Tab)
            self.assertTrue(self.qml("closeButton.activeFocus"))

    def test_intent_updates_before_rebuild(self):
        self.open_dialog()
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("row.activeFocus"))
        self.assertFalse(self.qml("applyButton.enabled"))
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("move.activeFocus"))
        QTest.keyClick(self.view, Qt.Key_Down)
        self.assertTrue(self.qml("preview.visible"))
        self.assertIn("system 2 into system 1", self.qml("intent.text"))
        self.qml('row.value = 2; staff.value = 3; gap.checked = true; distance.text = "9.5"')
        self.assertIn("system 3 into system 2", self.qml("intent.text"))
        self.assertIn("System 2 · at least 9.5 sp above staff 3 (Chromatic)", self.qml("intent.text"))
        self.qml("move.currentIndex = 2")
        self.assertIn("system 2 to system 3", self.qml("intent.text"))
        self.qml("move.currentIndex = 0")
        self.assertTrue(self.qml("row.enabled"))
        self.assertNotIn("measure", self.qml("intent.text"))
        self.qml("gap.checked = false")
        self.assertTrue(self.qml("row.enabled"))
        self.assertFalse(self.qml("preview.visible"))
        self.assertTrue(self.qml("received === null"))

    def test_keyboard_exposes_preview_before_apply_in_short_dialog(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('move.currentIndex = 1; gap.checked = true')
        self.qml('distance.forceActiveFocus()')
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("jumpButton.activeFocus"))
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("editHint.activeFocus"))
        QTest.keyClick(self.view, Qt.Key_Tab)
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("applyButton.activeFocus"))
        self.assertGreaterEqual(self.qml("intent.mapToItem(form, 0, 0).y"), 0)
        self.assertLessEqual(self.qml("intent.mapToItem(form, 0, intent.height).y"), self.qml("form.availableHeight"))
        self.assertTrue(self.qml("received === null"))

    def click_control(self, name):
        QTest.qWait(30)
        point = self.qml(f"{name}.mapToItem(root, {name}.width / 2, {name}.height / 2)")
        QTest.mouseClick(self.view, Qt.LeftButton, Qt.NoModifier, point.toPoint())
        self.app.processEvents()

    def test_invalid_system_does_not_reuse_the_previous_number(self):
        self.open_dialog()
        for key in (Qt.Key_Backspace, Qt.Key_0):
            self.qml("move.currentIndex = 1; row.value = 2; row.forceActiveFocus(); row.contentItem.selectAll()")
            QTest.keyClick(self.view, key)
            self.assertFalse(self.qml("applyButton.enabled"))
            self.assertIn("system number", self.qml("systemIssue"))
            self.assertFalse(self.qml("preview.visible"))
            self.click_control("applyButton")
            self.assertTrue(self.qml("received === null"))
            QTest.keyClick(self.view, Qt.Key_Tab)
            self.assertFalse(self.qml("applyButton.enabled"))
            self.qml("row.forceActiveFocus(); row.contentItem.selectAll()")
            QTest.keyClick(self.view, Qt.Key_3)
            self.assertTrue(self.qml("applyButton.enabled"))
            self.assertIn("system 4 into system 3", self.qml("intent.text"))

    def test_mouse_must_review_offscreen_intent_before_apply(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('move.currentIndex = 1; gap.checked = true; pages.text = "4,5"; form.contentItem.contentY = 0')
        self.assertEqual(self.qml("applyButton.text"), "Review changes")
        self.click_control("applyButton")
        self.assertTrue(self.qml("received === null"))
        self.assertGreaterEqual(self.qml("intent.mapToItem(form, 0, 0).y"), 0)
        self.assertLessEqual(self.qml("intent.mapToItem(form, 0, intent.height).y"), self.qml("form.availableHeight"))
        self.assertEqual(self.qml("applyButton.text"), "Apply and rebuild")
        self.qml("form.contentItem.contentY = 0")
        self.click_control("applyButton")
        self.assertTrue(self.qml("received === null"))
        self.click_control("applyButton")
        self.assertTrue(self.qml("received !== null"))

    def test_gap_requires_numbered_part_and_visible_staff_above(self):
        self.open_dialog(count=6, piano=(2,), hidden=(4,))
        self.assertEqual(json.loads(self.qml("JSON.stringify(gapTargets)")), [3, 6])
        self.qml("gap.checked = true")
        for staff in (2, 4, 5):
            self.qml(f"staff.value = {staff}")
            self.assertFalse(self.qml("applyButton.enabled"))
            self.click_control("applyButton")
            self.assertTrue(self.qml("received === null"))
        self.qml("staff.value = 6")
        self.assertTrue(self.qml("applyButton.enabled"))
        self.assertIn("staff 6 (Chromatic)", self.qml("gap.text"))

    def test_no_gap_choice_for_piano_only_lower_staff(self):
        self.open_dialog(count=2, piano=(2,))
        self.assertFalse(self.qml("gap.enabled"))
        self.assertIn("numbered staff", self.qml("gapHelp.text"))

    def test_error_without_move_keeps_copyable_settings_and_does_not_infer_a_source(self):
        self.open_dialog()
        self.qml('pages.text = "4,5"; report.errors.push("move would leave an empty system"); applyButton.clicked()')
        self.assertNotIn("source system", self.qml("outcome"))
        self.assertIn("would have no measures", self.qml("outcome"))
        self.assertIn("Check line breaks", self.qml("outcome"))
        self.assertIn("system breaks and page counts", self.qml("reviewStep.text"))
        self.view.resize(320, 240)
        QTest.qWait(50)
        self.assertLessEqual(self.qml("reviewStep.y + reviewStep.height"), self.qml("results.availableHeight"))
        self.view.resize(510, 560)
        QTest.qWait(50)
        self.assertFalse(self.qml("applyButton.enabled"))
        self.click_control("copyButton")
        self.assertEqual(self.app.clipboard().text(), self.qml("settingsText()"))

    def test_incomplete_system_survives_focus_changes_until_corrected(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('row.locale = Qt.locale("en_US"); move.currentIndex = 1')
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.qml("row.contentItem.selectAll()")
        QTest.keyClick(self.view, Qt.Key_3)
        QTest.keyClick(self.view, Qt.Key_Comma)
        for key in (Qt.Key_Tab, Qt.Key_Backtab, Qt.Key_Tab):
            QTest.keyClick(self.view, key)
            self.assertEqual(self.qml("row.contentItem.text"), "3,")
            self.assertTrue(self.qml("systemHelp.visible"))
            self.assertFalse(self.qml("applyButton.enabled"))
            self.click_control("applyButton")
            self.assertTrue(self.qml("received === null"))
        self.qml("row.forceActiveFocus(); row.contentItem.cursorPosition = 2")
        QTest.keyClick(self.view, Qt.Key_Backspace)
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("applyButton.enabled"))
        self.assertIn("system 4 into system 3", self.qml("intent.text"))

    def test_long_summary_requires_review_to_the_end(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('move.currentIndex = 1; gap.checked = true; pages.text = "4,".repeat(250) + "5"')
        self.assertGreater(self.qml("intent.height"), self.qml("form.availableHeight"))
        self.click_control("applyButton")
        self.assertTrue(self.qml("received === null"))
        self.assertEqual(self.qml("applyButton.text"), "Review more")
        while self.qml("form.needsReview"):
            before = self.qml("form.contentItem.contentY")
            self.click_control("applyButton")
            self.assertTrue(self.qml("received === null"))
            delta = self.qml("form.contentItem.contentY") - before
            self.assertGreater(delta, 0)
            self.assertLess(delta, self.qml("form.availableHeight"))
        self.assertLessEqual(self.qml("intent.mapToItem(form, 0, intent.height).y"), self.qml("form.availableHeight"))
        self.assertEqual(self.qml("applyButton.text"), "Apply and rebuild")
        self.click_control("applyButton")
        self.assertEqual(self.qml("received.systems.length"), 251)

    def test_copy_warning_settings_without_repeating_the_move(self):
        self.open_dialog()
        self.qml('move.currentIndex = 1; report.warnings.push("Review breaks"); applyButton.clicked()')
        self.assertTrue(self.qml("copyButton.visible"))
        self.qml("received = null")
        self.click_control("copyButton")
        self.assertEqual(self.app.clipboard().text(), self.qml("settingsText()"))
        self.assertTrue(self.qml("received === null && !applyButton.enabled"))

    def test_unused_invalid_system_does_not_block_page_counts(self):
        self.open_dialog()
        self.qml('pages.text = "4,5"; row.value = 0')
        self.assertEqual(self.qml("requestSummary"), "Systems per page · 4,5")
        self.assertEqual(self.qml("systemIssue"), "")
        self.assertTrue(self.qml("applyButton.enabled"))
        self.qml("gap.checked = true")
        self.assertFalse(self.qml("applyButton.enabled"))
        self.assertIn("system number", self.qml("systemHelp.text"))
        self.qml("gap.checked = false")
        self.click_control("applyButton")
        self.assertEqual(json.loads(self.qml("JSON.stringify(received)")), {"systems": [4, 5]})

    def test_copy_reopen_paste_and_confirm_before_repeating_move(self):
        self.open_dialog()
        self.qml('pages.text = "4, 5"; row.value = 2; move.currentIndex = 2; '
                 'gap.checked = true; staff.value = 3; distance.text = "9.5"; '
                 'report.warnings.push("Check staff"); applyButton.clicked()')
        self.assertEqual(self.qml("outcomeTitle.text"), "Completed with 1 warning")
        self.click_control("copyButton")
        self.assertEqual(self.app.clipboard().text(), "HarpScore layout v1\nSystems per page 4,5\nSystem 2\n"
                         "Send last to next system\nMinimum gap 9.5 sp above staff 3")
        self.view.close()
        self.open_dialog()
        self.assertTrue(self.qml("pasteButton.enabled && !hasChanges"))
        self.click_control("pasteButton")
        self.assertTrue(self.qml("confirmMove.visible && confirmMove.activeFocus && pasteButton.enabled"))
        self.assertTrue(self.qml("filledNote.visible && filledNote.text.includes('Form filled in') && pasteButton.text === 'Paste settings'"))
        self.assertIn("system 2 to system 3", self.qml("requestSummary"))
        self.assertIn("9.5 sp above staff 3", self.qml("requestSummary"))
        self.assertTrue(self.qml("received === null"))
        if self.qml("form.needsReview"):
            self.click_control("applyButton")
        self.assertFalse(self.qml("applyButton.enabled"))
        self.click_control("applyButton")
        self.assertTrue(self.qml("received === null"))
        self.click_control("confirmMove")
        self.assertTrue(self.qml("applyButton.enabled && received === null"))
        self.click_control("applyButton")
        self.assertEqual(json.loads(self.qml("JSON.stringify(received)")),
                         {"systems": [4, 5], "moves": [[2, -1]], "gaps": [[2, 3, 9.5]]})

    def test_paste_rejects_invalid_or_incompatible_settings_as_a_unit(self):
        self.open_dialog(piano=(3,))
        prefix = "HarpScore layout v1\nSystems per page 4,5\n"
        for bad in ["", "plain text", prefix + "System 2", prefix + "System 9\nTake first from next system",
                    prefix + "System 2\nMinimum gap 9 sp above staff 3",
                    prefix + "System 1\nMinimum gap 0 sp above staff 2",
                    prefix + "System 1\nMinimum gap 10 sp above staff 6",
                    prefix + "System 1\nSend last to next system\nUnrecognized",
                    prefix + "System 1\nTake first from next system\n" + "4" * 8192]:
            self.app.clipboard().setText(bad)
            self.click_control("pasteButton")
            self.assertTrue(self.qml("!!pasteError && pasteButton.enabled && !hasChanges"))
            self.assertTrue(self.qml("row.value === 1 && received === null && !applyButton.enabled"))
        self.app.clipboard().setText(prefix.rstrip())
        self.click_control("pasteButton")
        self.assertEqual(self.qml("pages.text"), "4,5")
        self.assertTrue(self.qml("!pasteError && received === null && !confirmMove.visible"))

    def test_paste_cannot_overwrite_even_reverted_user_edits(self):
        self.open_dialog()
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 4,5")
        QTest.keyClick(self.view, Qt.Key_3)
        QTest.keyClick(self.view, Qt.Key_Backspace)
        self.click_control("pasteButton")
        self.assertTrue(self.qml("replacement.visible && cancelButton.activeFocus && !applyButton.enabled"))
        self.qml("applyButton.clicked()")
        QTest.keyClick(self.view, Qt.Key_Escape)
        self.assertTrue(self.qml("!closed && !pendingSettings && !hasChanges && received === null"))

    def test_pasted_move_must_be_confirmed_again_after_change(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.app.clipboard().setText("HarpScore layout v1\nSystem 2\nTake first from next system")
        self.click_control("pasteButton")
        self.click_control("applyButton")
        self.assertFalse(self.qml("applyButton.enabled"))
        self.click_control("confirmMove")
        self.assertTrue(self.qml("applyButton.enabled"))
        self.qml("row.value = 3")
        self.assertFalse(self.qml("confirmMove.checked"))
        self.assertTrue(self.qml("received === null"))

    def test_paste_button_keeps_the_page_field_in_place(self):
        self.open_dialog()
        self.view.resize(320, 240)
        QTest.qWait(30)
        top = self.qml("pages.y")
        self.assertLessEqual(self.qml("pageHelp.mapToItem(form, 0, pageHelp.height).y"),
                             self.qml("form.availableHeight"))
        QTest.keyClick(self.view, Qt.Key_4)
        QTest.qWait(30)
        self.assertTrue(self.qml("pasteButton.visible && pasteButton.enabled"))
        self.assertIn("Only fills the form", self.qml("pasteButton.Accessible.description"))
        self.assertIn("Asks before replacing", self.qml("pasteButton.Accessible.description"))
        self.assertEqual(self.qml("pages.y"), top)

    def test_repeated_move_help_stays_with_the_checkbox_in_a_small_dialog(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.app.clipboard().setText("HarpScore layout v1\nSystem 2\nTake first from next system")
        self.click_control("pasteButton")
        QTest.qWait(30)
        self.qml("gap.forceActiveFocus()")
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("confirmMove.activeFocus && moveHelp.visible && !applyButton.enabled"))
        self.assertGreaterEqual(self.qml("moveHelp.mapToItem(form, 0, 0).y"), 0)
        self.assertLessEqual(self.qml("confirmMove.mapToItem(form, 0, confirmMove.height).y"),
                             self.qml("form.availableHeight"))
        self.assertIn("may have moved", self.qml("moveHelp.text"))
        self.assertIn("enable Apply", self.qml("moveHelp.text"))
        for name in ("confirmMove", "applyButton"):
            self.assertEqual(self.qml(f"{name}.Accessible.description"), self.qml("moveHelp.text"))
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("applyButton.enabled && received === null"))

    def test_result_shows_copy_and_paste_together_and_recovery_copy(self):
        self.open_dialog()
        self.qml('pages.text = "3"; report.warnings.push("Review score", "Check the page"); applyButton.clicked()')
        QTest.qWait(30)
        self.assertGreater(self.qml("reuseHelp.y"), self.qml("undoStep.y"))
        self.assertLess(self.qml("reuseHelp.y - settings.y - settings.height"), 24)
        self.assertTrue(self.qml("copyButton.parent === requestedHeader && requestedHeader.y > undoStep.y"))
        self.assertLess(self.qml("settings.y - requestedHeader.y - requestedHeader.height"), 24)
        self.assertIn("Load last settings", self.qml("reuseHelp.text"))
        self.assertTrue(self.qml("reuseHelp.text.startsWith('To try again') && !checks.visible && !backButton.visible"))
        self.assertIn("applied. Check it before saving", self.qml("scoreStatus.text"))
        self.assertIn("copy saved before rebuilding", self.qml("undoStep.text"))
        self.assertLessEqual(self.qml("undoStep.y + undoStep.height"), self.qml("results.availableHeight"))

    def test_failed_rebuild_names_requested_systems_and_overlay_checks(self):
        self.open_dialog()
        self.qml('move.currentIndex = 2; row.value = 2; gap.checked = true; staff.value = 4; '
                 'report.errors.push("move would leave an empty system"); applyButton.clicked()')
        self.assertTrue(self.qml("scoreCheck === 'unknown' && !reviewStep.visible && !backButton.visible"))
        self.assertIn("may have changed", self.qml("scoreStatus.text"))
        self.click_control("checks")
        self.assertTrue(self.qml("reviewStep.visible && overlayStep.visible"))
        self.assertIn("Systems 2 and 3", self.qml("reviewStep.text"))
        self.assertIn("Page breaks", self.qml("overlayStep.text"))
        self.assertIn("missing or duplicate Jianpu numbers", self.qml("overlayStep.text"))
        self.assertIn("moved measure", self.qml("reviewStep.text"))
        self.assertIn("gap above staff 4 in system 2", self.qml("reviewStep.text"))
        self.assertIn("compare with your pre-rebuild copy", self.qml("undoStep.text"))
        self.assertFalse(self.qml("applyButton.enabled"))

    def test_stopped_rebuild_that_left_the_score_alone_returns_to_the_same_form(self):
        self.open_dialog()
        self.qml('pages.text = "4,5"; row.value = 2; move.currentIndex = 1; state = "a"; stateAfter = "a"; '
                 'report.errors.push("move would leave an empty system"); applyButton.clicked()')
        self.assertTrue(self.qml("unchanged && backButton.activeFocus && checks.visible && !reviewStep.visible && !reuseHelp.visible"))
        self.assertIn("No differences found", self.qml("scoreStatus.text"))
        self.assertEqual(self.qml("closeButton.text"), "Close")
        reason = self.qml("outcome")
        QTest.keyClick(self.view, Qt.Key_Space)
        # Returning keeps the draft and the reason, and never rebuilds by itself.
        self.assertTrue(self.qml("form.visible && !outcome && runs === 1 && move.activeFocus"))
        self.assertTrue(self.qml("pages.text === '4,5' && row.value === 2 && move.currentIndex === 1"))
        self.assertTrue(self.qml("moveReason.visible && !pageReason.visible && !gapReason.visible && !applyButton.enabled"))
        self.assertEqual(self.qml("moveReason.text"), reason)
        QTest.keyClick(self.view, Qt.Key_Return)
        self.qml("applyButton.clicked()")
        self.assertTrue(self.qml("runs === 1"))
        # The same request stays blocked, even when it is typed in again.
        self.qml("row.value = 3")
        self.assertTrue(self.qml("!moveReason.visible && applyButton.enabled"))
        self.qml("row.value = 2")
        self.assertTrue(self.qml("moveReason.visible && !applyButton.enabled"))
        self.qml("move.currentIndex = 0")
        self.assertTrue(self.qml("!moveReason.visible && applyButton.enabled"))
        self.qml("applyButton.clicked()")
        self.assertTrue(self.qml("runs === 2 && closed"))
        self.assertEqual(json.loads(self.qml("JSON.stringify(received)")), {"systems": [4, 5]})

    def test_only_a_matching_score_offers_the_way_back(self):
        for before, after, check in [("a", "b", "changed"), ("a", "", "unknown"), ("", "a", "unknown")]:
            with self.subTest(check=check, before=before):
                self.open_dialog()
                self.qml(f'pages.text = "4"; state = "{before}" || null; stateAfter = "{after}" || null; '
                         'report.errors.push("Failed"); applyButton.clicked()')
                self.assertEqual(self.qml("scoreCheck"), check)
                self.assertTrue(self.qml("!backButton.visible && checks.visible && closeButton.activeFocus"))
                self.qml("backToSettings()")
                self.assertTrue(self.qml("!!outcome && runs === 1 && !form.visible"))
                self.view.close()

    def test_a_stopped_gap_or_page_count_is_explained_beside_its_field(self):
        for setup, error, field in [('gap.checked = true', "cannot insert staff spacer", "gapReason"),
                                    ('pages.text = "4"', "requested layout does not fit", "pageReason")]:
            for size in ((510, 560), (320, 240)):
                with self.subTest(field=field, size=size):
                    self.open_dialog()
                    self.view.resize(*size)
                    self.qml(f'{setup}; state = "a"; stateAfter = "a"; report.errors.push("{error}"); '
                             'for (var i = 0; i < 6 && !outcome; i++) applyButton.clicked()')
                    self.click_control("backButton")
                    QTest.qWait(80)
                    self.assertTrue(self.qml(f"{field}.visible && !moveReason.visible && !applyButton.enabled"))
                    self.assertGreaterEqual(self.qml(f"{field}.mapToItem(form, 0, 0).y"), 0)
                    self.assertLessEqual(self.qml(f"{field}.mapToItem(form, 0, {field}.height).y"), self.qml("form.availableHeight") + 1)
                    self.view.close()

    def test_no_state_is_wider_than_the_window(self):
        self.addCleanup(QLocale.setDefault, QLocale())
        # A label that cannot wrap only shows up at a realistic system font size.
        self.addCleanup(self.app.setFont, self.app.font())
        font = self.app.font()
        font.setPointSize(16)
        self.app.setFont(font)
        stop = ('state = "a"; stateAfter = "a"; report.errors.push("move would leave an empty system"); '
                'for (var i = 0; i < 6 && !outcome; i++) applyButton.clicked()')
        states = ["", 'pages.text = "4,"', 'row.value = 0', 'gap.checked = true; distance.text = "9."',
                  'pages.text = "4,5"; row.value = 2; move.currentIndex = 1; gap.checked = true',
                  'pages.text = "4,5"; row.value = 2; move.currentIndex = 1; ' + stop + '; backToSettings()']
        for locale in ("en_US", "zh_TW"):
            QLocale.setDefault(QLocale(locale))
            for width, height in ((260, 240), (320, 240), (425, 380), (510, 560)):
                for number, state in enumerate(states):
                    with self.subTest(locale=locale, width=width, state=number):
                        self.open_dialog()
                        self.view.resize(width, height)
                        self.qml(state or "0")
                        QTest.qWait(20)
                        self.assertLessEqual(self.qml("Math.max(...fields.children.filter(function (item) { return item.visible })"
                                                      ".map(function (item) { return item.x + item.width }))"),
                                             self.qml("form.availableWidth") + 1)
                        self.view.close()

    def rows(self, sizes, fixed=True):
        first, rows = 1, []
        for size in sizes:
            rows.append({"first": first, "last": first + size - 1, "single": size == 1,
                         "firstTick": (first - 1) * 480, "lastTick": (first + size - 2) * 480})
            first += size
        return json.dumps({"fixed": fixed, "rows": rows})

    def test_selected_system_names_its_current_measures(self):
        self.open_dialog()
        self.qml(f"layoutRows = {self.rows([4, 4, 1, 4])}")
        self.qml("row.value = 2")
        self.assertEqual(self.qml("systemHelp.text"), "Now measures 5–8 · 4 systems")
        self.assertEqual(self.qml("systemHelp.lineCount"), 1)
        self.view.resize(320, 240)
        QTest.qWait(50)
        self.assertFalse(self.qml("systemHelp.visible"))
        self.click_control("jumpButton")
        QTest.qWait(50)
        self.assertLessEqual(self.qml("gap.mapToItem(form, 0, gap.height).y"), self.qml("form.availableHeight"))
        self.view.resize(510, 560)
        QTest.qWait(50)
        self.qml("move.currentIndex = 2")
        self.assertEqual(self.qml("move.displayText"), "Measure 8 · system 2 → 3")
        self.assertIn("measure 8, the last of system 2, to system 3", self.qml("requestSummary"))
        self.qml("for (var i = 0; i < 6 && !received; i++) applyButton.clicked()")
        # The rebuild checks that it moves the measure named in the summary.
        self.assertEqual(json.loads(self.qml("JSON.stringify(received)")), {"moves": [[2, -1]], "measureTick": 3360})
        self.qml("move.currentIndex = 0; row.value = 9")
        self.assertEqual(self.qml("systemHelp.text"), "The score now has 4 systems.")

    def test_resizing_keeps_a_confirmed_move_but_changing_it_does_not(self):
        self.open_dialog()
        self.qml(f"layoutRows = {self.rows([4, 4, 4, 4])}")
        self.app.clipboard().setText("HarpScore layout v1\nSystem 2\nTake first from next system")
        self.click_control("pasteButton")
        self.qml("confirmMove.checked = true")
        wide = self.qml("requestSummary")
        self.view.resize(360, 560)
        QTest.qWait(50)
        self.assertNotEqual(self.qml("requestSummary"), wide)
        self.assertTrue(self.qml("confirmMove.checked"))
        self.qml("row.value = 1")
        self.assertFalse(self.qml("confirmMove.checked"))

    def test_fixed_rows_refuse_a_move_that_would_empty_a_system(self):
        self.open_dialog()
        self.qml(f"layoutRows = {self.rows([4, 4, 1, 4])}; row.value = 2; move.currentIndex = 1")
        self.assertIn("System 3 has one measure", self.qml("systemHelp.text"))
        self.assertTrue(self.qml("!applyButton.enabled && systemHelp.font.bold"))
        self.qml("row.value = 4; move.currentIndex = 2")
        self.assertIn("The score has 4 systems", self.qml("systemHelp.text"))
        self.qml("row.value = 1")
        self.assertTrue(self.qml("applyButton.enabled"))

    def test_rows_that_may_reflow_never_block_or_name_a_measure(self):
        self.open_dialog()
        self.qml(f"layoutRows = {self.rows([4, 4, 1, 4], False)}; row.value = 2; move.currentIndex = 1")
        self.assertTrue(self.qml("applyButton.enabled"))
        self.assertIn("may reflow", self.qml("systemHelp.text"))
        self.assertNotIn("measure 9", self.qml("requestSummary"))
        self.assertIn("first measure of system 3", self.qml("requestSummary"))
        self.qml("applyButton.clicked()")
        self.assertEqual(json.loads(self.qml("JSON.stringify(received)")), {"moves": [[2, 1]]})

    def test_last_settings_return_after_a_review_and_still_confirm_a_move(self):
        self.open_dialog()
        self.assertFalse(self.qml("lastButton.visible"))
        self.qml('pages.text = "3"; row.value = 2; move.currentIndex = 1; report.warnings.push("Review"); applyButton.clicked()')
        saved = self.qml("saved")
        self.assertEqual(saved, "HarpScore layout v1\nSystems per page 3\nSystem 2\nTake first from next system")
        self.view.close()
        self.open_dialog(saved=saved)
        self.assertTrue(self.qml("lastButton.visible && !pages.text && received === null"))
        self.click_control("lastButton")
        self.assertTrue(self.qml("pages.text === '3' && row.value === 2 && move.currentIndex === 1 && !lastButton.visible"))
        self.assertTrue(self.qml("confirmMove.visible && !confirmMove.checked && !applyButton.enabled && received === null"))
        self.view.close()
        # An edited form is compared first, and a clean rebuild leaves nothing behind.
        self.open_dialog(saved=saved)
        self.qml('pages.text = "5"')
        self.click_control("lastButton")
        self.assertTrue(self.qml("!!pendingSettings && pages.text === '5'"))
        self.view.close()
        self.open_dialog()
        self.qml('saved = "old"; pages.text = "5"; applyButton.clicked()')
        self.assertTrue(self.qml("closed && saved === ''"))

    def test_last_settings_say_what_they_hold(self):
        saved = "HarpScore layout v1\nSystems per page 4,5\nSystem 2\nSend last to next system\nMinimum gap 9.5 sp above staff 3"
        for locale, wide, small in (("en_US", "Systems per page 4,5 · last measure of system 2 → 3 · 9.5 sp above staff 3", "Last: 4,5 + move + gap"),
                                    ("zh_TW", "每頁大行數 4,5 · 第 2 大行末小節 → 第 3 大行 · 第 3 譜表上方 9.5 sp", "上次：4,5 + 移動 + 間距")):
            with self.subTest(locale=locale):
                self.addCleanup(QLocale.setDefault, QLocale())
                QLocale.setDefault(QLocale(locale))
                self.open_dialog(saved=saved)
                self.assertEqual(self.qml("lastSummary.text"), wide)
                self.assertTrue(self.qml("lastSummary.visible && !lastSummary.truncated"))
                self.view.resize(320, 240)
                QTest.qWait(30)
                self.assertEqual(self.qml("lastButton.text"), small)
                self.assertTrue(self.qml("!lastSummary.visible && lastButton.implicitWidth <= lastButton.width && pasteButton.x + pasteButton.width <= form.availableWidth"))
                self.view.close()

    def test_ensemble_counts_the_parts_that_change(self):
        self.open_dialog("HarpScoreEnsemble", 3, piano=(2,))
        # All stand-in parts are named Chromatic or Piano. The piano starts on Keep.
        self.assertEqual(self.qml("summary.text"), "2 of 3 to update")
        self.qml('partModel.setProperty(0, "roleIndex", 0); partModel.setProperty(2, "roleIndex", 0)')
        self.assertEqual(self.qml("summary.text"), "3 parts")
        # Another instrument is a change even where the name stays the same.
        self.qml('partModel.setProperty(1, "name", "DB H."); partModel.setProperty(1, "roleIndex", 3)')
        self.assertEqual(self.qml("summary.text"), "1 of 3 to update")
        self.assertTrue(self.qml("newInstrument(1) && !newInstrument(0)"))
        # Apply also clears a short name, and writes a long name that was blank.
        self.qml('partModel.setProperty(1, "roleIndex", 0); partModel.setProperty(0, "roleIndex", 1); '
                 'partModel.setProperty(0, "name", "C H."); partModel.setProperty(0, "longName", "C H.")')
        self.assertEqual(self.qml("summary.text"), "3 parts")
        self.qml('partModel.setProperty(0, "shortName", "Ch.")')
        self.assertEqual(self.qml("summary.text"), "1 of 3 to update")
        self.qml('partModel.setProperty(0, "shortName", ""); partModel.setProperty(0, "longName", "")')
        self.assertEqual(self.qml("summary.text"), "1 of 3 to update")

    def test_chord_formatting_is_previewed_even_without_a_rename(self):
        self.open_dialog("HarpScoreEnsemble", 1)
        self.qml('partModel.set(0, {roleIndex: 2, name: "Chord", longName: "Chord", '
                 'shortName: "", instrument: "concertina"})')
        self.assertTrue(self.qml("!newInstrument(0) && !renames(0) && changeCount === 1"))
        self.qml('partModel.setProperty(0, "roleIndex", 0)')
        self.assertEqual(self.qml("changeCount"), 0)

    def test_the_confirm_link_never_changes_the_height_of_its_row(self):
        # A row that grew when the link appeared at the end of the form moved
        # that end, hid the link and shrank again without stopping.
        faulthandler.dump_traceback_later(30, exit=True)
        self.addCleanup(faulthandler.cancel_dump_traceback_later)
        self.addCleanup(self.app.setFont, self.app.font())
        # The difference was two pixels, and only at some text sizes.
        for locale, size in [(locale, size) for locale in ("en_US", "zh_TW") for size in (12, 13, 14, 15, 16)]:
            with self.subTest(locale=locale, size=size):
                font = self.app.font()
                font.setPointSize(size)
                self.app.setFont(font)
                self.addCleanup(QLocale.setDefault, QLocale())
                QLocale.setDefault(QLocale(locale))
                self.open_dialog()
                self.view.resize(477, 385)
                self.qml('pages.text = "4,5,6,7,8,9,10,11,12"; pastedMove = true; move.currentIndex = 2')

                def settled(condition):
                    # A resize and the summary below it take several frames.
                    for _ in range(100):
                        if self.qml(condition):
                            return True
                        QTest.qWait(10)
                    return False

                self.assertTrue(settled("root.height === 385 && navigation.visible && form.needsReview && !confirmLink.visible"))
                self.assertTrue(self.qml("confirmLink.implicitHeight <= navigation.height && jumpButton.implicitHeight <= navigation.height"))
                height = self.qml("navigation.height")
                self.assertTrue(settled("form.contentItem.contentY = form.endY, confirmLink.visible"))
                self.assertTrue(self.qml("confirmLink.parent === navigation"))
                self.assertEqual(self.qml("navigation.height"), height)
                self.view.close()

    def test_the_move_beside_a_gap_stays_on_one_line(self):
        for locale in ("en_US", "zh_TW"):
            for width in (260, 320):
                with self.subTest(locale=locale, width=width):
                    self.addCleanup(QLocale.setDefault, QLocale())
                    QLocale.setDefault(QLocale(locale))
                    self.open_dialog()
                    self.view.resize(width, 240)
                    self.qml("row.value = 2; move.currentIndex = 2; gap.checked = true")
                    QTest.qWait(30)
                    self.assertTrue(self.qml("gapHelp.showsMove && gapHelp.lineCount === 1"), self.qml("gapHelp.text"))
                    self.qml("row.value = 0")
                    self.assertFalse(self.qml("gapHelp.showsMove"))
                    self.view.close()

    def test_unsaved_settings_send_the_user_to_copy_instead(self):
        self.open_dialog()
        self.qml('canSave = false; pages.text = "3"; report.warnings.push("Review"); applyButton.clicked()')
        self.assertIn("copy these settings now", self.qml("reuseHelp.text"))
        self.assertNotIn("Load last settings", self.qml("reuseHelp.text"))
        self.assertTrue(self.qml("copyButton.visible"))

    def test_going_back_never_offers_settings_older_than_the_form(self):
        self.open_dialog(saved="HarpScore layout v1\nSystems per page 3")
        self.assertTrue(self.qml("lastButton.visible"))
        self.qml('state = stateAfter = "same"; pages.text = "5"; report.errors.push("Stopped"); applyButton.clicked()')
        self.assertTrue(self.qml("unchanged"))
        self.qml("backToSettings()")
        self.assertTrue(self.qml("pages.text === '5' && !lastButton.visible"))

    def test_last_settings_file_uses_the_real_plugin_functions(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name)
        for module, body in (("MuseScore", """Item {
    signal run()
    property string title
    property string version
    property string description
    property string categoryCode
    property string thumbnailName
    property bool requiresScore
}"""), ("FileIO", """QtObject {
    property string source
    property var text: null
    property bool blocked: false
    property bool broken: false
    function exists() { return text !== null }
    // The host appends a line break to what it reads.
    function read() { if (broken) throw new Error("read"); return text + "\\n" }
    function write(value) { if (broken) throw new Error("write"); if (blocked) return false; text = value; return true }
}""")):
            (root / module).mkdir()
            (root / module / "qmldir").write_text(f"module {module}\n{module} 3.0 {module}.qml\n")
            (root / module / f"{module}.qml").write_text("import QtQuick\n" + body)
        for filename in ("HarpScoreJianpu.qml", "jianpu-core.js"):
            shutil.copy(PLUGIN / filename, root)
        self.view = QQuickView()
        self.addCleanup(self.view.close)
        self.view.engine().addImportPath(str(root))
        self.view.setSource(QUrl.fromLocalFile(str(root / "HarpScoreJianpu.qml")))
        self.assertIsNotNone(self.view.rootObject(), self.view.errors())
        self.assertEqual(self.qml("localPath('file:///C:/My%20Plugins/last-layout.txt', true)"),
                         "C:/My Plugins/last-layout.txt")
        self.assertEqual(self.qml("localPath('file:///My%20Plugins/last-layout.txt', false)"),
                         "/My Plugins/last-layout.txt")
        self.assertEqual(self.qml("localPath('file://server/share/My%20Plugins/last-layout.txt', true)"),
                         "//server/share/My Plugins/last-layout.txt")
        self.assertTrue(self.qml("requestFile.source.endsWith('/last-layout.txt')"))
        self.assertEqual(self.qml("savedRequest()"), "")
        self.assertTrue(self.qml("saveRequest('HarpScore layout v1\\nSystem 2')"))
        self.assertEqual(self.qml("savedRequest()"), "HarpScore layout v1\nSystem 2")
        self.assertFalse(self.qml("requestFile.blocked = true, saveRequest('new')"))
        self.assertEqual(self.qml("savedRequest()"), "HarpScore layout v1\nSystem 2")
        self.assertFalse(self.qml("requestFile.broken = true, saveRequest('new')"))
        self.assertEqual(self.qml("savedRequest()"), "")

    def test_last_settings_that_do_not_fit_or_parse_are_not_offered(self):
        for saved in ("", "nonsense", "HarpScore layout v1\nSystem 99\nTake first from next system",
                      "HarpScore layout v1\nSystem 1\nMinimum gap 9 sp above staff 40"):
            with self.subTest(saved=saved):
                self.open_dialog(saved=saved)
                self.assertFalse(self.qml("lastButton.visible"))
                self.view.close()

    def test_no_harmonica_part_never_suggests_undo(self):
        self.open_dialog()
        self.qml('pages.text = "4"; report.staves = []; '
                 'report.warnings.push("no harmonica parts found; set instruments first (HarpScore Ensemble)"); applyButton.clicked()')
        self.assertTrue(self.qml("nothingApplied && !undoStep.visible && !backButton.visible"))
        self.assertIn("not changed", self.qml("scoreStatus.text"))
        self.assertEqual(self.qml("closeButton.text"), "Close")

    def test_a_second_stop_does_not_claim_the_new_settings_were_copied(self):
        self.open_dialog()
        stop = 'state = "a"; stateAfter = "a"; report.errors.push("Failed"); applyButton.clicked()'
        self.qml(f'pages.text = "4"; {stop}')
        self.click_control("copyButton")
        self.assertEqual(self.qml("copyButton.text"), "Settings copied")
        self.click_control("backButton")
        self.qml(f'pages.text = "5"; {stop}')
        self.assertTrue(self.qml("unchanged && copyButton.text === 'Copy settings' && results.contentItem.contentY === 0"))
        self.click_control("copyButton")
        self.assertEqual(self.app.clipboard().text(), "HarpScore layout v1\nSystems per page 5")

    def test_applied_layout_with_warnings_never_offers_to_repeat(self):
        self.open_dialog()
        self.qml('move.currentIndex = 1; state = "a"; stateAfter = "a"; report.warnings.push("Review"); applyButton.clicked()')
        self.assertTrue(self.qml("!backButton.visible && !unchanged && closeButton.activeFocus"))

    def test_staff_list_offers_only_eligible_staves_with_literal_names(self):
        self.open_dialog(count=4, piano=(3,))
        self.qml('staffNames = ["", "", "<b>C H. 2</b>", "Piano", "Chord"]; gap.checked = true')
        self.assertEqual(json.loads(self.qml("JSON.stringify(staff.model)")), [2, 4])
        self.assertEqual(self.qml("staff.displayText"), "2 · <b>C H. 2</b>")
        self.qml("staff.forceActiveFocus()")
        QTest.keyClick(self.view, Qt.Key_Down)
        self.assertTrue(self.qml("staff.value === 4 && staff.displayText === '4 · Chord' && validStaff"))

    def test_layout_settles_after_edits_and_resizes_that_once_froze_the_window(self):
        # These sequences made the rows around the form show and hide without end,
        # which blocks the host. Python cannot interrupt that, so stop the process.
        faulthandler.dump_traceback_later(30, exit=True)
        self.addCleanup(faulthandler.cancel_dump_traceback_later)
        self.addCleanup(QLocale.setDefault, QLocale())
        gap = 'row.value = 2; gap.checked = true; staff.value = 3; distance.text = "9.5"; pages.text = "4,5"'
        for locale in ("en_US", "zh_TW"):
            QLocale.setDefault(QLocale(locale))
            for steps in ([(510, 560), "move.forceActiveFocus(); move.currentIndex = 1", gap],
                          [(272, 430), 'pages.text = "4,5,6,7,8,9,10,11,12"', "distance.forceActiveFocus()", "row.value = 7", (431, 568)],
                          [(575, 541), 'pages.text = "4"; distance.text = "9."; pages.text = ""', "move.currentIndex = 2",
                           (273, 531), "row.value = 0", 'distance.text = "9."', "row.value = 1"]):
                self.open_dialog()
                for step in steps:
                    self.view.resize(*step) if isinstance(step, tuple) else self.qml(step)
                    QTest.qWait(10)
                self.assertTrue(self.qml("form.visible && received === null"))
                self.view.close()

    def test_multiple_page_count_warnings_skip_a_short_final_page(self):
        self.open_dialog()
        self.qml('pages.text = "2,3"; report.pageStarts = [[1], [2,3,4], [5,6,7,8], [9,10], [11]]; '
                 'report.warnings = ["MuseScore wrapped additional systems; check pageStarts", '
                 '"systems per page limited by available height or existing breaks; check pageStarts"]; '
                 'applyButton.clicked()')
        self.assertIn("Page 1 has 1 system instead of 2", self.qml("outcome"))
        self.assertTrue(self.qml("outcome.endsWith('Also check pages 3, 4.')"))
        self.assertIn("wrapped extra systems", self.qml("otherWarnings[0]"))

    def test_focused_confirmation_does_not_skip_long_pasted_page_list(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page " + "4," * 200 +
                                     "5\nSystem 2\nTake first from next system")
        self.click_control("pasteButton")
        QTest.qWait(30)
        self.assertTrue(self.qml("confirmMove.activeFocus && !applyButton.enabled"))
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("confirmMove.checked && form.needsReview && applyButton.activeFocus"))
        self.assertEqual(self.qml("intent.mapToItem(form, 0, 0).y"), 0)
        self.click_control("applyButton")
        self.assertTrue(self.qml("received === null"))

    def test_replace_uses_only_the_reviewed_snapshot_and_clears_omitted_fields(self):
        self.open_dialog()
        self.qml('row.value = 2; move.currentIndex = 1; gap.checked = true; staff.value = 4; distance.text = "11"')
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 3,5")
        self.click_control("pasteButton")
        self.assertTrue(self.qml("pendingSettings && cancelButton.activeFocus && !applyButton.enabled"))
        self.assertTrue(self.qml("newPages.visible && !copiedSummary.visible"))
        self.assertEqual(self.qml("newPages.text"), "Systems per page · 3,5")
        self.assertEqual(self.qml("newGap.text"), "No staff gap set")
        self.assertEqual(self.qml("newMove.text"), "No move")
        self.assertTrue(self.qml("gap.checked && staff.value === 4 && received === null"))
        self.app.clipboard().setText("HarpScore layout v1\nSystem 3\nTake first from next system")
        self.click_control("replaceButton")
        self.assertTrue(self.qml("form.visible && !pendingSettings && pages.text === '3,5' && row.value === 1"))
        self.assertTrue(self.qml("move.currentIndex === 0 && !gap.checked && staff.value === 2 && distance.text === '9'"))
        self.assertTrue(self.qml("!pastedMove && !confirmMove.checked && received === null"))

    def test_cancel_or_bad_clipboard_preserves_edits_and_never_echoes_untrusted_text(self):
        self.open_dialog(piano=(3,))
        self.qml('pages.text = "4,5"; row.value = 2; move.currentIndex = 2; gap.checked = true; staff.value = 4')
        before = self.qml("requestSummary")
        for bad in ("unrelated content", "HarpScore layout v1\nSystem 3\nMinimum gap 10 sp above staff 3",
                    "HarpScore layout v1\nSystem 7\nSend last to next system"):
            self.app.clipboard().setText(bad)
            self.click_control("pasteButton")
            self.assertTrue(self.qml("status.visible && !!pasteError && !pendingSettings && received === null"))
            self.assertNotIn(bad, self.qml("status.text"))
            self.assertEqual(self.qml("requestSummary"), before)
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 3")
        self.click_control("pasteButton")
        self.click_control("cancelButton")
        self.assertEqual(self.qml("requestSummary"), before)
        self.assertTrue(self.qml("pasteButton.activeFocus && !pendingSettings && !pasteError && received === null"))

    def test_replace_same_move_requires_new_confirmation_and_drops_previous_page_request(self):
        self.open_dialog()
        move = "System 2\nTake first from next system"
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 4,5\n" + move)
        self.click_control("pasteButton")
        self.click_control("confirmMove")
        self.assertTrue(self.qml("confirmMove.checked && applyButton.enabled"))
        self.click_control("pasteButton")
        QTest.keyClick(self.view, Qt.Key_Escape)
        self.assertTrue(self.qml("confirmMove.checked && pages.text === '4,5' && received === null"))
        for data in ("Systems per page 4,5\n" + move, move):
            self.app.clipboard().setText("HarpScore layout v1\n" + data)
            self.click_control("pasteButton")
            self.click_control("replaceButton")
            self.assertTrue(self.qml("confirmMove.activeFocus && !confirmMove.checked && received === null"))
            self.assertFalse(self.qml("applyButton.enabled"))
            self.click_control("confirmMove")
        self.assertEqual(self.qml("pages.text"), "")

    def test_narrow_keyboard_replace_and_copy_at_requested_layout(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('pages.text = "4"')
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 5")
        self.click_control("pasteButton")
        self.assertTrue(self.qml("cancelButton.activeFocus"))
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("replaceButton.activeFocus"))
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("pages.text === '5' && received === null && !pendingSettings"))
        self.app.clipboard().setText("Keep until requested")
        self.qml('report.errors.push("Failed"); form.contentItem.contentY = form.endY')
        self.click_control("applyButton")
        self.assertTrue(self.qml("scoreStatus.visible && closeButton.activeFocus"))
        self.assertEqual(self.qml("scoreStatus.text"), "The score may have changed.")
        for width in [320, 260]:
            self.view.resize(width, 240)
            QTest.qWait(30)
            self.qml("results.contentItem.contentY = 0")
            QTest.keyClick(self.view, Qt.Key_Backtab)
            self.assertTrue(self.qml("copyButton.activeFocus"))
            self.assertGreaterEqual(self.qml("requestedHeader.mapToItem(results, 0, 0).y"), 0)
            self.assertLessEqual(self.qml("settings.mapToItem(results, 0, settings.height).y"),
                                 self.qml("results.availableHeight"))
            for name in ("copyButton", "closeButton"):
                self.assertGreaterEqual(self.qml(f"{name}.mapToItem(root, 0, 0).x"), 0)
                self.assertLessEqual(self.qml(f"{name}.mapToItem(root, {name}.width, 0).x"), width)
                self.assertLessEqual(self.qml(f"{name}.mapToItem(root, 0, {name}.height).y"), 240)
            QTest.keyClick(self.view, Qt.Key_Tab)
            self.assertTrue(self.qml("closeButton.activeFocus"))
        self.assertEqual(self.app.clipboard().text(), "Keep until requested")
        QTest.keyClick(self.view, Qt.Key_Backtab)
        self.assertTrue(self.qml("copyButton.activeFocus"))
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertEqual(self.app.clipboard().text(), "HarpScore layout v1\nSystems per page 5")
        self.assertTrue(self.qml("copyButton.text === 'Settings copied' && !closed && !applyButton.enabled"))

    def test_close_after_failure_leaves_clipboard_untouched(self):
        self.open_dialog()
        self.app.clipboard().setText("Keep this")
        self.qml('pages.text = "3"; report.errors.push("Failed"); applyButton.clicked()')
        self.assertTrue(self.qml("closeButton.activeFocus"))
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("closed"))
        self.assertEqual(self.app.clipboard().text(), "Keep this")

    def test_replaced_long_page_list_still_requires_review_after_move_confirmation(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('pages.text = "2"')
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page " + "4," * 200 +
                                     "5\nSystem 2\nTake first from next system")
        self.click_control("pasteButton")
        QTest.qWait(30)
        self.assertTrue(self.qml("reviewPasteButton.visible && !replaceButton.enabled"))
        for _ in range(12):
            if not self.qml("replacement.needsReview"):
                break
            before = self.qml("replacement.contentItem.contentY")
            self.click_control("reviewPasteButton")
            self.assertTrue(self.qml("pages.text === '2' && received === null && !!pendingSettings"))
            delta = self.qml("replacement.contentItem.contentY") - before
            self.assertGreater(delta, 0)
            self.assertLess(delta, self.qml("replacement.availableHeight"))
        self.assertTrue(self.qml("replaceButton.enabled && cancelButton.activeFocus"))
        self.assertLessEqual(self.qml("copiedSummary.mapToItem(replacement, 0, copiedSummary.height).y"),
                             self.qml("replacement.availableHeight"))
        self.click_control("replaceButton")
        QTest.qWait(30)
        self.assertTrue(self.qml("confirmMove.activeFocus && !confirmMove.checked && !applyButton.enabled"))
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("confirmMove.checked && form.needsReview && applyButton.activeFocus"))
        self.click_control("applyButton")
        self.assertTrue(self.qml("received === null"))

    def test_replace_incomplete_pages_still_shows_the_move_and_gap_it_will_clear(self):
        self.open_dialog()
        self.qml('pages.text = "4,"; move.currentIndex = 1; row.value = 2; '
                 'gap.checked = true; staff.value = 3; distance.text = "11"')
        self.assertEqual(self.qml("requestSummary"), "")
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 5")
        self.click_control("pasteButton")
        self.assertTrue(self.qml("currentPages.visible && currentMove.visible && currentGap.visible"))
        self.assertIn("4, (incomplete)", self.qml("currentPages.text"))
        self.assertIn("system 3 into system 2", self.qml("currentMove.text"))
        self.assertIn("gap ≥ 11 sp\nabove staff 3", self.qml("currentGap.text"))
        self.assertIn("measure move and staff gap", self.qml("removalNotice.text"))
        self.assertIn("selected system to 1", self.qml("removalNotice.text"))
        self.assertEqual(self.qml("newPages.text"), "Systems per page · 5")
        self.click_control("cancelButton")
        self.assertTrue(self.qml("pages.text === '4,' && row.value === 2 && move.currentIndex === 1"))
        self.assertTrue(self.qml("gap.checked && distance.text === '11' && received === null"))

    def test_count_draft_uses_the_same_valid_prefix_in_both_replacement_views(self):
        self.open_dialog()
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 5")
        for draft, note in [("4,", "incomplete"), ("4, 2 ,", "incomplete"), ("0,", "invalid"),
                            ("4,,", "invalid"), ("4,0,", "invalid"), (",", "invalid")]:
            with self.subTest(draft=draft):
                self.view.resize(510, 560)
                self.qml(f'pages.forceActiveFocus(); pages.text = "{draft}"')
                self.assertEqual(self.qml("addingCount"), note == "incomplete")
                self.assertIn("Only fills the form", self.qml("pasteButton.Accessible.description"))
                self.assertIn("Asks before replacing", self.qml("pasteButton.Accessible.description"))
                self.click_control("pasteButton")
                expected = f"Systems per page · {draft} ({note})"
                self.assertEqual(self.qml("currentPages.text"), f"Systems per page\n{draft} ({note})")
                self.assertTrue(self.qml("replacement.sideBySide && !copiedHeading.visible && newPages.visible"))
                self.assertEqual(self.qml("newPages.text"), "Systems per page · 5")
                self.view.resize(320, 240)
                QTest.qWait(30)
                self.assertEqual(self.qml("currentPages.text"), expected)
                self.assertEqual(self.qml("copiedHeading.text"), "Current → New · Form only")
                self.assertEqual(self.qml("copiedSummary.Accessible.name"), f"Systems per page\n{draft} ({note}) → 5")
                color = self.qml("currentPages.color.toString()")
                self.assertEqual(self.qml("copiedSummary.text"),
                                 f'Systems per page<br><font color="{color}">{draft} ({note})</font> → 5')
                self.assertNotIn("<font", self.qml("replaceButton.Accessible.description"))
                self.assertIn("Current → New", self.qml("replaceButton.Accessible.description"))
                self.click_control("cancelButton")
                self.assertEqual(self.qml("pages.text"), draft)
                self.assertTrue(self.qml("!applyButton.enabled && received === null"))

    def test_replacement_count_color_keeps_staff_names_literal(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('pages.text = "4,"; staffNames = ["", "", "<b>A & B</b>"]')
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 5\nSystem 2\nMinimum gap 9 sp above staff 2")
        self.click_control("pasteButton")
        self.assertIn("&lt;b&gt;A &amp; B&lt;/b&gt;", self.qml("copiedSummary.text"))
        self.assertIn("staff 2 (<b>A & B</b>)", self.qml("copiedSummary.Accessible.name"))
        self.assertIn("staff 2 (<b>A & B</b>)", self.qml("replaceButton.Accessible.description"))
        self.assertTrue(self.qml("cancelButton.activeFocus && received === null"))

    def test_wide_replacement_pairs_each_value_and_does_not_rewrite_the_draft(self):
        self.open_dialog()
        self.qml('pages.text = "4, 5"; row.value = 2; move.currentIndex = 1; '
                 'staffNames = ["", "", "<b>A & B</b>"]')
        self.assertIn("Systems per page · 4,5", self.qml("requestSummary"))
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 3,5\nSystem 1\nMinimum gap 9 sp above staff 2")
        self.click_control("pasteButton")
        QTest.qWait(50)
        self.assertTrue(self.qml("replacement.sideBySide && !copiedSummary.visible && cancelButton.activeFocus"))
        for field in ("Pages", "Target", "Move", "Gap"):
            old, new = "current" + field, "new" + field
            self.assertTrue(self.qml(f"{old}.visible && {new}.visible"))
            self.assertLess(self.qml(f"{old}.x + {old}.width"), self.qml(f"{new}.x"))
            self.assertLessEqual(abs(self.qml(f"{old}.y + {old}.height / 2 - {new}.y - {new}.height / 2")), 1)
        self.assertIn("4,5", self.qml("currentPages.text"))
        self.assertIn("3,5", self.qml("newPages.text"))
        self.assertEqual(self.qml("currentTarget.text"), "Selected system · 2")
        self.assertEqual(self.qml("newTarget.text"), "Selected system · 1")
        self.assertIn("staff 2 (<b>A & B</b>)", self.qml("newGap.text"))
        self.assertIn("measure move", self.qml("removalNotice.text"))
        self.assertTrue(self.qml("newGap.textFormat === currentGap.textFormat && !applyButton.enabled"))
        self.click_control("cancelButton")
        self.assertTrue(self.qml("pages.text === '4, 5' && row.value === 2 && move.currentIndex === 1 && received === null"))

    def test_long_wide_replacement_preserves_keyboard_review_on_resize(self):
        self.open_dialog()
        self.qml('pages.text = "2"; gap.checked = true')
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page " + "4," * 250 + "5")
        self.click_control("pasteButton")
        for width in (425, 320, 510):
            self.view.resize(width, 360)
            QTest.qWait(50)
            self.assertEqual(self.qml("replacement.sideBySide"), width >= 425)
            self.assertTrue(self.qml("reviewPasteButton.visible && !replaceButton.enabled && received === null"))
        self.qml("reviewPasteButton.forceActiveFocus()")
        for _ in range(20):
            if not self.qml("replacement.needsReview"):
                break
            previous = self.qml("replacement.contentItem.contentY")
            QTest.keyClick(self.view, Qt.Key_Space)
            delta = self.qml("replacement.contentItem.contentY") - previous
            self.assertGreater(delta, 0)
            self.assertLess(delta, self.qml("replacement.availableHeight"))
        self.assertTrue(self.qml("cancelButton.activeFocus && replaceButton.enabled && received === null"))
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("!pendingSettings && pages.text === '2' && gap.checked && received === null"))

    def test_replace_flags_invalid_target_and_gap_without_inventing_a_system(self):
        self.open_dialog(piano=(3,))
        self.qml('pages.text = "4,5"; move.currentIndex = 2; row.value = 0; '
                 'gap.checked = true; staff.value = 3; distance.text = "0"')
        self.app.clipboard().setText("HarpScore layout v1\nSystem 2\nTake first from next system")
        self.click_control("pasteButton")
        self.assertIn("system number", self.qml("currentTarget.text"))
        self.assertIn("Send last", self.qml("currentMove.text"))
        self.assertNotIn("system 0", self.qml("currentMove.text"))
        self.assertIn("invalid gap", self.qml("currentGap.text"))
        self.assertIn("ineligible staff", self.qml("currentGap.text"))
        self.assertIn("page counts and staff gap", self.qml("removalNotice.text"))

    def test_moves_and_gaps_link_scrolls_to_target_and_keeps_the_move_direction(self):
        self.open_dialog()
        self.view.resize(320, 240)
        QTest.qWait(30)
        self.assertTrue(self.qml("jumpButton.visible"))
        self.click_control("jumpButton")
        self.assertTrue(self.qml("row.activeFocus && jumpButton.returning"))
        self.assertGreaterEqual(self.qml("row.mapToItem(form, 0, 0).y"), 0)
        self.assertLessEqual(self.qml("gap.mapToItem(form, 0, gap.height).y"), self.qml("form.availableHeight"))
        self.click_control("gap")
        self.assertTrue(self.qml("gap.checked"))
        self.qml("move.currentIndex = 1; row.value = 2")
        self.assertIn("3 → 2", self.qml("move.displayText"))
        self.qml("move.currentIndex = 2; row.value = 3")
        self.assertIn("3 → 4", self.qml("move.displayText"))
        self.assertTrue(self.qml("received === null"))

    def test_move_options_follow_the_target_without_resetting_the_selection(self):
        self.open_dialog()
        self.qml("row.value = 2")
        self.click_control("move")
        QTest.qWait(50)
        self.assertTrue(self.qml("move.popup.opened"))
        self.assertEqual(self.qml("move.delegateModel.items.count"), 3)
        self.assertIn("system 3 → 2", self.qml("move.popup.contentItem.itemAtIndex(1).text"))
        self.assertIn("system 2 → 3", self.qml("move.popup.contentItem.itemAtIndex(2).text"))
        QTest.keyClick(self.view, Qt.Key_Down)
        QTest.keyClick(self.view, Qt.Key_Return)
        self.assertTrue(self.qml("move.currentIndex === 1 && received === null"))
        self.qml("row.value = 3")
        self.assertEqual(self.qml("move.displayText"), "Take first · system 4 → 3")
        self.assertIn("first measure of system 4 into system 3", self.qml("move.Accessible.description"))
        self.assertTrue(self.qml("move.currentIndex === 1 && received === null"))

    def test_narrow_move_options_fit_and_gap_stays_in_view(self):
        self.open_dialog()
        self.view.resize(260, 240)
        self.qml("row.value = 2")
        self.click_control("jumpButton")
        self.click_control("move")
        QTest.qWait(50)
        self.assertTrue(self.qml("move.popup.opened"))
        for index, direction in ((1, "3 → 2"), (2, "2 → 3")):
            self.assertIn(direction, self.qml(f"move.option({index})"))
            self.assertLessEqual(self.qml(f"moveMetrics.advanceWidth(move.option({index}))"),
                                 self.qml("move.availableWidth"))
        QTest.keyClick(self.view, Qt.Key_Down)
        QTest.keyClick(self.view, Qt.Key_Return)
        QTest.keyClick(self.view, Qt.Key_Tab)
        QTest.keyClick(self.view, Qt.Key_Space)
        QTest.qWait(50)
        self.assertTrue(self.qml("gap.checked && move.currentIndex === 1 && received === null"))
        self.assertTrue(self.qml("editHint.visible && editCount === 2 && editHint.implicitWidth <= editHint.room"))
        self.assertEqual(self.qml("editHint.text"), "2 edits")
        self.assertGreaterEqual(self.qml("gap.mapToItem(form, 0, 0).y"), 0)
        self.assertLessEqual(self.qml("distance.mapToItem(form, 0, distance.height).y"), self.qml("form.availableHeight"))

    def test_gap_expansion_reveals_the_staff_and_keeps_draft_values_when_collapsed(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.click_control("jumpButton")
        self.assertFalse(self.qml("gapFields.visible || staff.visible || distance.visible"))
        self.click_control("gap")
        QTest.qWait(50)
        self.assertTrue(self.qml("gap.activeFocus && gap.checked && staff.visible && distance.visible"))
        self.assertGreaterEqual(self.qml("gap.mapToItem(form, 0, 0).y"), 0)
        self.assertLessEqual(self.qml("distance.mapToItem(form, 0, distance.height).y"), self.qml("form.availableHeight"))
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("staff.activeFocus"))
        QTest.keyClick(self.view, Qt.Key_Down)
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("distance.activeFocus"))
        self.qml('distance.text = "11"; gap.forceActiveFocus()')
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("!gapFields.visible && !applyButton.enabled && !requestSummary"))
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("gapFields.visible && staff.value === 3 && distance.text === '11'"))
        self.assertTrue(self.qml("received === null"))

    def test_small_draft_requires_review_of_copied_value_and_removals(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('pages.text = "4,"; move.currentIndex = 1; row.value = 2; '
                 'gap.checked = true; staff.value = 3; distance.text = "11"')
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 5")
        self.click_control("pasteButton")
        QTest.qWait(30)
        self.assertTrue(self.qml("cancelButton.activeFocus && reviewPasteButton.visible && !replaceButton.enabled"))
        self.qml("replaceButton.clicked()")
        self.assertTrue(self.qml("pendingSettings && pages.text === '4,' && gap.checked && received === null"))
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("reviewPasteButton.activeFocus"))
        for _ in range(5):
            if not self.qml("replacement.needsReview"):
                break
            QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("cancelButton.activeFocus && replaceButton.enabled && !!pendingSettings"))
        self.assertGreaterEqual(self.qml("copiedHeading.mapToItem(replacement, 0, 0).y"), 0)
        self.assertEqual(self.qml("copiedHeading.text"), "Current → New · Form only")
        self.assertLessEqual(self.qml("copiedHeading.implicitWidth"), self.qml("replacement.availableWidth"))
        self.assertIn("4, (incomplete) → 5", self.qml("copiedSummary.Accessible.name"))
        self.assertEqual(self.qml("replaceButton.text"), "Replace in form")
        self.assertLessEqual(self.qml("replaceButton.implicitWidth"), self.qml("replaceButton.width"))
        self.assertGreaterEqual(self.qml("cancelButton.mapToItem(root, 0, 0).x"), 0)
        self.assertEqual(self.qml("removalNotice.text"),
                         "Clears move of first measure\nfrom system 3 to 2.\nClears gap 11 sp, staff 3.\nSelected system 2 → 1.")
        self.assertEqual(self.qml("removalNotice.lineCount"), 4)
        self.assertIn(self.qml("removalNotice.text"), self.qml("replaceButton.Accessible.description"))
        self.assertGreaterEqual(self.qml("copiedSummary.mapToItem(replacement, 0, 0).y"), 0)
        self.assertLessEqual(self.qml("removalNotice.mapToItem(replacement, 0, removalNotice.height).y"),
                             self.qml("replacement.availableHeight"))
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("replaceButton.activeFocus && !!pendingSettings && received === null"))
        self.qml("replacement.contentItem.contentY = 0")
        QTest.qWait(30)
        self.assertTrue(self.qml("!replaceButton.enabled && cancelButton.activeFocus"))
        QTest.keyClick(self.view, Qt.Key_Escape)
        self.assertTrue(self.qml("!pendingSettings && gap.checked && pages.text === '4,' && received === null"))

    def test_narrow_removal_details_only_repeat_usable_values(self):
        self.open_dialog(piano=(3,))
        self.view.resize(320, 240)
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 5")
        for change in ("", 'distance.text = "0"', 'distance.text = "12.3456789"', "staff.value = 3",
                       "gap.checked = false", "row.value = 0"):
            with self.subTest(change=change):
                self.qml('move.currentIndex = 2; row.value = 3; gap.checked = true; staff.value = 4; '
                         'distance.text = "9.5"; ' + change)
                self.click_control("pasteButton")
                self.assertTrue(self.qml("currentMove.visible && currentGap.visible && received === null"))
                if change:
                    self.assertIn("Clears the measure move and staff gap.", self.qml("removalNotice.text"))
                else:
                    self.assertIn("Clears move of last measure\nfrom system 3 to 4.", self.qml("removalNotice.text"))
                    self.assertIn("Clears gap 9.5 sp, staff 4.", self.qml("removalNotice.text"))
                self.click_control("cancelButton")

    def test_finishing_replacement_review_never_arms_replace_on_space(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('pages.text = "4,"; move.currentIndex = 1; gap.checked = true')
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 5")
        for manual in (False, True):
            with self.subTest(manual=manual):
                self.click_control("pasteButton")
                QTest.qWait(30)
                QTest.keyClick(self.view, Qt.Key_Tab)
                self.assertTrue(self.qml("reviewPasteButton.activeFocus && !replaceButton.enabled"))
                if manual:
                    self.qml("replacement.contentItem.contentY = replacement.endY")
                else:
                    for _ in range(5):
                        if not self.qml("replacement.needsReview"):
                            break
                        QTest.keyClick(self.view, Qt.Key_Space)
                QTest.qWait(30)
                self.assertTrue(self.qml("cancelButton.activeFocus && replaceButton.enabled && !!pendingSettings"))
                QTest.keyClick(self.view, Qt.Key_Space)
                self.assertTrue(self.qml("!pendingSettings && pages.text === '4,' && move.currentIndex === 1"))
                self.assertTrue(self.qml("gap.checked && received === null"))

    def test_compact_return_link_restores_page_focus_without_submitting(self):
        self.open_dialog()
        for width in (260, 320):
            self.view.resize(width, 240)
            QTest.qWait(60)
            self.assertTrue(self.qml("emptyHint.visible && !editHint.visible && !applyButton.enabled"))
            self.assertGreaterEqual(self.qml("emptyHint.x"), self.qml("jumpButton.x + jumpButton.implicitWidth"))
            self.assertEqual(self.qml("applyButton.text"), "Review changes")
        self.assertGreaterEqual(self.qml("targetRow.y"), self.qml("form.availableHeight"))
        self.click_control("jumpButton")
        self.assertEqual(self.qml("jumpButton.text"), "↑ Systems per page")
        self.qml("row.value = 2")
        self.click_control("jumpButton")
        self.assertTrue(self.qml("pages.activeFocus && form.contentItem.contentY === 0 && !jumpButton.returning"))
        self.assertTrue(self.qml("row.value === 2 && !applyButton.enabled && received === null"))
        QTest.keyClick(self.view, Qt.Key_4)
        self.assertTrue(self.qml("editHint.visible && editHint.text === '1 edit' && applyButton.enabled && applyButton.text === 'Review changes'"))
        self.click_control("applyButton")
        self.assertTrue(self.qml("applyButton.text === 'Apply and rebuild' && received === null"))

    def test_compact_invalid_count_keeps_review_label_when_preview_stops_scrolling(self):
        self.open_dialog()
        self.view.resize(389, 340)
        QTest.qWait(50)
        QTest.keyClick(self.view, Qt.Key_4)
        QTest.qWait(50)
        self.assertTrue(self.qml("applyButton.enabled && form.needsReview"))
        self.assertEqual(self.qml("applyButton.text"), "Review changes")
        QTest.keyClick(self.view, Qt.Key_Comma)
        QTest.qWait(50)
        # Larger system fonts can keep the fields scrollable at 389 × 340.
        if self.qml("jumpButton.visible"):
            self.view.resize(389, 340 + int(self.qml("form.endY")) + 20)
            QTest.qWait(50)
        self.assertTrue(self.qml("!jumpButton.visible && !preview.visible && !applyButton.enabled"))
        self.assertEqual(self.qml("applyButton.text"), "Review changes")
        QTest.keyClick(self.view, Qt.Key_5)
        self.view.resize(389, 340)
        QTest.qWait(50)
        self.assertTrue(self.qml("applyButton.enabled && form.needsReview && received === null"))
        self.assertEqual(self.qml("applyButton.text"), "Review changes")

    def test_invalid_count_preserves_review_until_corrected_across_window_sizes(self):
        self.open_dialog()
        for width, height, action in [(425, 380, "Apply and rebuild"), (440, 380, "Apply and rebuild"),
                                      (510, 560, "Apply and rebuild")]:
            with self.subTest(width=width, height=height):
                self.view.resize(width, height)
                self.qml('pages.text = ""; pages.forceActiveFocus()')
                QTest.keyClick(self.view, Qt.Key_4)
                QTest.qWait(50)
                self.assertTrue(self.qml("applyButton.enabled && !jumpButton.visible"))
                self.assertEqual(self.qml("applyButton.text"), action)
                QTest.keyClick(self.view, Qt.Key_Comma)
                QTest.qWait(50)
                self.assertTrue(self.qml("!applyButton.enabled && !preview.visible && !jumpButton.visible"))
                self.assertEqual(self.qml("applyButton.text"), action)
                QTest.keyClick(self.view, Qt.Key_5)
                QTest.qWait(50)
                self.assertTrue(self.qml("applyButton.enabled && pages.text === '4,5' && received === null"))
                self.assertEqual(self.qml("applyButton.text"), action)

    def test_count_edits_keep_fields_aligned_and_review_reveals_the_summary(self):
        self.open_dialog()
        self.view.resize(425, 340)
        QTest.qWait(50)
        geometry = None
        system_state = self.qml("JSON.stringify([move.displayText, gap.text, pasteButton.text])")
        for key in (Qt.Key_4, Qt.Key_Comma, Qt.Key_5):
            QTest.keyClick(self.view, key)
            QTest.qWait(50)
            positions = self.qml("""JSON.stringify([pages, pageHelp, row, move, gap, staff, distance, gapHelp]
                .map(function (item) {
                    var p = item.mapToItem(form, 0, 0);
                    return [p.x, p.y, item.width, item.height];
                }))""")
            if geometry is None:
                geometry = positions
            self.assertEqual(positions, geometry)
            self.assertEqual(self.qml("JSON.stringify([move.displayText, gap.text, pasteButton.text])"),
                             system_state)
            self.assertTrue(self.qml("form.contentItem.contentY === 0"))
            if key == Qt.Key_Comma:
                self.assertTrue(self.qml("!preview.visible && !applyButton.enabled && addingCount"))
            else:
                self.assertTrue(self.qml("preview.visible && form.needsReview && applyButton.enabled"))
                self.assertTrue(self.qml("preview.y >= form.availableHeight || preview.y + intent.y <= form.availableHeight"))
        self.click_control("applyButton")
        self.assertTrue(self.qml("!form.needsReview && received === null"))
        self.assertGreaterEqual(self.qml("preview.mapToItem(form, 0, 0).y"), 0)
        self.assertLessEqual(self.qml("intent.mapToItem(form, 0, intent.height).y"), self.qml("form.availableHeight"))
        self.assertEqual(self.qml("intent.text"), "Systems per page · 4,5")

    def test_narrow_gap_keeps_staff_number_and_full_accessible_target(self):
        self.open_dialog(count=12)
        self.view.resize(320, 240)
        self.qml("gap.checked = true; row.value = 3; staff.value = 12")
        QTest.qWait(50)
        self.assertEqual(self.qml("gap.text"), "System 3 · above staff 12")
        self.assertEqual(self.qml("staff.displayText"), "12 · Chromatic")
        self.assertEqual(self.qml("staff.Accessible.description"), "staff 12 (Chromatic)")
        self.assertLessEqual(self.qml("gap.implicitWidth"), self.qml("gap.width"))
        self.assertEqual(self.qml("gap.Accessible.name"), "System 3 · gap above staff 12 (Chromatic)")
        self.assertIn("System 3 · at least 9 sp above staff 12 (Chromatic)", self.qml("requestSummary"))
        self.view.resize(260, 240)
        self.qml('staffNames = staffNames.map(function (name) { return name.repeat(8); })')
        QTest.qWait(50)
        self.assertTrue(self.qml("gap.text.includes('3') && gap.text.endsWith('staff 12') && staff.displayText.startsWith('12 · ')"))
        self.assertGreater(self.qml("staff.width"), 60)
        self.assertLessEqual(self.qml("gap.implicitWidth"), self.qml("gap.width"))
        self.assertLessEqual(self.qml("distance.mapToItem(gapFields, distance.width, 0).x"), self.qml("gapFields.width"))

    def test_correcting_count_after_resize_restores_the_visible_preview_action(self):
        self.open_dialog()
        self.view.resize(425, 340)
        self.qml('pages.text = "4"')
        QTest.qWait(50)
        self.assertTrue(self.qml("form.needsReview && applyButton.enabled"))
        self.qml('pages.text = "4,"')
        self.view.resize(640, 720)
        QTest.qWait(50)
        self.assertTrue(self.qml("!applyButton.enabled && applyButton.text === 'Review changes'"))
        self.qml('pages.text = "4,5"')
        QTest.qWait(50)
        self.assertTrue(self.qml("!form.needsReview && applyButton.enabled && received === null"))
        self.assertEqual(self.qml("applyButton.text"), "Apply and rebuild")
        self.qml('pages.text = "4,5,"')
        self.assertTrue(self.qml("!applyButton.enabled && applyButton.text === 'Apply and rebuild'"))

    def test_compact_links_keep_one_name_and_the_edit_count_stays_beside_them(self):
        self.open_dialog()
        self.view.resize(320, 240)
        QTest.qWait(30)
        for move, gap, count in [(0, False, "1 edit"), (2, False, "2 edits"), (1, True, "3 edits"), (0, True, "2 edits")]:
            self.qml(f'move.currentIndex = {move}; gap.checked = {str(gap).lower()}; pages.text = "4,5"')
            self.assertEqual(self.qml("jumpButton.text"), "Moves and gaps ↓")
            self.assertTrue(self.qml(f"editHint.visible && editHint.text === '{count}'"))
            self.assertLessEqual(self.qml("jumpButton.implicitWidth"), self.qml("form.width"))
        self.click_control("jumpButton")
        self.assertEqual(self.qml("jumpButton.text"), "↑ Systems per page")
        self.assertTrue(self.qml("editHint.visible"))
        self.assertLessEqual(self.qml("jumpButton.implicitWidth"), self.qml("form.width"))
        self.qml('pages.text = "4,5,6,7,8,9,10"')
        self.assertEqual(self.qml("jumpButton.text"), "↑ Systems per page")
        for counts, link in [("4,5,", "↑ Add count after comma"), ("0,", "↑ Fix systems per page"),
                             ("4,,", "↑ Fix systems per page")]:
            self.qml(f'pages.text = "{counts}"')
            self.assertEqual(self.qml("jumpButton.text"), link)
            self.assertLessEqual(self.qml("jumpButton.implicitWidth"), self.qml("form.width"))
            self.assertTrue(self.qml("!applyButton.enabled && received === null"))

    def test_compact_edits_count_page_move_and_gap_once_each(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('staffNames = ["", "", "C H. 2", "C H. 3"]; pages.text = "4,5"; row.value = 2; move.currentIndex = 1')
        self.click_control("jumpButton")
        self.click_control("gap")
        QTest.qWait(40)
        self.assertTrue(self.qml("editHint.visible && editCount === 3 && form.needsReview"))
        self.assertEqual(self.qml("editHint.text"), "3 edits")
        self.assertGreaterEqual(self.qml("editHint.x"), self.qml("jumpButton.x + jumpButton.implicitWidth"))
        self.assertTrue(self.qml("staff.displayText === '2 · C H. 2'"))
        QTest.keyClick(self.view, Qt.Key_Tab)
        QTest.keyClick(self.view, Qt.Key_Down)
        self.assertTrue(self.qml("staff.displayText === '3 · C H. 3' && staff.value === 3 && editCount === 3"))
        self.qml('distance.text = "0"')
        self.assertTrue(self.qml("!editHint.visible && gapFix.visible && !applyButton.enabled"))
        self.qml('distance.text = "11"; gap.checked = false')
        self.assertTrue(self.qml("editHint.visible && editHint.text === '2 edits' && received === null"))

    def test_move_and_gap_keep_a_stable_count_and_expose_full_accessible_summary(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml("row.value = 2; move.currentIndex = 1")
        self.click_control("jumpButton")
        self.click_control("gap")
        QTest.qWait(40)
        self.assertTrue(self.qml("editHint.visible && editHint.text === '2 edits' && form.needsReview"))
        self.assertTrue(self.qml("jumpButton.font.underline && editHint.font.underline"))
        self.assertEqual(self.qml("gapHelp.text"), "Also: first measure to system 2")
        self.assertIn("1 sp = one line spacing.", self.qml("distance.Accessible.description"))
        self.assertEqual(self.qml("editHint.Accessible.description"), self.qml("requestSummary"))
        self.qml('move.currentIndex = 2; distance.text = "7"')
        self.assertEqual(self.qml("editHint.text"), "2 edits")
        self.assertIn("system 2 to system 3", self.qml("editHint.Accessible.description"))
        self.assertIn("at least 7 sp", self.qml("editHint.Accessible.description"))
        self.qml('distance.text = "7.12345678901234567890"')
        self.assertTrue(self.qml("editHint.visible && editHint.text === '2 edits' && received === null"))
        self.assertGreaterEqual(self.qml("editHint.x"), self.qml("jumpButton.x + jumpButton.implicitWidth"))
        self.qml('pages.text = "4,"')
        self.assertTrue(self.qml("jumpButton.fixPages && !editHint.visible && !applyButton.enabled"))

    def test_decimal_gap_prefix_is_neutral_until_blur_without_moving_the_field(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.click_control("jumpButton")
        self.click_control("gap")
        QTest.qWait(50)
        QTest.keyClick(self.view, Qt.Key_Tab)
        QTest.keyClick(self.view, Qt.Key_Tab)
        self.assertTrue(self.qml("distance.activeFocus"))
        self.qml("distance.cursorPosition = distance.length")
        QTest.qWait(50)
        y = self.qml("distance.mapToItem(form, 0, 0).y")
        QTest.keyClick(self.view, Qt.Key_Period)
        QTest.qWait(40)
        self.assertTrue(self.qml("addingDecimal && !status.visible && !applyButton.enabled && !preview.visible"))
        self.assertIn("Add a digit or remove the dot", self.qml("gapHelp.text"))
        self.assertEqual(self.qml("disabledReason"), self.qml("gapHelp.text"))
        self.assertTrue(self.qml("!gapHelp.font.bold && gapHelp.color === gapHelp.palette.windowText"))
        navigation = self.qml("jumpButton.text")
        hint = self.qml("gapHelp.text")
        self.assertEqual(self.qml("distance.mapToItem(form, 0, 0).y"), y)
        QTest.keyClick(self.view, Qt.Key_5)
        QTest.qWait(40)
        self.assertTrue(self.qml("distance.text === '9.5' && applyButton.enabled && !addingDecimal"))
        self.assertEqual(self.qml("distance.mapToItem(form, 0, 0).y"), y)
        QTest.keyClick(self.view, Qt.Key_Backspace)
        QTest.keyClick(self.view, Qt.Key_Tab)
        QTest.qWait(50)
        self.assertTrue(self.qml("!addingDecimal && gapFix.visible && !applyButton.enabled && received === null"))
        self.assertTrue(self.qml("gapHelp.visible && !gapHelp.font.bold && gapFix.palette.buttonText === errorInk"))
        self.assertEqual(self.qml("gapHelp.text"), hint)
        self.assertEqual(self.qml("jumpButton.text"), navigation)
        self.assertTrue(self.qml("gapHelp.color === errorInk && gapHelp.lineCount === 1"))
        self.assertEqual(self.qml("gapFix.text"), "Fix gap")
        self.assertNotIn("> 0", self.qml("gapFix.Accessible.description"))
        self.assertTrue(self.qml("gapFix.parent === jumpButton.parent"))
        self.assertEqual(self.qml("distance.mapToItem(form, 0, 0).y"), y)
        self.assertGreaterEqual(self.qml("gap.mapToItem(form, 0, 0).y"), 0)
        self.assertGreaterEqual(self.qml("distance.mapToItem(form, 0, 0).y"), 0)
        self.assertLessEqual(self.qml("distance.mapToItem(form, 0, distance.height).y"), self.qml("form.availableHeight"))
        self.click_control("gapFix")
        QTest.qWait(40)
        self.assertTrue(self.qml("distance.activeFocus && addingDecimal && !gapFix.visible && !applyButton.enabled"))
        self.assertEqual(self.qml("distance.cursorPosition"), self.qml("distance.length"))
        QTest.keyClick(self.view, Qt.Key_5)
        self.assertTrue(self.qml("distance.text === '9.5' && !gapFix.visible && received === null"))
        self.qml('distance.forceActiveFocus(); distance.text = "9.."')
        self.assertTrue(self.qml("!addingDecimal && gapFix.visible && !applyButton.enabled"))

    def test_decimal_correction_in_both_languages_fits_the_navigation_row(self):
        self.addCleanup(QLocale.setDefault, QLocale())
        for locale in ("en_US", "zh_TW"):
            QLocale.setDefault(QLocale(locale))
            self.open_dialog()
            self.view.resize(320, 240)
            self.click_control("jumpButton")
            self.click_control("gap")
            QTest.keyClick(self.view, Qt.Key_Tab)
            QTest.keyClick(self.view, Qt.Key_Tab)
            self.qml("distance.cursorPosition = distance.length")
            QTest.keyClick(self.view, Qt.Key_Period)
            self.assertIn("小數點" if locale == "zh_TW" else "digit", self.qml("gapHelp.text"))
            QTest.keyClick(self.view, Qt.Key_Tab)
            for width in (320, 260):
                self.view.resize(width, 240)
                QTest.qWait(50)
                self.assertTrue(self.qml("gapFix.visible && jumpButton.visible && !applyButton.enabled"))
                self.assertIn("小數點" if locale == "zh_TW" else "digit", self.qml("gapHelp.text"))
                self.assertEqual(self.qml("gapFix.text"), "修正間距" if locale == "zh_TW" else "Fix gap")
                self.assertTrue(self.qml("gapHelp.color === errorInk && gapHelp.lineCount === 1"))
                self.assertGreaterEqual(self.qml("gapFix.x"), self.qml("jumpButton.x + jumpButton.width"))
                self.assertLessEqual(self.qml("gapFix.mapToItem(root, gapFix.width, 0).x"), width)
                self.assertTrue(self.qml("gapFix.parent === jumpButton.parent"))
            self.click_control("gapFix")
            self.assertTrue(self.qml("distance.activeFocus && distance.cursorPosition === distance.length"))
            self.qml('distance.text = "0."')
            self.assertIn("0.5", self.qml("gapHelp.text"))
            QTest.keyClick(self.view, Qt.Key_Tab)
            self.assertIn("0.5", self.qml("gapHelp.text"))
            self.assertIn("0.5", self.qml("gapFix.Accessible.description"))
            self.assertTrue(self.qml("!applyButton.enabled && received === null && !closed"))
            self.view.close()

    def test_gap_fix_only_handles_the_current_error_and_restores_keyboard_focus(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('gap.checked = true; distance.text = ""; row.value = 0')
        self.assertTrue(self.qml("!gapFix.visible && status.visible && !applyButton.enabled"))
        self.qml('row.value = 2; pages.text = "4,"')
        self.assertFalse(self.qml("gapFix.visible"))
        for value in ("", "0", "x", "9.."):
            with self.subTest(value=value):
                self.qml(f'pages.text = ""; distance.text = "{value}"')
                QTest.qWait(40)
                self.assertTrue(self.qml("gapFix.visible && !status.visible && !gapHelp.font.bold && !applyButton.enabled"))
                self.assertIn("9.5", self.qml("gapHelp.text"))
                self.assertIn("9.5", self.qml("gapFix.Accessible.description"))
                self.assertIn("minimum gap", self.qml("gapFix.Accessible.description"))
                self.qml("gapFix.forceActiveFocus()")
                QTest.keyClick(self.view, Qt.Key_Space)
                QTest.qWait(40)
                self.assertTrue(self.qml("distance.activeFocus && !applyButton.enabled && received === null"))
                self.assertGreaterEqual(self.qml("distance.mapToItem(form, 0, 0).y"), 0)
                self.assertLessEqual(self.qml("distance.mapToItem(form, 0, distance.height).y"), self.qml("form.availableHeight"))
                QTest.keyClick(self.view, Qt.Key_7)
                self.assertTrue(self.qml("distance.text === '7' && !gapFix.visible && received === null"))

    def test_empty_help_follows_the_fields_in_a_large_dialog(self):
        self.open_dialog()
        self.assertTrue(self.qml("emptyHelp.visible && !status.visible && !applyButton.enabled"))
        self.assertLess(self.qml("emptyHelp.y - targetRow.y - targetRow.height"), 24)
        self.assertLessEqual(self.qml("emptyHelp.y + emptyHelp.height"), self.qml("form.availableHeight"))
        self.qml('pages.text = "4"')
        self.assertTrue(self.qml("!emptyHelp.visible && applyButton.enabled"))

    def test_traditional_chinese_recovery_keeps_the_plain_settings_protocol(self):
        self.addCleanup(QLocale.setDefault, QLocale())
        QLocale.setDefault(QLocale("zh_TW"))
        self.open_dialog()
        self.assertTrue(self.qml("chinese && !applyButton.enabled"))
        self.qml('pages.text = "4,"; row.forceActiveFocus()')
        self.assertIn("逗號後補數字", self.qml("pageHelp.text"))
        self.assertIn("刪除逗號", self.qml("pageHelp.text"))
        self.qml('pages.text = "0,"')
        self.assertIn("正整數", self.qml("pageHelp.text"))
        self.qml('pages.text = "4,5"; row.value = 2; move.currentIndex = 1; '
                 'report.errors.push("move would leave an empty system"); applyButton.clicked()')
        self.assertIn("第 3 大行", self.qml("outcome"))
        self.assertIn("失敗", self.qml("outcomeTitle.text"))
        self.assertIn("重建前", self.qml("undoStep.text"))
        self.assertIn("副本比對", self.qml("undoStep.text"))
        self.assertTrue(self.qml("closeButton.activeFocus && !applyButton.enabled"))
        self.click_control("copyButton")
        self.assertEqual(self.app.clipboard().text(), "HarpScore layout v1\nSystems per page 4,5\nSystem 2\nTake first from next system")
        self.assertEqual(self.qml("copyButton.text"), "已複製設定")
        self.view.close()
        self.open_dialog()
        self.qml('pages.text = "4,"')
        self.click_control("pasteButton")
        self.assertIn("未完成", self.qml("currentPages.text"))
        self.assertTrue(self.qml("cancelButton.activeFocus && received === null"))
        self.click_control("replaceButton")
        self.assertIn("仍須移動", self.qml("moveHelp.text"))
        self.assertTrue(self.qml("confirmMove.activeFocus && !applyButton.enabled && received === null"))

    def test_traditional_chinese_warns_before_saving_and_preserves_host_details(self):
        self.addCleanup(QLocale.setDefault, QLocale())
        QLocale.setDefault(QLocale("zh_HK"))
        self.open_dialog()
        self.qml('pages.text = "3"; report.pageStarts = [[1, 2], [3]]; '
                 'report.warnings = ["systems per page limited; check pageStarts", "Host detail"]; applyButton.clicked()')
        self.assertIn("第 1 頁有 2 大行", self.qml("outcome"))
        self.assertIn("2 則警告", self.qml("outcomeTitle.text"))
        self.assertIn("核對後再儲存", self.qml("scoreStatus.text"))
        self.assertIn("Host detail", self.qml("otherWarnings[0]"))
        self.assertTrue(self.qml("closeButton.activeFocus && !applyButton.enabled"))

    def test_compact_count_opens_the_summary_without_applying_or_skipping_a_long_review(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.qml('row.value = 2; move.currentIndex = 2; gap.checked = true; pages.text = "4,5"')
        self.click_control("jumpButton")
        self.assertTrue(self.qml("editHint.visible && editHint.text === '3 edits' && form.needsReview"))
        self.click_control("editHint")
        self.assertTrue(self.qml("!form.needsReview && received === null && !closed"))
        self.assertGreaterEqual(self.qml("intent.mapToItem(form, 0, 0).y"), 0)
        self.assertLessEqual(self.qml("intent.mapToItem(form, 0, intent.height).y"), self.qml("form.availableHeight"))
        self.click_control("jumpButton")
        self.qml('pages.text = ""')
        self.click_control("jumpButton")
        self.assertTrue(self.qml("editHint.visible && editHint.text === '2 edits'"))
        self.click_control("editHint")
        self.assertLessEqual(self.qml("gapHelp.mapToItem(form, 0, gapHelp.height).y"), 0)
        self.assertGreaterEqual(self.qml("preview.mapToItem(form, 0, 0).y"), -1)
        self.assertTrue(self.qml("!form.needsReview && received === null && !closed"))
        self.click_control("jumpButton")
        self.qml('pages.text = "4,".repeat(250) + "5"')
        self.click_control("jumpButton")
        self.assertTrue(self.qml("editHint.visible && form.previewY + 1 < form.endY"))
        self.qml("editHint.forceActiveFocus()")
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("form.needsReview && form.reviewing && received === null && !closed"))
        self.assertEqual(self.qml("applyButton.text"), "Review more")

    def test_fixed_confirmation_link_only_focuses_the_checkbox_after_resize(self):
        self.addCleanup(QLocale.setDefault, QLocale())
        QLocale.setDefault(QLocale("zh_TW"))
        self.open_dialog()
        self.app.clipboard().setText("HarpScore layout v1\nSystems per page 4,5\nSystem 2\nTake first from next system")
        self.click_control("pasteButton")
        for width, height in ((320, 240), (510, 560), (260, 240), (320, 240)):
            self.view.resize(width, height)
            QTest.qWait(80)
            self.qml("form.contentItem.contentY = form.endY")
            QTest.qWait(30)
            self.assertTrue(self.qml("confirmLink.visible && !editHint.visible && !applyButton.enabled"))
            self.assertEqual(self.qml("confirmLink.text"), "請先確認移動")
            self.assertLessEqual(self.qml("confirmLink.mapToItem(root, confirmLink.width, 0).x"), width)
            self.assertGreaterEqual(self.qml("confirmLink.mapToItem(root, 0, 0).y"), self.qml("form.y + form.height"))
            self.click_control("confirmLink")
            self.assertTrue(self.qml("confirmMove.activeFocus && !confirmMove.checked && received === null"))
            self.assertLessEqual(self.qml("confirmMove.mapToItem(form, 0, confirmMove.height).y"), self.qml("form.availableHeight"))
        QTest.keyClick(self.view, Qt.Key_Space)
        self.assertTrue(self.qml("!confirmLink.visible && confirmMove.checked && received === null"))

    def test_compact_navigation_after_edits_keeps_page_errors_visible(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.click_control("jumpButton")
        QTest.keyClick(self.view, Qt.Key_Tab)
        QTest.keyClick(self.view, Qt.Key_Down)
        self.assertTrue(self.qml("move.currentIndex === 1 && jumpButton.visible && jumpButton.returning"))
        self.assertTrue(self.qml("editHint.visible && editHint.text === '1 edit'"))
        self.assertIn("Selected system", self.qml("row.Accessible.name"))
        self.click_control("jumpButton")
        QTest.keyClick(self.view, Qt.Key_4)
        self.assertTrue(self.qml("pages.activeFocus && pages.text === '4' && jumpButton.visible && !jumpButton.returning"))
        self.assertEqual(self.qml("jumpButton.text"), "Moves and gaps ↓")
        self.assertTrue(self.qml("editHint.visible && editHint.text === '2 edits'"))
        self.assertEqual(self.qml("applyButton.text"), "Review changes")
        QTest.keyClick(self.view, Qt.Key_Comma)
        self.assertTrue(self.qml("!applyButton.enabled && applyButton.text === 'Review changes'"))
        self.qml("pages.cursorPosition = 0")
        self.click_control("jumpButton")
        QTest.qWait(60)
        self.assertTrue(self.qml("!status.visible && jumpButton.visible && !applyButton.enabled"))
        self.assertEqual(self.qml("applyButton.text"), "Review changes")
        self.click_control("applyButton")
        self.assertTrue(self.qml("received === null && !closed"))
        self.assertGreaterEqual(self.qml("row.mapToItem(form, 0, 0).y"), 0)
        self.assertLessEqual(self.qml("pageHelp.mapToItem(form, 0, pageHelp.height).y"), 0)
        self.assertLessEqual(self.qml("gap.mapToItem(form, 0, gap.height).y"), self.qml("form.availableHeight"))
        self.assertEqual(self.qml("jumpButton.text"), "↑ Add count after comma")
        self.assertIn(self.qml("pageHelp.text"), self.qml("jumpButton.Accessible.description"))
        self.qml("form.contentItem.contentY = pageHelp.y + 1")
        self.assertTrue(self.qml("jumpButton.visible && jumpButton.fixPages && !status.visible && !editHint.visible"))
        self.click_control("jumpButton")
        self.assertTrue(self.qml("pages.activeFocus && form.contentItem.contentY === 0 && addingCount"))
        self.assertEqual(self.qml("pages.cursorPosition"), self.qml("pages.length"))
        self.assertLessEqual(self.qml("pageHelp.mapToItem(form, 0, pageHelp.height).y"), self.qml("form.availableHeight"))
        QTest.keyClick(self.view, Qt.Key_5)
        self.assertTrue(self.qml("pages.text === '4,5' && move.currentIndex === 1 && !status.visible && form.needsReview"))
        self.assertEqual(self.qml("applyButton.text"), "Review changes")
        self.click_control("applyButton")
        self.assertTrue(self.qml("received === null && !form.needsReview"))
        self.assertEqual(self.qml("applyButton.text"), "Apply and rebuild")
        self.click_control("applyButton")
        self.assertEqual(json.loads(self.qml("JSON.stringify(received)")), {"systems": [4, 5], "moves": [[1, 1]]})

    def test_compact_navigation_preserves_move_confirmation_and_review(self):
        self.open_dialog()
        self.view.resize(320, 240)
        self.app.clipboard().setText("HarpScore layout v1\nSystem 2\nTake first from next system")
        self.click_control("pasteButton")
        QTest.qWait(30)
        self.assertTrue(self.qml("confirmMove.activeFocus && jumpButton.returning && !applyButton.enabled"))
        self.click_control("jumpButton")
        QTest.keyClick(self.view, Qt.Key_3)
        self.assertTrue(self.qml("pages.activeFocus && jumpButton.visible && form.needsReview"))
        self.click_control("jumpButton")
        self.assertTrue(self.qml("row.activeFocus && !confirmMove.checked"))
        for _ in range(4):
            if not self.qml("form.needsReview"):
                break
            self.click_control("applyButton")
        self.assertTrue(self.qml("!applyButton.enabled && received === null"))
        self.assertGreaterEqual(self.qml("moveHelp.mapToItem(form, 0, 0).y"), 0)
