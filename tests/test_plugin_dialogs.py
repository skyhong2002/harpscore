"""Optional Qt Quick interaction tests. Run with PySide6-Essentials installed.

Load the real dialogs and JS. Stand in for MuseScore's current score and
capture the rebuild request without invoking the engraving engine.
"""
import json
import os
from pathlib import Path
import shutil
import tempfile
import unittest

try:
    from PySide6.QtCore import Qt, QUrl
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
        cls.app = QGuiApplication.instance() or QGuiApplication([])

    def open_dialog(self, name="HarpScoreJianpuLayout", count=5):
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
        parts: Array(%d).fill({instrumentId: "harmonica-c16c", longName: "Chromatic"})
    })
}""" % (count, count))
        (root / "HarpScoreJianpu.qml").write_text("""
import MuseScore 3.0
MuseScore {
    property bool layoutDialog
    property var report: ({errors: [], warnings: []})
    property var received: null
    function convertScore(options) { received = options }
}""")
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
        self.assertFalse(self.qml("applyButton.enabled"))
        self.assertEqual(self.qml("pageHelp.height"), before)
        self.qml("row.forceActiveFocus()")
        self.assertFalse(self.qml("addingCount"))
        self.assertIn("whole numbers", self.qml("pageHelp.text"))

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
        for change, reason in [("", "Choose a change"), ('pages.text = "4,"', "page counts"),
                               ('pages.text = ""; gap.checked = true; distance.text = "0"', "minimum gap")]:
            if change:
                self.qml(change)
            self.assertTrue(self.qml("status.visible"))
            self.assertIn(reason, self.qml("status.text"))
            self.assertFalse(self.qml("applyButton.enabled"))
            self.assertLessEqual(self.qml("status.mapToItem(root, 0, status.height).y"), 240)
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
        self.assertIn("4, 5", self.qml("requestSummary"))
        self.assertTrue(self.qml("more.visible"))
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
            # The scroll view itself can take a Tab stop before the disclosure.
            for _ in range(2):
                QTest.keyClick(self.view, direction)
                if self.qml("more.activeFocus"):
                    break
            assert_visible()
            for checked in (True, False):
                QTest.keyClick(self.view, Qt.Key_Space)
                self.assertEqual(self.qml("more.checked"), checked)
                assert_visible()
            QTest.keyClick(self.view, Qt.Key_Tab)
            self.assertTrue(self.qml("closeButton.activeFocus"))
