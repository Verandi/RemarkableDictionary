# reMarkable Dictionary & Translate Extension

Adds two buttons — **Dictionary** and **Translate** — to the text selection popup menu in reMarkable's xochitl interface. When you select a word or phrase, you can instantly get its definition or an English translation, powered by the [Anthropic Claude API](https://www.anthropic.com/api).

> ✅ **Tested on reMarkable software 3.27.x.x, 3.28.0.172 and 3.29.1.0.** Pick the folder that matches your version:
> - **3.27.x / 3.28.x** → `3.27.X.X/dictionaryEnglish.qmd` (works on 3.28 without changes)
> - **3.29.x** → `3.29.1.0/dictionaryEnglish.qmd` — thanks to [@NatalieElizabeth](https://github.com/NatalieElizabeth) for the 3.29 port ([#2](https://github.com/Verandi/RemarkableDictionary/pull/2))
>
> **3.29 notes:** `GlyphSelectionHandler.qml` was renamed to `PdfTextSelectionHandler.qml`, and the selection now closes after each request. `GlyphSelection` no longer exists in 3.29's experimental settings, so the `xochitl.conf` step can be skipped. The xovi stack notes below for 3.28 apply to 3.29 as well: qt-resource-rebuilder `pre-v20` and AppLoad v0.6.0 work on 3.29.1.0, remember to rebuild the hashtable after updating, and check your other `.qmd` extensions (some 3.28 ones fail on 3.29). To select text, use the selection tool in Select mode and **press and hold before dragging** (a quick drag does a normal lasso selection).

> [!IMPORTANT]
> **Updating to 3.28 or 3.29? Read this first.** Use the qmd file for your version (see above); the xovi stack around it also needs attention:
>
> 1. **Update qt-resource-rebuilder to `pre-v20` or newer** ([rm-xovi-extensions releases](https://github.com/asivery/rm-xovi-extensions/releases)). With v19 xochitl crashes on startup. After replacing `qt-resource-rebuilder.so`, run `~/xovi/rebuild_hashtable` again.
> 2. **AppLoad v0.5.x is not compatible with 3.28** — xochitl aborts with `Couldn't resolve the hashed identifier ... required by AppLoad hooks in main UI`. Update it to [v0.6.0 or newer](https://github.com/asivery/rm-appload/releases) or move `appload.so` out of `~/xovi/extensions.d/`.
> 3. **Other `.qmd` extensions built for 3.27 may crash xochitl** (e.g. `Cannot resolve hash ... required by <file>.qmd`). Check `journalctl -u xochitl` and remove or update the offending files.
> 4. **On 3.28, restarting xochitl can crash it on shutdown**, which triggers reMarkable's emergency service and **reboots the tablet** (losing xovi). `~/xovi/start` and `~/xovi/rebuild_hashtable` both restart xochitl. Workarounds: use [xovi-tripletap v1.1.1+](https://github.com/rmitchellscott/xovi-tripletap) (waits for xochitl to be idle before restarting), and/or run `systemctl mask --runtime rm-emergency.service` before `~/xovi/start` (the mask lasts only until the next reboot).
> 5. If xochitl hits systemd's start limit after several failed attempts, run `systemctl reset-failed xochitl` before trying again.


> ⚠️ **Feel free to take this file and adapt it for other reMarkable software versions!**
> 
> ⚠️ **The original file (without hash pointers) is in the "original" folder.**

---

## Demo




https://github.com/user-attachments/assets/9d243f81-da7b-46fb-bb31-a14b40fdfbde






---

## Screenshots

|  |  |  |
|:---:|:---:|:---:|
| ![Popup](images/1.png) | ![Popup](images/2.png) | ![Popup](images/3.png) |


---

## How It Works

This extension uses the [xovi](https://github.com/asivery/xovi) framework and its [qt-resource-rebuilder](https://github.com/asivery/rm-xovi-extensions/tree/master/qt-resource-rebuilder) plugin to inject new buttons into xochitl's text selection menu.

When you select text and tap **Dictionary** or **Translate**, the tablet sends the selected text to the Anthropic Claude API (`claude-haiku-4-5`) over Wi-Fi and displays the result directly on screen.

- **Dictionary**: returns a concise definition (max ~300 characters)
- **Translate**: translates the selected text into English

---

## Prerequisites

1. **reMarkable software version 3.27.x.x, 3.28.x.x or 3.29.x.x** (see the version notes at the top)
2. **SSH access** to your reMarkable (via USB or Wi-Fi)
3. **xovi** installed on the device
4. **qt-resource-rebuilder** xovi extension installed
5. An **Anthropic API key** — see below for how to get one
6. **Wi-Fi** enabled on your reMarkable during use

---

## Getting an Anthropic API Key

1. Go to [console.anthropic.com](https://console.anthropic.com) and create an account (or log in).
2. In the left sidebar, click **API Keys**.
3. Click **Create Key**, give it a name (e.g. `remarkable-dictionary`), and confirm.
4. **Copy the key immediately** — it won't be shown again.
5. Store it somewhere safe (e.g. a password manager).


---

## Installation

Follow the section below that matches your situation: **"xovi already installed"** if you already have xovi (and qt-resource-rebuilder) set up on your device, or **"xovi not installed"** for the full setup from scratch.

### xovi already installed

#### Step 1 — Add your API key to the QMD file

Open `3.27.X.X/dictionaryEnglish.qmd` (or `3.29.1.0/dictionaryEnglish.qmd` on 3.29) in a text editor and replace **both** occurrences of `YOUR_ANTHROPIC_API_KEY` with your actual Anthropic API key:

```
xhr.setRequestHeader("x-api-key", "YOUR_ANTHROPIC_API_KEY");
```

→ becomes:

```
xhr.setRequestHeader("x-api-key", "sk-ant-api03-...");
```

#### Step 2 — Copy the QMD file to the tablet

Transfer the modified `.qmd` file to the qt-resource-rebuilder directory via SSH (replace `<your-tablet-ip>` with your device's IP address):

```sh
scp 3.27.X.X/dictionaryEnglish.qmd root@<your-tablet-ip>:/home/root/xovi/exthome/qt-resource-rebuilder/
```

Or if you're already in an SSH session on the device, copy it from wherever you transferred it:

```sh
cp /path/to/dictionaryEnglish.qmd /home/root/xovi/exthome/qt-resource-rebuilder/
```

#### Step 3 — Rebuild the hashtable

```sh
# On your reMarkable (via SSH)
~/xovi/rebuild_hashtable
```

#### Step 4 — Start xovi

```sh
~/xovi/start
```

### xovi not installed

#### Step 1 — Install xovi

Follow the [official xovi installation instructions](https://github.com/asivery/rm-xovi-extensions?tab=readme-ov-file#to-install-xovi). The quickest method if you have [Vellum](https://remarkable.guide/guide/software/vellum.html) installed is:

```sh
vellum add xovi
```

Or install manually via SSH by following the instructions in the xovi repository.

#### Step 2 — Install qt-resource-rebuilder

The qt-resource-rebuilder is the xovi plugin that loads `.qmd` extension files. Install it by copying the `qt-resource-rebuilder.xovi` file to the xovi extensions directory:

```sh
# On your reMarkable (via SSH)
cp qt-resource-rebuilder.xovi /home/root/xovi/extensions/
```

Refer to the [qt-resource-rebuilder README](https://github.com/asivery/rm-xovi-extensions/tree/master/qt-resource-rebuilder) for full details.

#### Step 3 — Enable GlyphSelection in xochitl.conf

To enable text selection, you must enable `GlyphSelection` in the xochitl configuration file.

Connect via SSH and edit the file:

```sh
# File location:
/home/root/.config/remarkable/xochitl.conf
```

Find or add the following line in the `[General]` section:

```ini
[Experimental]
GlyphSelection=true
```


#### Step 4 — Add your API key to the QMD file

Open `3.27.X.X/dictionaryEnglish.qmd` (or `3.29.1.0/dictionaryEnglish.qmd` on 3.29) in a text editor and replace **both** occurrences of `YOUR_ANTHROPIC_API_KEY` with your actual Anthropic API key:

```
xhr.setRequestHeader("x-api-key", "YOUR_ANTHROPIC_API_KEY");
```

→ becomes:

```
xhr.setRequestHeader("x-api-key", "sk-ant-api03-...");
```


#### Step 5 — Copy the QMD file to the tablet

Transfer the modified `.qmd` file to the qt-resource-rebuilder directory via SSH (replace `<your-tablet-ip>` with your device's IP address):

```sh
scp 3.27.X.X/dictionaryEnglish.qmd root@<your-tablet-ip>:/home/root/xovi/exthome/qt-resource-rebuilder/
```

Or if you're already in an SSH session on the device, copy it from wherever you transferred it:

```sh
cp /path/to/dictionaryEnglish.qmd /home/root/xovi/exthome/qt-resource-rebuilder/
```

#### Step 6 — Restart xovi and xochitl

```sh
# Restart xovi
~/xovi/start

# Then restart xochitl to apply xochitl.conf changes
systemctl restart xochitl
```

---

## Usage

1. Open any document (PDF, notebook, etc.) on your reMarkable.
2. Select a word, or drag to select a phrase.
3. The text selection popup will appear with the new **Dictionary** and **Translate** buttons.
4. Tap **Dictionary** to get the definition, or **Translate** to get an English translation.
5. A "Processing…" message appears while the request is in progress.
6. The result is shown inline. Tap **Close** to dismiss it.

> **Wi-Fi must be enabled** for the API call to succeed. If you see "Network error", check your connection. If you see "401 Unauthorized", check the YOUR_ANTHROPIC_API_KEY value in the qmd file. 

---


---

## Credits & References

- [xovi](https://github.com/asivery/xovi) by [@asivery](https://github.com/asivery) — the extension framework
- [rm-xovi-extensions](https://github.com/asivery/rm-xovi-extensions) — qt-resource-rebuilder and other extensions
- [xovi-qmd-extensions](https://github.com/rmitchellscott/xovi-qmd-extensions) — community QMD extensions
- [remarkable.guide](https://remarkable.guide) — community documentation

---

## License

MIT
