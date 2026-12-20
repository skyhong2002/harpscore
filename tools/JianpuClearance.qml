import QtQuick
import MuseScore 3.0
import FileIO 3.0

// Used only in inspect's private extension folder. Never read a correction
// plan from a score or from the user's installed copy of the plugin.
HarpScoreJianpu {
    title: "HarpScore: Verify rendered clearance"
    clearanceSource: FileIO {
        source: decodeURIComponent(Qt.resolvedUrl("clearance.json").toString().replace(/^file:\/\//, ""))
    }
}
