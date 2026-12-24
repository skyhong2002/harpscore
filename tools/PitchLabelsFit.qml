import QtQuick
import MuseScore 3.0
import FileIO 3.0

// Batch only. Read the original printed ink from the current private run.
HarpScorePitchLabels {
    title: "HarpScore: Fit Pitch Numbers"
    renderedInk: FileIO {
        source: decodeURIComponent(Qt.resolvedUrl("ink.json").toString().replace(/^file:\/\//, ""))
    }
}
