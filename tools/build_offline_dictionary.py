#!/usr/bin/env python3
"""Build the offline dictionary that 3.29.1.0/dictionaryEnglish-keyless.qmd reads.

    python3 -I tools/build_offline_dictionary.py OUT_DIR \\
        kaikki.org-dictionary-English.jsonl.gz kaikki.org-dictionary-French.jsonl.gz

The inputs are kaikki.org's extracts of English Wiktionary, one per language
(https://kaikki.org/dictionary/English/ and .../French/, the .jsonl.gz
"all word senses" downloads). Give English first: a word's English entries
are shown before its French ones.

OUT_DIR gets 65536 small QML files in 256 folders, xx/xxxx.qml, plus the
panel (the files in panel/) and ATTRIBUTION.txt. Each file is a QtObject whose
property d maps a word, exactly as Wiktionary spells it, to its entries:

    [language code, part of speech, pronunciation, forms, etymology, senses]

where senses is a list of [meaning] or [meaning, examples], and examples a
list of [text] or [text, English translation]. A word lives in the file named
by the FNV-1a hash of its lower-case form (over UTF-16 code units) modulo
65536, in four hex digits: the same function as shard() in the qmd, so "Pain"
and "pain" share a file.

Copy OUT_DIR to the tablet as /home/root/.local/share/remarkable-dictionary/.
The data is Wiktionary's, under CC BY-SA 4.0 and the GFDL.
"""
import gzip
import json
import os
import shutil
import sys

# The panel: Panel.qml is what the mod loads; it opens PanelView.qml through launch.js.
PANEL_FILES = ("Panel.qml", "PanelView.qml", "launch.js")
SHARDS = 65536
MAX_ENTRIES = 6       # per word and language
MAX_SENSES = 12       # per entry
MAX_EXAMPLES = 2      # per sense
MAX_GLOSS = 300       # characters
MAX_EXAMPLE = 220
MAX_ETYMOLOGY = 320

POS = {
    "adj": "adjective", "adv": "adverb", "name": "proper noun",
    "intj": "interjection", "prep": "preposition", "pron": "pronoun",
    "prep_phrase": "prepositional phrase", "num": "numeral",
    "conj": "conjunction", "det": "determiner", "punct": "punctuation",
    "postp": "postposition", "abbrev": "abbreviation",
}
GENDER = {"masculine": "m", "feminine": "f"}
SKIP_FORM_TAGS = {"table-tags", "inflection-template", "canonical", "romanization",
                  "class", "obsolete", "archaic", "dated", "rare", "nonstandard"}

ATTRIBUTION = """Offline dictionary for the keyless RemarkableDictionary mod
https://github.com/Verandi/RemarkableDictionary (tools/build_offline_dictionary.py)

The entries are from English Wiktionary (https://en.wiktionary.org/), as
extracted by kaikki.org (https://kaikki.org/dictionary/, wiktextract by
Tatu Ylonen): meanings, up to two examples each, pronunciation, main forms
and etymology, cut to length.

Wiktionary's text is available under the Creative Commons
Attribution-ShareAlike 4.0 licence (https://creativecommons.org/licenses/by-sa/4.0/)
and the GNU Free Documentation License; this derived data is shared under
CC BY-SA 4.0 too. Authors: the Wiktionary contributors, listed in each
page's history at en.wiktionary.org.
"""


def shard(key):
    """FNV-1a, 32 bit, over the UTF-16 code units of key (as JavaScript sees it)."""
    h = 0x811C9DC5
    units = key.encode("utf-16-le")
    for i in range(0, len(units), 2):
        h ^= units[i] | units[i + 1] << 8
        h = (h * 0x01000193) & 0xFFFFFFFF
    return "%04x" % (h % SHARDS)


def cut(text, n):
    text = " ".join(str(text).split())
    if len(text) <= n:
        return text
    return text[:n].rsplit(" ", 1)[0] + "…"


def pronunciation(d):
    ipas = [(s.get("ipa"), s.get("tags", [])) for s in d.get("sounds", []) if s.get("ipa")]
    if not ipas:
        return ""
    if d.get("lang_code") == "en":
        for ipa, tags in ipas:
            if any(t in ("Received-Pronunciation", "UK", "British") for t in tags):
                return ipa
    return ipas[0][0]


def form(d, *want, without=()):
    """The first form whose tags include all of want and none of without."""
    for f in d.get("forms", []):
        tags = set(f.get("tags", []))
        word = f.get("form", "")
        if not word or word == "-" or tags & SKIP_FORM_TAGS or tags & set(without):
            continue
        if set(want) <= tags:
            return word
    return ""


def forms(d):
    lang, pos = d.get("lang_code"), d.get("pos")
    parts = []
    if pos == "noun":
        pl = form(d, "plural")
        if pl:
            parts.append("pl. " + pl)
    elif pos == "adj" and lang == "fr":
        for label, want, without in (("f.", ("feminine",), ("plural",)),
                                     ("m. pl.", ("masculine", "plural"), ()),
                                     ("f. pl.", ("feminine", "plural"), ())):
            f = form(d, *want, without=without)
            if f:
                parts.append(label + " " + f)
    elif pos == "adj" and lang == "en":
        for label, want in (("comp.", "comparative"), ("sup.", "superlative")):
            f = form(d, want)
            if f:
                parts.append(label + " " + f)
    elif pos == "verb" and lang == "en":
        seen = []
        for want in (("present", "singular", "third-person"), ("participle", "present"),
                     ("past",), ("participle", "past")):
            f = form(d, *want, without=() if "participle" in want else ("participle",))
            if f and f not in seen:
                seen.append(f)
        parts.append(", ".join(seen)) if seen else None
    elif pos == "verb" and lang == "fr":
        for label, want in (("aux.", ("auxiliary",)), ("pp.", ("participle", "past")),
                            ("ppr.", ("participle", "present"))):
            f = form(d, *want)
            if f:
                parts.append(label + " " + f)
    return " · ".join(p for p in parts if p)


def etymology(d):
    """The etymology's prose, without the "Etymology tree" lists of ancestors.

    Each tree is one ancestor per line and ends with the word itself
    ("English set"); prose follows. Where that last line is missing, the
    tree is taken to end at the first line of five words or more.
    """
    lines = [l.strip() for l in (d.get("etymology_text") or "").split("\n") if l.strip()]
    end = "%s %s" % (d.get("lang", ""), d.get("word", ""))
    out, tree = [], False
    for line in lines:
        if line.lower().startswith("etymology tree"):
            tree = True
            continue
        if tree:
            if line == end:
                tree = False
                continue
            if len(line.split()) < 5:
                continue
            tree = False
        out.append(line)
    return cut(" ".join(out), MAX_ETYMOLOGY) if out else ""


def examples(sense):
    out = []
    picked = sorted(sense.get("examples", []), key=lambda e: e.get("type") != "example")
    for e in picked:
        text = e.get("text", "")
        if not text.strip() or len(text) > MAX_EXAMPLE * 2:
            continue
        tr = e.get("english") or e.get("translation") or ""
        out.append([cut(text, MAX_EXAMPLE), cut(tr, MAX_EXAMPLE)] if tr else [cut(text, MAX_EXAMPLE)])
        if len(out) == MAX_EXAMPLES:
            break
    return out


def entry(d):
    """One Wiktionary entry as a row, or None if it has no meanings."""
    senses = []
    first_tags = []
    for sense in d.get("senses", []):
        glosses = [g for g in (sense.get("raw_glosses") or sense.get("glosses") or []) if g and g.strip()]
        if not glosses:
            continue
        if not senses:
            first_tags = sense.get("tags", [])
        ex = examples(sense)
        senses.append([cut(glosses[-1], MAX_GLOSS), ex] if ex else [cut(glosses[-1], MAX_GLOSS)])
        if len(senses) == MAX_SENSES:
            break
    if not senses:
        return None
    pos = POS.get(d.get("pos", ""), d.get("pos", "").replace("_", " "))
    if d.get("lang_code") == "fr" and d.get("pos") == "noun":
        genders = [GENDER[t] for t in list(d.get("tags", [])) + list(first_tags) if t in GENDER]
        if genders:
            pos += ", " + "/".join(dict.fromkeys(genders))
    return [d["lang_code"], pos, pronunciation(d), forms(d), etymology(d), senses]


def main(out_dir, *inputs):
    words = {}
    for path in inputs:
        with gzip.open(path, "rt", encoding="utf-8") as f:
            for line in f:
                d = json.loads(line)
                word = d.get("word")
                if not word or word == "__proto__" or d.get("lang_code") not in ("en", "fr"):
                    continue
                e = entry(d)
                if not e:
                    continue
                rows = words.setdefault(word, [])
                if sum(1 for r in rows if r[0] == e[0]) < MAX_ENTRIES and e not in rows:
                    rows.append(e)
    shards = {}
    for word, rows in words.items():
        shards.setdefault(shard(word.lower()), {})[word] = rows
    if os.path.isdir(out_dir):
        shutil.rmtree(out_dir)
    total = 0
    biggest = 0
    for i in range(SHARDS):
        name = "%04x" % i
        os.makedirs(os.path.join(out_dir, name[:2]), exist_ok=True)
        body = json.dumps(shards.get(name, {}), ensure_ascii=False, separators=(",", ":"))
        text = "import QtQml\nQtObject { property var d: (" + body + ") }\n"
        data = text.encode("utf-8")
        with open(os.path.join(out_dir, name[:2], name + ".qml"), "wb") as f:
            f.write(data)
        total += len(data)
        biggest = max(biggest, len(data))
    here = os.path.dirname(os.path.abspath(__file__))
    for name in PANEL_FILES:
        shutil.copy(os.path.join(here, os.pardir, "panel", name), os.path.join(out_dir, name))
    with open(os.path.join(out_dir, "ATTRIBUTION.txt"), "w", encoding="utf-8") as f:
        f.write(ATTRIBUTION)
    print(f"{len(words)} words in {SHARDS} files, {total / 1e6:.0f} MB; biggest file {biggest / 1e3:.0f} kB")


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
