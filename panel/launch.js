.pragma library
// Opens PanelView.qml in the QML engine's root context, which lasts as long
// as the reMarkable app.
//
// The mod runs inside the text-selection popup and creates Panel.qml from
// there, so Panel.qml belongs to the popup's context. The mod then closes the
// selection, xochitl tears the popup down, and everything created in its
// context stops working: the panel stays on screen, but its buttons, timers
// and bindings are dead. Qt.createComponent called from a .pragma library
// script like this one uses the engine's root context instead.

var panel = null;

// Returns an empty string, or what went wrong.
function open(url, parent, properties) {
    if (panel) {
        // One panel at a time: a second lookup replaces the first.
        try { panel.destroy(); } catch (e) {}
        panel = null;
    }
    var component = Qt.createComponent(url);
    if (component.status !== 1) // Component.Ready
        return "cannot load " + url + ": " + component.errorString();
    panel = component.createObject(parent, properties);
    if (!panel)
        return "cannot create " + url + ": " + component.errorString();
    return "";
}
