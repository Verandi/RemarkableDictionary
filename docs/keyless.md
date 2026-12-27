# Keyless version (no API key)

By [@yeled](https://github.com/yeled) (Charlie Allom), added in [#3](https://github.com/Verandi/RemarkableDictionary/pull/3). The version described in the [main README](../README.md) includes the same ideas and has settings and more languages. This one stays here for anyone who prefers a single file with no settings.

`3.29.1.0/dictionaryEnglish-keyless.qmd` is an alternative to the Claude API version for reMarkable software 3.29.1.0. It needs **no API key and no account**, and there is nothing to edit before installing it. The buttons, and the way you use them, are the same. It has been tested on a reMarkable Paper Pro Move with 3.29.1.0.

| Button | Uses | Notes |
|---|---|---|
| **Dictionary** | An offline copy of Wiktionary on the tablet, if installed (English and French words, built from [kaikki.org](https://kaikki.org/dictionary/)'s extracts), then [Wiktionary's REST API](https://en.wiktionary.org/api/rest_v1/) online for anything it doesn't have | Shows the whole entry in a panel over the page: every meaning, examples with translations and, from the offline copy, pronunciation, forms (plurals, French genders, verb forms) and etymology. English and French entries come first, so a French word gets its English meaning. Tries the word as selected, then in lower case, then without a French elision (`l'`, `d'`, `qu'`...), and rejoins words hyphenated across a line break. Online, if Wiktionary refuses the request, it falls back to the [Free Dictionary API](https://dictionaryapi.dev/) (English only). Without the panel files it shows a one-line summary at the bottom of the screen instead. |
| **Translate** | Google Translate's keyless web endpoint (`translate.googleapis.com`, `client=gtx`, the one browser extensions use) | Detects the language: English is translated into French, anything else into English. If Google refuses, it falls back to [MyMemory](https://mymemory.translated.net/doc/spec.php)'s anonymous API (about 5000 characters a day). |

With the offline copy installed, Dictionary works without Wi-Fi for the words it has, and only what it can't find is sent online. Translate always needs Wi-Fi, and what you select for it is sent to those services. MyMemory keeps what it translates in its translation memory, and its answers for English text are sometimes another sentence's translation, which is why it is only the fallback.

## Install

Install it **instead of** the Claude API version, under the same name: two qmd files adding the same buttons would clash. On the tablet:

```sh
cd /home/root/xovi/exthome/qt-resource-rebuilder && wget -O dictionaryEnglish.qmd https://raw.githubusercontent.com/Verandi/RemarkableDictionary/master/3.29.1.0/dictionaryEnglish-keyless.qmd
```

Or from a computer: `scp 3.29.1.0/dictionaryEnglish-keyless.qmd root@<your-tablet-ip>:/home/root/xovi/exthome/qt-resource-rebuilder/dictionaryEnglish.qmd`. Then rebuild the hashtable and start xovi: `~/xovi/rebuild_hashtable`, then `~/xovi/start`. This alone works, looking everything up online.

## The offline dictionary and the panel (optional)

A prebuilt copy is in the [dictionary-full-2026-10-01 release](https://github.com/yeled/RemarkableDictionary/releases/tag/dictionary-full-2026-10-01) of the fork it was developed in (120 MB download, 333 MB unpacked, about 470 MB on disk), and includes the panel. On the tablet, this replaces any earlier copy:

> ⚠️ The version in the main README keeps its files and dictionaries in the same folder, and this command deletes them.

```sh
rm -rf /home/root/.local/share/remarkable-dictionary; mkdir -p /home/root/.local/share && wget -qO- https://github.com/yeled/RemarkableDictionary/releases/download/dictionary-full-2026-10-01/remarkable-dictionary-full.tar.gz | tar -xzf - -C /home/root/.local/share
```

Then restart xochitl: `systemctl reset-failed xochitl; ~/xovi/start`.

The panel is the three files in `panel/`, plain QML and JavaScript that the qmd loads from the dictionary folder. `PanelView.qml` is the panel itself. To change how it looks, edit it, copy it to `/home/root/.local/share/remarkable-dictionary/` and restart xochitl; the qmd doesn't need reinstalling. To update all three on the tablet:

```sh
cd /home/root/.local/share/remarkable-dictionary && for f in Panel.qml PanelView.qml launch.js; do wget -O $f https://raw.githubusercontent.com/Verandi/RemarkableDictionary/master/panel/$f; done
```

Why three files: the qmd runs inside the text-selection popup, and xochitl tears the popup down as soon as the selection closes. Anything created in the popup's QML context stays on screen but stops working: no taps, no timers, no layout updates. So `Panel.qml`, which the qmd creates, only hands the word and entries to `launch.js`, a `.pragma library` script. `Qt.createComponent` called from such a script uses the engine's root context, which lasts as long as the app, and opens `PanelView.qml` there.

To build the offline dictionary yourself, download kaikki.org's English and French extracts of English Wiktionary (`kaikki.org-dictionary-English.jsonl.gz`, about 530 MB, and `kaikki.org-dictionary-French.jsonl.gz`, about 60 MB, from [kaikki.org/dictionary/English](https://kaikki.org/dictionary/English/) and [.../French](https://kaikki.org/dictionary/French/)), then build and copy:

```sh
python3 -I tools/build_offline_dictionary.py build/remarkable-dictionary \
    kaikki.org-dictionary-English.jsonl.gz kaikki.org-dictionary-French.jsonl.gz
tar -C build -czf - remarkable-dictionary | \
    ssh root@<your-tablet-ip> 'mkdir -p /home/root/.local/share && tar -C /home/root/.local/share -xzf -'
```

It keeps up to 12 meanings of each Wiktionary entry, two examples per meaning, pronunciation, main forms and etymology, in 65,536 small QML files in 256 folders, which the qmd loads one at a time. The build copies the panel's files and an `ATTRIBUTION.txt` in too. The data is Wiktionary's, under CC BY-SA 4.0 and the GFDL, so it isn't in this repository.

Debug lines go to the journal: `journalctl -u xochitl | grep '\[dict\]'`.
