.pragma library
var view = null;
function open(url, parent, properties) {
    if (view) { try { view.destroy(); } catch (e) {} view = null; }
    var c = Qt.createComponent(url);
    if (c.status !== 1) return c.errorString();
    view = c.createObject(parent, properties);
    return view ? "" : c.errorString();
}
