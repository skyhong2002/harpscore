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
    width: 450
    height: 310

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 8
        Label { text: "Systems per page"; font.bold: true }
        TextField {
            id: pages
            Layout.fillWidth: true
            placeholderText: "Keep current breaks, or enter counts such as 4,5"
            validator: RegularExpressionValidator { regularExpression: /([1-9][0-9]*(,[1-9][0-9]*)*)?/ }
        }
        RowLayout {
            Label { text: "System" }
            SpinBox { id: row; from: 1; to: 9999; editable: true }
            ComboBox {
                id: move
                Layout.fillWidth: true
                model: ["Keep measures", "Take first from next system", "Send last to next system"]
            }
        }
        RowLayout {
            CheckBox { id: gap; text: "Gap above staff" }
            SpinBox { id: staff; from: 2; to: Math.max(2, curScore ? curScore.nstaves : 2); enabled: gap.checked }
            TextField {
                id: distance
                Layout.preferredWidth: 70
                enabled: gap.checked
                text: "9"
                validator: RegularExpressionValidator { regularExpression: /[0-9]+(\.[0-9]+)?/ }
            }
            Label { text: "sp" }
        }
        Label {
            id: message
            Layout.fillWidth: true
            Layout.fillHeight: true
            wrapMode: Text.WordWrap
            text: "Count systems from the start of the score. The last page count repeats. Staff gaps are minimum distances."
        }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            Button { text: "Close"; onClicked: quit() }
            Button {
                id: applyButton
                text: "Apply and rebuild"
                highlighted: true
                enabled: pages.acceptableInput && (!gap.checked || (distance.acceptableInput && Number(distance.text) > 0))
                         && (pages.text.length > 0 || move.currentIndex > 0 || gap.checked)
                onClicked: {
                    var options = {};
                    if (pages.text) options.systems = pages.text.split(",").map(Number);
                    if (move.currentIndex) options.moves = [[row.value, move.currentIndex === 1 ? 1 : -1]];
                    if (gap.checked) options.gaps = [[row.value, staff.value, Number(distance.text)]];
                    root.convertScore(options);
                    if (report.errors.length || report.warnings.length) {
                        message.text = (report.errors[0] || report.warnings[0]).split("\n")[0];
                        applyButton.enabled = false;
                    } else quit();
                }
            }
        }
    }
}
