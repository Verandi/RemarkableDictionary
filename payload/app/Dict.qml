// Entry point: created by the selection menu, it hands over to dict.js, which
// opens DictView.qml in the root context (the menu is destroyed right after).
// The technique is from Charlie Allom's (yeled) panel, PR #3 of RemarkableDictionary.
import QtQuick
import "dict.js" as Launch
Item {
    property string mode: "dictionary"
    property string selection: ""
    visible: false
    Component.onCompleted: {
        var e = Launch.open(Qt.resolvedUrl("DictView.qml"), parent, { mode: mode, selection: selection });
        if (e) console.log("[dict] panel error: " + e);
    }
}
