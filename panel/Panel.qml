// Entry point of the full-entry panel for the keyless RemarkableDictionary mod
// (https://github.com/Verandi/RemarkableDictionary).
//
// dictionaryEnglish-keyless.qmd creates this with
//   Qt.createComponent(".../remarkable-dictionary/Panel.qml").createObject(top, { word, entries })
// from inside xochitl's text-selection popup, whose context is torn down
// moments later. So this only hands word and entries to launch.js, which
// opens the real panel, PanelView.qml, in the engine's root context. This
// item stays behind, empty and hidden (Qt refuses to destroy it from here).
import QtQuick
import "launch.js" as Launch

Item {
    id: launcher
    property string word: ""
    property var entries: []
    visible: false

    Component.onCompleted: {
        var error = Launch.open(Qt.resolvedUrl("PanelView.qml"), parent, { word: word, entries: entries });
        if (error)
            console.log("[dict] panel failed: " + error);
    }
}
