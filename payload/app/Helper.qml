// Runs the "rmdict" program: the API key page, the dictionary downloads and
// the offline lookups. Loaded separately, so the panel still works without
// the qt-command-executor xovi extension.
import QtQuick
import net.asivery.CommandExecutor 1.0
Item {
    id: helper
    property string program: ""
    signal keyMessage(var data)
    signal downloadMessage(var data)
    property bool ended: true

    function lines(output, send) {
        String(output).split("\n").forEach(function(l) {
            var j = null;
            try { j = JSON.parse(l); } catch (e) { return; }
            send(j);
        });
    }
    function startKeyPage(file) {
        if (key.running) return true;
        key.command = program; key.arguments = ["keyserver", file];
        return key.startCommand(3000);
    }
    function stopKeyPage() { if (key.running) key.terminateCommand(1000); }
    function startDownload(url, lang, dir) {
        if (get.running) return true;
        get.command = program; get.arguments = ["download", url, lang, dir];
        ended = false;
        return get.startCommand(3000);
    }
    function stopDownload() { ended = true; if (get.running) get.terminateCommand(1000); }
    function lookup(dir, langs, from, words) {
        try { return JSON.parse(JSON.parse(sync.executeCommand(program, ["lookup", dir, langs, from].concat(words))).stdout).entries || []; }
        catch (e) { return []; }
    }
    CommandExecutor { id: sync }
    AsyncCommandExecutor {
        id: key
        onStdOutAvailable: function(output) { helper.lines(output, helper.keyMessage); }
    }
    AsyncCommandExecutor {
        id: get
        onStdOutAvailable: function(output) {
            helper.lines(output, function(j) {
                if (j.state === "done" || j.state === "error") helper.ended = true;
                helper.downloadMessage(j);
            });
        }
        // Stopped without saying how it went
        onRunningChanged: if (!running && !helper.ended) { helper.ended = true; helper.downloadMessage({ state: "error", message: "The download stopped. Start it again to resume." }); }
    }
}
