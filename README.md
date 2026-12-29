# RemarkableDictionary

Select a word or a sentence in a book on your reMarkable, and look it up or translate it without leaving the page. Answers come from Claude, from dictionaries stored on the tablet, or from free online services, in the order you choose.

> **Works on** reMarkable Paper Pro and Paper Pro Move with software **3.29.1.0**. It has been tested on a Paper Pro Move. For other tablets and versions, see [Older software](#older-software).

## Credits

This project stands on other people's work:

- [**@asivery**](https://github.com/asivery): [xovi](https://github.com/asivery/xovi), [qt-resource-rebuilder and qt-command-executor](https://github.com/asivery/rm-xovi-extensions), which make extensions like this possible.
- [**@yeled**](https://github.com/yeled) (Charlie Allom): the idea of a version without an API key, the full-entry panel and the way it stays open, and the first offline dictionary builder ([#3](https://github.com/Verandi/RemarkableDictionary/pull/3)).
- [**@NatalieElizabeth**](https://github.com/NatalieElizabeth): the port to software 3.29 ([#2](https://github.com/Verandi/RemarkableDictionary/pull/2)).
- [**@rmitchellscott**](https://github.com/rmitchellscott): [xovi-tripletap](https://github.com/rmitchellscott/xovi-tripletap), [xovi-qmd-extensions](https://github.com/rmitchellscott/xovi-qmd-extensions), and [rm-shot](https://github.com/rmitchellscott/rm-shot), used for the screenshots below.
- The contributors of [**Wiktionary**](https://www.wiktionary.org/), who wrote the dictionaries, and [**kaikki.org**](https://kaikki.org/) (Tatu Ylonen's Wiktextract), which makes them readable by programs.
- [remarkable.guide](https://remarkable.guide), the community documentation.

## Support

If you find this useful, you can [☕ **buy me a coffee with PayPal**](https://paypal.me/ansferRem). Thank you!

---

## How it works

### Select, then tap

Select some text in a PDF or EPUB. The menu has three new buttons: **Translate**, **Dictionary** and the settings gear.

<p align="center"><img src="images/menu.png" width="420" alt="The selection menu, with Translate, Dictionary and the settings gear"></p>

| Translate | Dictionary |
|:---:|:---:|
| <img src="images/translate.png" width="400" alt="A sentence translated from French into English"> | <img src="images/dictionary.png" width="400" alt="The meaning, etymology and a curiosity about a French word"> |

### Settings

<p align="center"><img src="images/settings.png" width="480" alt="The settings: languages, source order, offline dictionary, API key and prompts"></p>

- **Languages:** Italian, English, French, German, Spanish and Portuguese. The source language can be detected automatically.
- **Second language:** Translate puts text that is already in the target language into this one instead. With English as the target and French as the second language, French text becomes English and English text becomes French, so you can read both without changing the settings. **None** keeps everything in the target language.
- **Source order:** if the first source has no answer, the next one is tried. Any source can be turned off.
- **Word list:** when it is on, every word you look up with Dictionary is added to `words.tsv` in `/home/root/.config/remarkable-dictionary/`, with the date, its language and its first meaning, followed for an inflected form such as *beguiled* by the first meaning of its base word (tab-separated, so it opens in a spreadsheet). **Show list** shows the words on the tablet, newest first, and saves the settings first. The list stays on the tablet. It is off until you turn it on.
- **Prompts:** you can rewrite what Claude is asked. `{language}` becomes the target language.
- **Save & close** keeps your changes, and so does tapping outside the window. **Ignore** discards them.

| Source | Dictionary | Translate | Needs |
|---|---|---|---|
| **Claude** | ✅ | ✅ | Wi-Fi and an [API key](https://console.anthropic.com), which is paid by use |
| **Offline** | ✅ | – | A downloaded dictionary |
| **Online** | ✅ Google Translate and Wiktionary | ✅ Google Translate, then MyMemory | Wi-Fi |

### Offline dictionaries

Choose the target language and tap **Download**. Each language is a separate file, from 25 to 148 MB, and stays on the tablet when you switch to another. **Download again** replaces it with the current one.

Plurals, feminines and conjugated verbs lead to their base word: look up *toutes* and you get the meaning of *tout*. If you always read in the same language, choose it as the source language: with **Auto**, a word that exists in several languages shows them all.

| Downloading | Looking a word up offline |
|:---:|:---:|
| <img src="images/download.png" width="400" alt="An offline dictionary being downloaded, with a progress bar"> | <img src="images/offline.png" width="400" alt="A word found in the offline dictionary"> |

### Claude API key

The key is optional: without it, the other two sources still work. You don't type it on the tablet. Tap **Set via web page**, open the address shown on a phone or computer on the same Wi-Fi, and enter the code and your key.

<p align="center"><img src="images/api-key.png" width="760" alt="The address and code on the tablet, and the page on a phone"></p>

The page closes after the key is saved, after five wrong codes, or after five minutes. The key is checked with Claude and stored only on the tablet. It isn't encrypted on its way there, so use a Wi-Fi you trust.

### Privacy

The text you select is sent only to the source that answers, and to any that were tried before it: Anthropic for Claude, and Google, Wiktionary or MyMemory for Online. Offline sends nothing. The Google Translate address used here isn't an official service and could stop working.

---

## Installation

### What you need first

| | |
|---|---|
| **Tablet** | reMarkable Paper Pro or Paper Pro Move, software 3.29.1.0 |
| **SSH access** | On these models it needs [developer mode](https://remarkable.guide/guide/access/ssh.html). ⚠️ **Turning it on erases the tablet**, so sync your files first |
| **[xovi](https://github.com/asivery/rm-xovi-extensions)** | With **qt-resource-rebuilder** `pre-v20` or later, and the hashtable built with `~/xovi/rebuild_hashtable` |
| **[xovi-tripletap](https://github.com/rmitchellscott/xovi-tripletap)** | Starts xovi again after a reboot |
| **qt-command-executor** | Part of [rm-xovi-extensions](https://github.com/asivery/rm-xovi-extensions/releases). The installer adds it if it's missing |

### With the installer

You need Python 3.8 or later and `ssh`, which macOS, Linux and Windows 10 or later already have. Nothing else has to be installed on the computer.

1. [Download this repository](https://github.com/Verandi/RemarkableDictionary/archive/refs/heads/master.zip) and unpack it.
2. Open a terminal in its folder and run the installer with the address of the tablet:

   ```sh
   python3 install.py 192.168.1.50
   ```

   On Windows, use `py` instead of `python3`. Over USB, the address is `10.11.99.1`.
3. Type the tablet's password when `ssh` asks for it. The installer never sees it.

<p align="center"><img src="images/installer.png" width="760" alt="The installer checking the tablet and installing the extension"></p>

If something is missing, the installer says what and changes nothing. If the interface doesn't start afterwards, it puts back what was there.

| Command | What it does |
|---|---|
| `python3 install.py --check ADDRESS` | Only checks the tablet |
| `python3 install.py --uninstall ADDRESS` | Removes the extension and restores the previous one, if there was one |
| `python3 install.py --no-autostart-check ADDRESS` | Installs without xovi-tripletap, if you start xovi another way |

**Upgrading from an earlier version?** Just run the installer. It recognises the old extension whatever its file is called, moves it to `~/xovi/remarkable-dictionary-backup/` and copies your API key, so you don't have to enter it again. Prompts you had changed inside the file aren't copied: you can paste them in Settings.

### By hand

Run the first two steps on the computer, in the folder of this repository, with your tablet's address.

1. Copy the files:

   ```sh
   ssh root@192.168.1.50 'mkdir -p ~/.local/share/remarkable-dictionary ~/.config/remarkable-dictionary && chmod 700 ~/.config/remarkable-dictionary'
   scp payload/app/* root@192.168.1.50:/home/root/.local/share/remarkable-dictionary/
   scp payload/dictionarySettings.qmd root@192.168.1.50:/home/root/
   ```

2. Connect to the tablet:

   ```sh
   ssh root@192.168.1.50
   ```

3. Check that the extension fits your software version. **If this prints an error, stop here**: installing it anyway would crash the interface.

   ```sh
   cd ~/xovi/exthome/qt-resource-rebuilder
   chmod 755 ~/.local/share/remarkable-dictionary/rmdict
   ~/.local/share/remarkable-dictionary/rmdict check-qmd hashtab ~/dictionarySettings.qmd && echo OK
   ```

4. Move any earlier version of this extension out of the way. Two that add the same buttons would clash.

   ```sh
   mkdir -p -m 700 ~/xovi/remarkable-dictionary-backup
   grep -lE 'glyph(Dictionary|Translate)([^A-Za-z]|$)' *.qmd | while read -r f; do mv "$f" ~/xovi/remarkable-dictionary-backup/; done
   ```

5. Install qt-command-executor if you don't have it, then the extension:

   ```sh
   [ -f ~/xovi/extensions.d/qt-command-executor.so ] || ~/.local/share/remarkable-dictionary/rmdict get-executor ~/xovi/extensions.d/qt-command-executor.so
   mv ~/dictionarySettings.qmd .
   ```

6. Restart the interface. The first line stops the tablet from rebooting if the interface crashes while it closes, and lasts until the next reboot.

   ```sh
   systemctl mask --runtime rm-emergency.service
   systemctl reset-failed xochitl
   ~/xovi/start
   ```

### After a software update

An update of the tablet can remove xovi's automatic start and change the names the extension relies on. Set up xovi-tripletap again, run `~/xovi/rebuild_hashtable`, and then the installer: it checks whether the extension fits the new version before touching anything. Your settings, key and dictionaries are kept.

### If something goes wrong

- **The buttons don't appear:** start xovi with a triple tap on the power button, or with `~/xovi/start`.
- **Selecting text:** use the selection tool, and press and hold before dragging. It works on text in PDFs and EPUBs, not on handwriting.
- **Messages from the extension:** `journalctl -u xochitl | grep '\[dict\]'`

---

## Older software

The earlier versions of the extension, each in a single file, are still here:

| Software | File |
|---|---|
| 3.25.1.1 | `3.25.1.1/dictionaryEnglish.qmd` |
| 3.27.x and 3.28.x | `3.27.X.X/dictionaryEnglish.qmd` |
| 3.29.1.0 | `3.29.1.0/dictionaryEnglish.qmd` |
| 3.29.1.0, without an API key | `3.29.1.0/dictionaryEnglish-keyless.qmd`, by @yeled: see [its own page](docs/keyless.md) |

Except for the one without a key, replace both `YOUR_ANTHROPIC_API_KEY` with your key, copy the file to `/home/root/xovi/exthome/qt-resource-rebuilder/`, then run `~/xovi/rebuild_hashtable` and `~/xovi/start`. On software before 3.29, text selection also needs `GlyphSelection=true` under `[Experimental]` in `/home/root/.config/remarkable/xochitl.conf`. The file without hashed names, for porting to other versions, is `original/original.qmd`.

## Building it yourself

`rmdict`, the program that runs on the tablet, and `builddict`, which makes the dictionaries from kaikki.org's data, are in `src/` and need Go 1.23 or later:

```sh
cd src
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -trimpath -ldflags='-s -w' -o ../payload/app/rmdict ./rmdict
go build -o ../builddict ./builddict
```

The comment at the top of `src/builddict/main.go` lists the files it needs.

## Licence

The code is under the [MIT licence](LICENSE). The [dictionaries](https://github.com/Verandi/RemarkableDictionary/releases/tag/dictionaries-2) are from Wiktionary and are under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The page in the screenshots is from *Le comte de Monte-Cristo* by Alexandre Dumas, in the public domain.

reMarkable, Claude, Google Translate and Wiktionary are trademarks of their owners, who aren't involved in this project.
