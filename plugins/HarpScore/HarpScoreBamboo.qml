import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt.labs.platform as Dialogs
import MuseScore 3.0

MuseScore {
    id: root
    title: "HarpScore: Sound Library"
    description: "Apply HarpScore harmonica sounds to a new copy of a saved score (macOS, Windows)."
    categoryCode: "composing-arranging-tools"
    pluginType: "dialog"
    version: "1.0"
    requiresScore: true
    width: 520
    height: 300
    readonly property bool windows: Qt.platform.os === "windows"
    property string path: ""
    property string errorText: ""
    QProcess { id: helper }
    function localPath(url) {
        var file = decodeURIComponent(url.toString().replace(/^file:\/\//, ""))
        return windows ? file.replace(/^\/([A-Za-z]:)/, "$1") : file
    }
    function runHelper(args) {
        errorText = ""
        var script = localPath(Qt.resolvedUrl("bamboo_sound.py"))
        var python = windows ? localPath(Qt.resolvedUrl("runtime/python.exe")) : "/usr/bin/python3"
        helper.startWithArgs(python, ["-I", script].concat(args))
        try {
            if (!helper.waitForFinished(15000)) throw new Error()
            var result = JSON.parse(helper.readAllStandardOutput())
            if (result.error) errorText = result.error
            return result.path || ""
        } catch (e) {
            errorText = "無法執行音色工具。請重新安裝 HarpScore 音色庫。"
            return ""
        }
    }
    Component.onCompleted: {
        if (!windows && Qt.platform.os !== "osx") errorText = "目前支援 macOS 和 Windows。"
        else if (curScore) {
            path = runHelper(["--recent", curScore.scoreName])
            if (path) Qt.callLater(function() { applyButton.clicked() })
        }
    }
    Dialogs.FileDialog {
        id: picker
        nameFilters: ["MuseScore (*.mscz)"]
        onAccepted: { root.path = root.localPath(file); root.errorText = "" }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 8
        Label { text: "HarpScore 音色庫"; font.bold: true; font.pixelSize: 19 }
        Label { text: "半音階口琴　·　低音口琴　·　和弦口琴" }
        Label { text: "使用最後儲存的版本建立副本，保留原譜、排版與混音。" }
        RowLayout {
            Label {
                Layout.fillWidth: true
                text: root.path || "請選取已儲存的樂譜"
                elide: Text.ElideMiddle
                ToolTip.visible: hover.hovered
                ToolTip.text: root.path
                HoverHandler { id: hover }
            }
            Button { text: "選擇樂譜…"; onClicked: picker.open() }
        }
        Label {
            Layout.fillWidth: true
            Layout.fillHeight: true
            wrapMode: Text.WrapAnywhere
            textFormat: Text.PlainText
            text: root.errorText
        }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            Button { text: "取消"; onClicked: quit() }
            Button {
                id: applyButton
                text: "套用並開啟副本"
                highlighted: true
                enabled: root.path.length > 0 && (root.windows || Qt.platform.os === "osx")
                onClicked: {
                    var output = root.runHelper([root.path])
                    if (output) {
                        if (root.windows) output = "/" + output.replace(/\\/g, "/")
                        if (Qt.openUrlExternally("file://" + encodeURI(output).replace(/#/g,"%23").replace(/\?/g,"%3F"))) quit()
                        else root.errorText = "已建立副本，請手動開啟 " + output
                    }
                }
            }
        }
    }
}
