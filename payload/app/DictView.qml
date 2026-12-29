// Results and settings panel. Black on white, no animation (e-ink).
import QtQuick

Item {
    id: app
    property string mode: "dictionary"      // dictionary | translate | settings
    property string selection: ""
    property string conf: "file:///home/root/.config/remarkable-dictionary/"
    property string dataDir: Qt.resolvedUrl(".")
    property string program: local(dataDir) + "rmdict"
    property string packs: dataDir + "packs/"

    function ok(v) { return v > 100 ? v : 0; }
    width: ok(Window.width) || ok(parent ? parent.width : 0) || 954
    height: ok(Window.height) || ok(parent ? parent.height : 0) || 1696
    z: 100000
    readonly property real u: Math.max(10, Math.round(Math.min(width, height) / 36))
    readonly property real line: Math.max(2, Math.round(u / 10))

    readonly property var langs: [
        ["auto", "Auto"], ["it", "Italian"], ["en", "English"], ["fr", "French"],
        ["de", "German"], ["es", "Spanish"], ["pt", "Portuguese"]]
    readonly property var names: ({ claude: "Claude", offline: "Offline", online: "Online" })
    readonly property var defaults: ({
        from: "auto", to: "it", second: "", order: ["claude", "offline", "online"], off: [], history: false,
        promptTranslate: "Translate this text into {language}, like an expert translator. Reply only with the translation, written in {language}.",
        promptDictionary: "Give the meaning of this word or phrase. Write the whole reply in {language}, whatever the language of the word. Use 300 characters at most, like a simple dictionary, and add the etymology and any curiosities." })
    property var cfg: JSON.parse(JSON.stringify(defaults))
    property string apiKey: ""
    readonly property bool offlineReady: { installed; cfg; return usable().length > 0; }
    property var installed: ({})             // dictionaries on the tablet, by language

    property string title: ""
    property string body: ""
    property string credit: ""
    property var notes: []
    property int ticket: 0
    property var pending: null
    property var timeoutFn: null

    function log(s) { console.log("[dict] " + s); }
    function langName(c) {
        for (var i = 0; i < langs.length; i++) if (langs[i][0] === c) return langs[i][1];
        return c;
    }
    function esc(s) { return String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }
    function plain(h) {
        return String(h || "").replace(/<style[\s\S]*?<\/style>/g, "").replace(/<[^>]*>/g, "")
            .replace(/&nbsp;|&#160;/g, " ").replace(/&quot;/g, "\"").replace(/&#0?39;|&apos;/g, "'")
            .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&").replace(/\s+/g, " ").trim();
    }

    // ---- settings files
    function readUrl(url) {
        try {
            var x = new XMLHttpRequest();
            x.open("GET", url, false); x.send();
            return String(x.responseText || "");
        } catch (e) { return ""; }
    }
    function readFile(name) { return readUrl(conf + name); }
    function findPacks() {
        var found = {};
        for (var i = 1; i < langs.length; i++) {
            try { var j = JSON.parse(readUrl(packs + langs[i][0] + ".json")); if (j && j.size) found[langs[i][0]] = j; } catch (e) {}
        }
        installed = found;
    }
    function usable() { return installed[cfg.to] ? [cfg.to] : []; }
    function load() {
        var c = JSON.parse(JSON.stringify(defaults)), s = {};
        try { s = JSON.parse(readFile("settings.json")) || {}; } catch (e) { s = {}; }
        for (var k in c) if (s[k] !== undefined && typeof s[k] === typeof c[k]) c[k] = s[k];
        var good = c.order instanceof Array && c.order.length === 3
            && ["claude", "offline", "online"].every(function(n) { return c.order.indexOf(n) >= 0; });
        if (!good) c.order = defaults.order.slice();
        if (!(c.off instanceof Array)) c.off = [];
        cfg = c;
        apiKey = readFile("anthropic.key").trim();
        findPacks();
    }
    function save() {
        try {
            var x = new XMLHttpRequest();
            x.open("PUT", conf + "settings.json", true);
            x.send(JSON.stringify(cfg, null, 2));
        } catch (e) { log("settings not saved: " + e); }
    }
    // Changes stay in memory until "Save & close"
    function set(k, v) { var c = JSON.parse(JSON.stringify(cfg)); c[k] = v; cfg = c; }
    function move(name, by) {
        var o = cfg.order.slice(), i = o.indexOf(name), j = i + by;
        if (j < 0 || j > 2) return;
        o[i] = o[j]; o[j] = name; set("order", o);
    }
    function toggle(name) {
        var o = cfg.off.slice(), i = o.indexOf(name);
        if (i < 0) o.push(name); else o.splice(i, 1);
        set("off", o);
    }
    function keepPrompts() {
        if (mode !== "settings") return;
        var c = JSON.parse(JSON.stringify(cfg));
        c.promptTranslate = boxT.text.trim() || defaults.promptTranslate;
        c.promptDictionary = boxD.text.trim() || defaults.promptDictionary;
        cfg = c;
    }
    function close(keep) {
        if (mode === "settings" && keep) { keepPrompts(); save(); }
        if (server.item) { server.item.stopKeyPage(); server.item.stopDownload(); }
        Qt.inputMethod.hide();
        ticket++;
        if (pending) { try { pending.abort(); } catch (e) {} }
        app.visible = false;
        app.destroy();
    }

    // ---- network: one request at a time, with a time limit
    Timer { id: clock; onTriggered: if (app.timeoutFn) app.timeoutFn() }
    function request(method, url, headers, payload, ms, done) {
        var mine = ++ticket, x = new XMLHttpRequest();
        pending = x;
        function end(status, text) {
            if (!app || mine !== app.ticket) return;
            app.ticket++; clock.stop(); app.pending = null;
            var j = null;
            try { j = JSON.parse(text); } catch (e) { j = null; }
            app.log(method + " " + String(url).split("/")[2] + " -> " + status);
            done(status, j);
        }
        x.onreadystatechange = function() { if (x.readyState === XMLHttpRequest.DONE) end(x.status, x.responseText); };
        timeoutFn = function() { end(-1, ""); try { x.abort(); } catch (e) {} };
        x.open(method, url);
        for (var h in headers) x.setRequestHeader(h, headers[h]);
        clock.interval = ms; clock.restart();
        if (payload) x.send(payload); else x.send();
    }
    function why(s) {
        return s === 0 ? "no network" : s === -1 ? "timed out" : s === 401 ? "invalid key"
             : s === 429 ? "too many requests" : "error " + s;
    }

    // ---- sources, in the chosen order
    property var queue: []
    function run() {
        notes = [];
        var text = selection.replace(/-\s*\n\s*/g, "").replace(/\s+/g, " ").trim();
        if (mode === "dictionary")
            text = text.replace(/\u2019/g, "'").replace(/^[\s"'«»“”„‘.,;:!?¡¿…–—()\-]+|[\s"'«»“”„‘.,;:!?¡¿…–—()\-]+$/g, "");
        title = mode === "translate" ? "Translation" : text;
        if (!text) { body = "Select some text first."; return; }
        body = mode === "translate" ? "Translating…" : "Looking up…";
        queue = cfg.order.filter(function(n) { return cfg.off.indexOf(n) < 0; });
        next(text);
    }
    function skip(text, note) { if (note) notes = notes.concat([note]); next(text); }
    function next(text) {
        if (!queue.length) {
            // Nothing in the target language: better the English dictionary than nothing
            if (mode === "dictionary" && cfg.to !== "en" && installed.en && cfg.off.indexOf("offline") < 0 && server.item) {
                var en = found("en", text);
                if (en.length) return show(entriesHtml(en), "Wiktionary in English, offline (CC BY-SA)", en);
            }
            body = "No result." + (notes.length ? "<br><br>" + esc(notes.join(" · ")) : "");
            if (mode === "dictionary") remember(text, null, "");
            return;
        }
        var q = queue.slice(), s = q.shift(); queue = q;
        if (s === "claude") return claude(text);
        if (s === "offline") return mode === "translate" ? skip(text, "") : offline(text);
        return mode === "translate" ? google(text) : wiki(text);
    }
    function show(html, from, list) {
        body = html;
        credit = from + (notes.length ? " (" + notes.join(" · ") + ")" : "");
        flick.contentY = 0;
        log("result from " + from);
        if (mode === "dictionary") remember(title, list, from);
    }

    // ---- word list: each Dictionary lookup, kept in words.tsv on the tablet if turned on
    function oneLine(s, n) { return String(s || "").replace(/\s+/g, " ").trim().slice(0, n || 200); }
    function remember(word, list, from) {
        if (!cfg.history || !word) return;
        var d = new Date(), off = -d.getTimezoneOffset();
        function two(n) { return (n < 10 ? "0" : "") + n; }
        var when = Qt.formatDateTime(d, "yyyy-MM-ddTHH:mm") + (off < 0 ? "-" : "+") + two(Math.floor(Math.abs(off) / 60)) + ":" + two(Math.abs(off) % 60);
        var e = list && list.length ? list[0] : null;
        var meaning = e && e.senses && e.senses.length ? e.senses[0][0] : "";
        // An inflected form ("beguiled") also gets the first meaning of its base word
        var base = e && e.of ? list.filter(function(x) { return x.base && e.of.indexOf(x.w) >= 0 && x.senses && x.senses.length; })[0] : null;
        if (base) meaning += " — " + base.senses[0][0];
        var line = [when, word, e ? e.lang : "", meaning, from || "not found"]
            .map(function(f) { return oneLine(f); }).join("\t");
        var old = readFile("words.tsv");
        if (!old) old = "date\tword\tlanguage\tmeaning\tsource\n";
        else if (old.slice(-1) !== "\n") old += "\n";
        try {   // asynchronous: Qt writes an empty file for a synchronous PUT
            var x = new XMLHttpRequest();
            x.open("PUT", conf + "words.tsv", true);
            x.send(old + line + "\n");
        } catch (err) { log("word list not saved: " + err); }
    }
    function showWords() {
        keepPrompts(); save();
        var rows = readFile("words.tsv").split("\n").slice(1).map(function(l) { return l.split("\t"); });
        var seen = {}, out = [];
        for (var i = rows.length - 1; i >= 0 && out.length < 500; i--) {
            var k = String(rows[i][1] || "").toLowerCase();
            if (!k) continue;
            if (seen[k]) { seen[k].n++; continue; }
            seen[k] = { r: rows[i], n: 1 };
            out.push(seen[k]);
        }
        mode = "words";
        title = "Words";
        body = out.length ? out.map(function(o) {
            var r = o.r;
            return "<b>" + esc(r[1]) + "</b>" + (r[2] ? " &nbsp; <i>" + esc(r[2]) + "</i>" : "")
                + " &nbsp; " + esc(String(r[0] || "").slice(0, 10)) + (o.n > 1 ? " &nbsp; ×" + o.n : "")
                + (r[3] ? "<br>" + esc(r[3]) : "");
        }).join("<br><br>") : "No words yet. Turn the word list on in Settings, then look words up with Dictionary.";
        credit = out.length + (out.length === 1 ? " word" : " words") + ", newest first, from " + local(conf) + "words.tsv";
        flick.contentY = 0;
    }
    function claude(text) {
        if (!apiKey) return skip(text, "Claude: no API key");
        var p = (mode === "translate" ? cfg.promptTranslate : cfg.promptDictionary).replace(/\{(?:language|lingua)\}/g, langName(cfg.to));
        var two = mode === "translate" ? secondLang() : "";
        if (two) p += " But if the text is already in " + langName(cfg.to) + ", translate it into " + langName(two) + " instead, and reply in " + langName(two) + ".";
        else p += " Always reply in " + langName(cfg.to) + ".";
        if (cfg.from !== "auto") p += " The source language is: " + langName(cfg.from) + ".";
        request("POST", "https://api.anthropic.com/v1/messages",
            { "Content-Type": "application/json", "x-api-key": apiKey, "anthropic-version": "2023-06-01" },
            JSON.stringify({ model: "claude-haiku-4-5-20251001", max_tokens: 1500,
                messages: [{ role: "user", content: p + "\n\n" + text }] }), 25000,
            function(st, j) {
                var t = st === 200 && j && j.content && j.content[0] ? String(j.content[0].text || "").trim() : "";
                if (!t) return skip(text, "Claude: " + why(st));
                t = esc(t).replace(/^#+\s*(.*)$/gm, "<b>$1</b>").replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>")
                    .replace(/\*([^*\n]+)\*/g, "<i>$1</i>").replace(/\n/g, "<br>");
                show(t, "Claude");
            });
    }
    // Translate puts text that is already in the target language into this one, if set
    function secondLang() { return cfg.second && cfg.second !== cfg.to ? cfg.second : ""; }
    function google(text) {
        var q = text.slice(0, 1800);
        while (encodeURIComponent(q).length > 6000) q = q.slice(0, -50);
        q = q.replace(/[\uD800-\uDBFF]$/, "");
        var two = secondLang();
        function ask(tl) {
            request("GET", "https://translate.googleapis.com/translate_a/single?client=gtx&dt=t&sl=" + cfg.from + "&tl=" + tl
                + "&q=" + encodeURIComponent(q), {}, "", 12000, function(st, j) {
                var t = "";
                if (st === 200 && j instanceof Array && j[0] instanceof Array)
                    j[0].forEach(function(r) { if (r && typeof r[0] === "string") t += r[0]; });
                // Google says which language the text is in
                var was = st === 200 && j instanceof Array && typeof j[2] === "string" ? j[2].split("-")[0] : "";
                if (two && tl === cfg.to && was === cfg.to) return ask(two);
                if (!t.trim()) return tl === two ? memory(text, st, cfg.to, two) : memory(text, st, cfg.from, cfg.to);
                show(esc(t.trim()) + (q.length < text.length ? "<br><br><i>(first part only)</i>" : ""),
                     tl === two ? "Google Translate, into " + langName(two) : "Google Translate");
            });
        }
        ask(two && cfg.from === cfg.to ? two : cfg.to);
    }
    function memory(text, before, from, to) {
        var q = text.slice(0, 450);
        request("GET", "https://api.mymemory.translated.net/get?q=" + encodeURIComponent(q) + "&langpair="
            + encodeURIComponent((from === "auto" ? "Autodetect" : from) + "|" + to), {}, "", 12000, function(st, j) {
            var t = j && String(j.responseStatus) === "200" && j.responseData ? plain(j.responseData.translatedText) : "";
            if (!t) return skip(text, "Online: " + why(before === 200 ? st : before));
            show(esc(t) + (q.length < text.length ? "<br><br><i>(first part only)</i>" : ""),
                 to === cfg.to ? "MyMemory" : "MyMemory, into " + langName(to));
        });
    }
    function forms(w) {
        var out = [];
        function add(x) { if (x && out.indexOf(x) < 0) out.push(x); }
        add(w); add(w.toLowerCase());
        var m = /^(?:qu|jusqu|lorsqu|puisqu|quoiqu|un|all|dall|dell|nell|sull|coll|quest|quell|bell|sant|dov|com|[cdgjlmnstv])'(.+)$/i.exec(w);
        if (m) { add(m[1]); add(m[1].toLowerCase()); }
        return out;
    }
    // Scripts that the tablet has no font for, which would show as empty boxes
    function readable(s) {
        return String(s || "").replace(/[\u03e2-\u03ef\u0530-\u1cff\u2c00-\u2c5f\u2c80-\u2dff\ua000-\ud7ff\ue000-\ufaff\ufb1d-\ufdff]+|(?:[\ud800-\udbff][\udc00-\udfff])+/g, "")
            .replace(/ {2,}/g, " ").replace(/\( +/g, "(");
    }
    function entriesHtml(list) {
        return list.map(function(e) {
            var h = (e.base ? "→ <b>" + esc(e.w) + "</b> · " : "") + "<b>" + esc(e.lang) + "</b> · <i>" + esc(e.pos) + "</i>" + (e.ipa ? " &nbsp; " + esc(e.ipa) : "");
            if (e.forms) h += "<br>" + esc(e.forms);
            e.senses.forEach(function(s, i) {
                h += "<br>" + (i + 1) + ". " + esc(s[0]);
                (s[1] || []).forEach(function(x) { h += "<br>&nbsp;&nbsp;&nbsp;<i>" + esc(x[0]) + "</i>" + (x[1] ? " — " + esc(x[1]) : ""); });
            });
            return h + (e.etym ? "<br>" + esc(readable(e.etym)) : "");
        }).join("<br><br>");
    }
    function found(lang, text) {
        return server.item.lookup(local(packs), lang, cfg.from, forms(text)).filter(function(e) { return e.senses && e.senses.length; })
            .map(function(e) { e.lang = e.name; return e; });
    }
    function offline(text) {
        if (!usable().length || !server.item) return skip(text, "Offline: " + langName(cfg.to) + " not downloaded");
        var list = found(cfg.to, text);
        if (!list.length) return skip(text, "Offline: word not found");
        show(entriesHtml(list), "Wiktionary, offline (CC BY-SA)", list);
    }
    // Online: Wiktionary in the target language, then the English one
    readonly property var agent: ({ "Api-User-Agent": "RemarkableDictionary (https://github.com/Verandi/RemarkableDictionary)" })
    function wiki(text) {
        if (text.split(" ").length > 5) return skip(text, "Online: too many words, use Translate");
        // The word in the target language comes first, then what Wiktionary says
        var w = forms(text), word = w[w.length - 1];
        request("GET", "https://translate.googleapis.com/translate_a/single?client=gtx&dt=t&sl=" + cfg.from + "&tl=" + cfg.to
            + "&q=" + encodeURIComponent(word), {}, "", 8000, function(st, j) {
            var t = "";
            if (st === 200 && j instanceof Array && j[0] instanceof Array)
                j[0].forEach(function(r) { if (r && typeof r[0] === "string") t += r[0]; });
            t = t.trim();
            wordNow = t && t.toLowerCase() !== word.toLowerCase() ? t : "";
            wikiPage(text);
        });
    }
    property string wordNow: ""
    function showWiki(html, from, list) {
        show((wordNow ? "<b>" + esc(wordNow) + "</b>" + (html ? "<br><br>" : "") : "") + html,
             (html ? from : "") + (wordNow ? (html ? ", " : "") + "Google Translate" : ""), list);
    }
    function wikiPage(text) {
        if (cfg.to === "en") return wikiEn(text, forms(text), 0);
        request("GET", "https://" + cfg.to + ".wiktionary.org/w/api.php?action=query&format=json&prop=extracts&explaintext=1&redirects=1&titles="
            + encodeURIComponent(forms(text).join("|")) + "&exlimit=1", agent, "", 12000, function(st, j) {
            if ((st === 0 || st === -1) && !wordNow) return skip(text, "Online: " + why(st));
            var pages = j && j.query && j.query.pages || {}, best = "", want = forms(text), rank = 99;
            for (var k in pages) {
                var r = want.indexOf(pages[k].title);
                if (pages[k].extract && (r < 0 ? 50 : r) < rank) { best = pages[k].extract; rank = r < 0 ? 50 : r; }
            }
            var html = wikiText(best);
            if (html) return showWiki(html, "Wiktionary (" + langName(cfg.to) + ")");
            if (wordNow) return showWiki("", "");
            wikiEn(text, want, 0);
        });
    }
    function wikiText(t) {
        var parts = String(t || "").split(/^(==+[^=\n]+==+)\s*$/m), out = [], n = 0;
        if (parts.length < 3) return "";
        for (var i = 1; i < parts.length; i += 2) {
            var lev = /^=+/.exec(parts[i])[0].length, h = parts[i].replace(/=/g, "").trim();
            var b = parts[i + 1].replace(/\n{2,}/g, "\n").trim();
            if (/^(altri progetti|note|note \/ riferimenti|traduzion[ei]|traductions?|references?|fonti|parole derivate|proverbi.*|termini correlati)$/i.test(h)) continue;
            if (!b && lev > 2) continue;
            var s = "<b>" + esc(h) + "</b>" + (b ? "<br>" + esc(b).replace(/\n/g, "<br>") : "");
            n += b.length; out.push(s);
            if (n > 3500) break;
        }
        return n ? out.join("<br><br>") : "";
    }
    function wikiEn(text, c, i) {
        if (i >= c.length) return wordNow ? showWiki("", "") : skip(text, "Online: word not found");
        request("GET", "https://en.wiktionary.org/api/rest_v1/page/definition/" + encodeURIComponent(c[i].replace(/ /g, "_")),
            agent, "", 12000, function(st, j) {
            if (st === 0 || st === -1 || st === 429 || st >= 500) return skip(text, "Online: " + why(st));
            var keys = st === 200 && j ? Object.keys(j) : [], list = [];
            var pref = cfg.from === "auto" ? ["it", "en", "fr"] : [cfg.from];
            var good = pref.filter(function(k) { return keys.indexOf(k) >= 0; });
            (good.length ? good : cfg.from === "auto" ? keys.slice(0, 2) : []).forEach(function(k) {
                if (!(j[k] instanceof Array)) return;
                j[k].forEach(function(e) {
                    var ss = (e.definitions || []).map(function(d) {
                        return [plain(d.definition), (d.parsedExamples || []).slice(0, 2).map(function(x) { return [plain(x.example), plain(x.translation)]; })];
                    }).filter(function(s) { return s[0]; }).slice(0, 12);
                    if (ss.length) list.push({ lang: e.language || k, pos: String(e.partOfSpeech || "").toLowerCase(), senses: ss });
                });
            });
            if (list.length) showWiki(entriesHtml(list), "Wiktionary (English)", list); else wikiEn(text, c, i + 1);
        });
    }

    Component.onCompleted: {
        load();
        log("open: " + mode + ", key " + (apiKey ? "set" : "missing") + ", offline " + offlineReady);
        if (mode === "settings") { title = "Settings"; boxT.text = cfg.promptTranslate; boxD.text = cfg.promptDictionary; }
        else run();
    }

    // ---- API key page (run by Helper.qml)
    property string keyState: ""     // "", ready, or how it ended
    property string keyUrl: ""
    property string keyCode: ""
    property string keyNote: ""
    function local(u) { return String(u).replace(/^file:\/\//, ""); }
    Loader {
        id: server
        source: "Helper.qml"
        onLoaded: item.program = app.program
    }
    Connections {
        target: server.item
        ignoreUnknownSignals: true
        function onDownloadMessage(d) {
            app.getState = d.state;
            if (d.state === "progress") { app.getDone = d.done; app.getTotal = d.total; return; }
            app.log("download: " + d.state + " " + (d.message || ""));
            app.getNote = d.state === "done" ? "Downloaded." : d.message || "";
            if (d.state === "done") app.findPacks();
        }
        function onKeyMessage(d) {
            app.log("key page: " + d.state);
            app.keyState = d.state;
            app.keyUrl = d.url || ""; app.keyCode = d.code || "";
            if (d.state === "ready") showKey.restart();
            if (d.state === "saved" || d.state === "saved_unchecked") {
                app.apiKey = app.readFile("anthropic.key").trim();
                app.keyNote = d.state === "saved" ? "Key saved and working." : "Key saved, but not checked with Claude.";
            } else app.keyNote = d.state === "expired" ? "The page expired. Start it again."
                : d.state === "locked" ? "Too many wrong codes. Start it again." : d.message || "";
        }
    }
    // Once the instructions are laid out, scroll to them
    Timer { id: showKey; interval: 50; onTriggered: flick.contentY = Math.max(0, Math.min(flick.last, keyHead.y)) }
    function startKeyPage() {
        keyNote = "";
        if (!server.item || !server.item.startKeyPage(local(conf) + "anthropic.key")) keyNote = "Could not start the page: it needs the qt-command-executor extension.";
    }
    function stopKeyPage() { if (server.item) server.item.stopKeyPage(); keyState = ""; keyUrl = ""; keyCode = ""; keyNote = ""; }

    // ---- dictionary download
    property string getState: ""     // "", progress, checking, done, error
    property string getLang: ""
    property string getNote: ""
    property real getDone: 0
    property real getTotal: 0
    readonly property bool getting: getState === "progress" || getState === "checking"
    function mb(n) { return (n / 1e6).toFixed(n < 1e8 ? 1 : 0) + " MB"; }
    function startDownload() {
        getNote = ""; getDone = 0; getTotal = 0; getLang = cfg.to;
        // The address can be changed for tests or for one's own copies
        var url = readFile("dictionaries.url").trim() || "https://github.com/Verandi/RemarkableDictionary/releases/download/dictionaries-2";
        if (server.item && server.item.startDownload(url, cfg.to, local(packs))) getState = "progress";
        else { getState = "error"; getNote = "Could not start: it needs the qt-command-executor extension."; }
    }
    function stopDownload() { server.item.stopDownload(); getState = ""; getNote = "Stopped. Start it again to resume."; }
    readonly property string getText: {
        if (getState === "checking") return "Checking the file…";
        if (getting) return getTotal ? mb(getDone) + " of " + mb(getTotal) + "  (" + Math.floor(getDone * 100 / getTotal) + "%)" : "Connecting…";
        if (getNote && getLang === cfg.to) return getNote;
        var p = installed[cfg.to];
        if (p && p.format !== 2) return "A better version is available: download it again.";
        return p ? "Downloaded: " + p.words.toLocaleString(Qt.locale("en_US"), "f", 0) + " words, " + mb(p.size) + ", " + p.date : "Not downloaded.";
    }

    // ---- on-screen keyboard: the card stays above it
    property Item editing: null
    property real kbForce: 0     // tests only
    readonly property real kbHeight: {
        if (kbForce) return kbForce;
        if (!Qt.inputMethod.visible || !editing) return 0;
        var h = Qt.inputMethod.keyboardRectangle.height;
        return h > height * 0.2 && h < height * 0.6 ? h : height * 0.42;
    }
    onKbHeightChanged: { log("keyboard: " + kbHeight + " of " + height + ", rectangle " + Qt.inputMethod.keyboardRectangle); Qt.callLater(reveal); }
    function reveal() { if (editing) flick.contentY = Math.max(0, Math.min(flick.last, editing.y - u)); }
    function doneEditing() {
        keepPrompts();
        if (editing) editing.blur();
        editing = null;
        Qt.inputMethod.hide();
    }

    // ---- drawing
    component Btn: Rectangle {
        id: b
        property alias label: cap.text
        property string arrow: ""    // up | down
        property bool on: false
        signal tapped()
        width: arrow ? Math.round(app.u * 2.6) : cap.implicitWidth + app.u * 1.3
        height: Math.round(app.u * 2.2)
        color: on ? "black" : "white"
        border.color: "black"; border.width: app.line
        opacity: enabled ? 1 : 0.3
        Text { id: cap; anchors.centerIn: parent; color: b.on ? "white" : "black"; font.pixelSize: Math.round(app.u * 0.9) }
        Item {   // drawn, so it doesn't depend on the font
            visible: b.arrow !== ""
            anchors.centerIn: parent
            width: Math.round(app.u * 0.9); height: width
            rotation: b.arrow === "down" ? 180 : 0
            Rectangle { x: (parent.width - width) / 2; y: 0; width: app.line; height: parent.height; color: "black" }
            Rectangle { x: parent.width / 2 - width; y: -height / 2 + app.line / 2; width: parent.width * 0.6; height: app.line; color: "black"
                        antialiasing: true; transformOrigin: Item.Right; rotation: -45 }
            Rectangle { x: parent.width / 2; y: -height / 2 + app.line / 2; width: parent.width * 0.6; height: app.line; color: "black"
                        antialiasing: true; transformOrigin: Item.Left; rotation: 45 }
        }
        TapHandler { enabled: b.enabled; onPressedChanged: if (pressed) b.tapped() }
    }
    component Head: Text { width: parent.width; color: "black"; font.pixelSize: app.u; font.bold: true }
    component Box: Rectangle {
        id: box
        property alias text: edit.text
        function blur() { edit.focus = false; }
        width: parent.width
        height: Math.max(app.u * 4, edit.contentHeight + app.u)
        border.color: "black"; border.width: edit.activeFocus ? app.line * 2 : app.line
        TextEdit {
            id: edit
            anchors.fill: parent; anchors.margins: Math.round(app.u * 0.5)
            wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText
            color: "black"; font.pixelSize: Math.round(app.u * 0.9)
            onActiveFocusChanged: if (activeFocus) {
                app.editing = box;
                Qt.inputMethod.show();
                Qt.callLater(app.reveal);
            }
        }
        TapHandler { onTapped: { edit.forceActiveFocus(); Qt.inputMethod.show(); } }
    }

    // Touching outside the card saves and closes the panel, and doesn't reach
    // the page: otherwise reMarkable's own X would close the document and
    // leave the panel on screen. The keyboard's area is left free.
    property bool closing: false
    MultiPointTouchArea {
        width: parent.width
        height: app.kbHeight ? app.height - app.kbHeight : app.height
        mouseEnabled: true
        onReleased: if (!app.closing) { app.closing = true; Qt.callLater(app.close, true); }
    }
    Rectangle {
        id: card
        x: app.u; y: Math.round(app.u * 2.5)
        width: app.width - 2 * app.u
        readonly property real full: Math.round(app.kbHeight ? app.height - app.kbHeight - y - app.u : app.height * 0.8)
        height: Math.min(full, Math.max(app.u * 14, Math.ceil(topBar.height + foot.height + content.height + app.u * 3)))
        color: "white"; border.color: "black"; border.width: Math.max(2, Math.round(app.u / 7))
        MultiPointTouchArea { anchors.fill: parent; mouseEnabled: true }

        Item {
            id: topBar
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Math.round(app.u * 0.6) }
            height: Math.round(app.u * 2.4)
            Text {
                anchors { left: parent.left; right: ignore.visible ? ignore.left : shut.left; verticalCenter: parent.verticalCenter; leftMargin: app.u * 0.4; rightMargin: app.u }
                text: app.title; textFormat: Text.PlainText; elide: Text.ElideRight
                color: "black"; font.bold: true; font.pixelSize: Math.round(app.u * 1.4)
            }
            Btn { id: shut; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                  label: app.mode === "settings" ? "Save & close" : "Close"; onTapped: app.close(true) }
            Btn { id: ignore; visible: app.mode === "settings"; anchors { right: shut.left; rightMargin: Math.round(app.u * 0.4); verticalCenter: parent.verticalCenter }
                  label: "Ignore"; onTapped: app.close(false) }
        }
        Rectangle { id: rule; anchors { left: parent.left; right: parent.right; top: topBar.bottom; topMargin: Math.round(app.u * 0.5) } height: app.line; color: "black" }

        Flickable {
            id: flick
            readonly property real step: Math.max(1, Math.round(height * 0.9))
            readonly property real last: Math.max(0, contentHeight - height)
            anchors { left: parent.left; right: parent.right; top: rule.bottom; bottom: foot.top; margins: app.u; topMargin: Math.round(app.u * 0.6); bottomMargin: Math.round(app.u * 0.3) }
            clip: true; contentWidth: width; contentHeight: content.height
            boundsBehavior: Flickable.StopAtBounds; flickDeceleration: 100000

            Column {
                id: content
                width: flick.width
                spacing: Math.round(app.u * 0.6)

                Text {
                    visible: app.mode !== "settings"
                    width: parent.width; text: app.body; textFormat: Text.StyledText; wrapMode: Text.Wrap
                    color: "black"; font.pixelSize: app.u; lineHeight: 1.15
                }

                Column {
                    visible: app.mode === "settings"
                    width: parent.width; spacing: Math.round(app.u * 0.6)
                    Head { text: "Source language" }
                    Flow { width: parent.width; spacing: Math.round(app.u * 0.4)
                        Repeater { model: app.langs
                            Btn { required property var modelData; label: modelData[1]
                                  on: app.cfg.from === modelData[0]; onTapped: app.set("from", modelData[0]) } } }
                    Head { text: "Target language" }
                    Flow { width: parent.width; spacing: Math.round(app.u * 0.4)
                        Repeater { model: app.langs.slice(1)
                            Btn { required property var modelData; label: modelData[1]
                                  on: app.cfg.to === modelData[0]; onTapped: app.set("to", modelData[0]) } } }
                    Head { text: "Second language" }
                    Text { width: parent.width; wrapMode: Text.Wrap; color: "black"; font.pixelSize: Math.round(app.u * 0.7)
                           text: "Translate uses it for text that is already in " + app.langName(app.cfg.to) + "." }
                    Flow { width: parent.width; spacing: Math.round(app.u * 0.4)
                        Btn { label: "None"; on: !app.cfg.second || app.cfg.second === app.cfg.to; onTapped: app.set("second", "") }
                        Repeater { model: app.langs.slice(1).filter(function(l) { return l[0] !== app.cfg.to; })
                            Btn { required property var modelData; label: modelData[1]
                                  on: app.cfg.second === modelData[0]; onTapped: app.set("second", modelData[0]) } } }
                    Head { text: "Source order" }
                    Repeater { model: app.cfg.order
                        Item {
                            id: src
                            required property string modelData
                            required property int index
                            readonly property bool usable: modelData === "claude" ? app.apiKey !== "" : modelData === "offline" ? app.offlineReady : true
                            width: parent.width; height: Math.round(app.u * 2.4)
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                opacity: src.usable ? 1 : 0.45
                                Text { text: (src.index + 1) + ". " + app.names[src.modelData]; color: "black"; font.pixelSize: app.u }
                                Text { color: "black"; font.pixelSize: Math.round(app.u * 0.7)
                                    text: src.modelData === "claude" ? (src.usable ? "API key set" : "API key missing, set it below")
                                        : src.modelData === "offline" ? (src.usable ? "Dictionary only" : "Dictionary only, download it below")
                                        : "Wiktionary, Google Translate" }
                            }
                            Row { anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: Math.round(app.u * 0.4)
                                Btn { arrow: "up"; enabled: src.index > 0; onTapped: app.move(src.modelData, -1) }
                                Btn { arrow: "down"; enabled: src.index < 2; onTapped: app.move(src.modelData, 1) }
                                Btn { width: Math.round(app.u * 3.4); enabled: src.usable; on: src.usable && app.cfg.off.indexOf(src.modelData) < 0
                                      label: on ? "On" : "Off"; onTapped: app.toggle(src.modelData) } }
                        }
                    }
                    Head { text: "Offline dictionary: " + app.langName(app.getting ? app.getLang : app.cfg.to) }
                    Row {
                        spacing: Math.round(app.u * 0.6)
                        Btn { visible: !app.getting; label: app.installed[app.cfg.to] ? "Download again" : "Download"; onTapped: app.startDownload() }
                        Btn { visible: app.getting; label: "Stop"; onTapped: app.stopDownload() }
                        Text { anchors.verticalCenter: parent.verticalCenter; color: "black"; font.pixelSize: Math.round(app.u * 0.8); text: app.getText }
                    }
                    Rectangle {
                        visible: app.getting
                        width: parent.width; height: Math.round(app.u * 0.8)
                        border.color: "black"; border.width: app.line
                        Rectangle { height: parent.height; color: "black"; width: app.getTotal ? Math.round(parent.width * app.getDone / app.getTotal) : 0 }
                    }
                    Text { visible: app.getting; width: parent.width; wrapMode: Text.Wrap; color: "black"; font.pixelSize: Math.round(app.u * 0.7)
                           text: "Keep Settings open. If the download stops, it resumes from where it was." }
                    Text { visible: Object.keys(app.installed).length > 0; width: parent.width; wrapMode: Text.Wrap; color: "black"; font.pixelSize: Math.round(app.u * 0.7)
                           text: "On this tablet: " + Object.keys(app.installed).map(function(l) { return app.langName(l); }).join(", ") + ". Switching language keeps them." }
                    Head { text: "Word list" }
                    Row {
                        spacing: Math.round(app.u * 0.6)
                        Btn { width: Math.round(app.u * 3.4); on: app.cfg.history; label: on ? "On" : "Off"; onTapped: app.set("history", !app.cfg.history) }
                        Btn { label: "Show list"; onTapped: app.showWords() }
                    }
                    Text { width: parent.width; wrapMode: Text.Wrap; color: "black"; font.pixelSize: Math.round(app.u * 0.7)
                           text: "Keeps each word you look up with Dictionary, with the date and its first meaning, in words.tsv on the tablet. Nothing is sent anywhere." }
                    Head { id: keyHead; text: "Claude API key" }
                    Row {
                        spacing: Math.round(app.u * 0.6)
                        Btn { visible: app.keyState !== "ready"; label: app.apiKey ? "Change via web page" : "Set via web page"; onTapped: app.startKeyPage() }
                        Btn { visible: app.keyState === "ready"; label: "Stop"; onTapped: app.stopKeyPage() }
                        Text { anchors.verticalCenter: parent.verticalCenter; color: "black"; font.pixelSize: Math.round(app.u * 0.8)
                               text: app.keyState === "ready" ? "Page open for 5 minutes, or until you close Settings."
                                   : app.keyNote || (app.apiKey ? "A key is set." : "No key yet.") }
                    }
                    Text { visible: app.keyState !== "ready"; width: parent.width; wrapMode: Text.Wrap; color: "black"; font.pixelSize: Math.round(app.u * 0.7)
                           text: "You type the key on a phone or computer, not on the tablet."
                    }
                    Rectangle {
                        visible: app.keyState === "ready"
                        width: parent.width; height: steps.height + app.u * 1.4
                        border.color: "black"; border.width: app.line
                        Column {
                            id: steps
                            x: app.u * 0.7; y: app.u * 0.7; width: parent.width - 2 * x; spacing: Math.round(app.u * 0.4)
                            Text { width: parent.width; wrapMode: Text.Wrap; color: "black"; font.pixelSize: Math.round(app.u * 0.9)
                                   text: "1. On a phone or computer on the same Wi-Fi, open:" }
                            Text { text: app.keyUrl; color: "black"; font.bold: true; font.pixelSize: Math.round(app.u * 1.3) }
                            Text { width: parent.width; wrapMode: Text.Wrap; color: "black"; font.pixelSize: Math.round(app.u * 0.9); text: "2. Enter this code:" }
                            Text { text: app.keyCode; color: "black"; font.bold: true; font.pixelSize: Math.round(app.u * 1.8); font.letterSpacing: app.u * 0.2 }
                            Text { width: parent.width; wrapMode: Text.Wrap; color: "black"; font.pixelSize: Math.round(app.u * 0.9)
                                   text: "3. Paste your API key (from console.anthropic.com) and save.\nThe key is not encrypted on the way: use a Wi-Fi you trust." }
                        }
                    }
                    Head { text: "Claude prompt: Translate" }
                    Box { id: boxT; enabled: app.apiKey !== ""; opacity: enabled ? 1 : 0.45 }
                    Head { text: "Claude prompt: Dictionary" }
                    Box { id: boxD; enabled: app.apiKey !== ""; opacity: enabled ? 1 : 0.45 }
                    Text { width: parent.width; wrapMode: Text.Wrap; color: "black"; font.pixelSize: Math.round(app.u * 0.7)
                           text: "{language} is replaced with the target language." }
                    Btn { label: "Reset prompts"; enabled: app.apiKey !== ""
                          onTapped: { boxT.text = app.defaults.promptTranslate; boxD.text = app.defaults.promptDictionary; } }
                }
            }
        }

        Item {
            id: foot
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Math.round(app.u * 0.6); leftMargin: app.u }
            height: Math.round(app.u * 2.2)
            Text { anchors { left: parent.left; right: pages.left; verticalCenter: parent.verticalCenter; rightMargin: app.u * 0.5 }
                   text: app.credit; textFormat: Text.PlainText; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                   color: "black"; font.pixelSize: Math.round(app.u * 0.65) }
            Btn { visible: app.kbHeight > 0; anchors { left: parent.left; verticalCenter: parent.verticalCenter } label: "Done"; onTapped: app.doneEditing() }
            Row { id: pages; anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: Math.round(app.u * 0.4)
                  visible: flick.last > 1
                Btn { arrow: "up"; enabled: flick.contentY > 1; onTapped: flick.contentY = Math.max(0, flick.contentY - flick.step) }
                Btn { arrow: "down"; enabled: flick.contentY < flick.last - 1; onTapped: flick.contentY = Math.min(flick.last, flick.contentY + flick.step) } }
        }
    }
}
