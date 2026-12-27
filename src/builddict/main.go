// builddict makes the offline dictionaries from kaikki.org's extracts of
// Wiktionary (JSON lines, gzip).
//
//	builddict SOURCES_DIR TEMP_DIR OUT_DIR
//
// SOURCES_DIR holds the extracts of the Italian, French, German, Spanish and
// Portuguese editions (it.gz, fr.gz, ...) and those of the six languages in the
// English edition (en-it.gz, en-en.gz, ...). The dictionary of a language has:
//
//   - the definitions written in that language, from its own edition;
//   - the translations into it, listed by the editions of the other languages:
//     the French edition says that "oeil" is "occhio" in Italian;
//   - the inflected forms, each leading to its base word.
//
// The choice of what to keep follows Charlie Allom's build_offline_dictionary.py.
package main

import (
	"bufio"
	"bytes"
	"compress/gzip"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"

	"remarkabledictionary/pack"
)

var codes = []string{"it", "en", "fr", "de", "es", "pt"}
var langs = map[string]bool{"it": true, "en": true, "fr": true, "de": true, "es": true, "pt": true}

// Names of the languages in each language
var names = map[string]map[string]string{
	"it": {"it": "Italiano", "en": "Inglese", "fr": "Francese", "de": "Tedesco", "es": "Spagnolo", "pt": "Portoghese"},
	"en": {"it": "Italian", "en": "English", "fr": "French", "de": "German", "es": "Spanish", "pt": "Portuguese"},
	"fr": {"it": "Italien", "en": "Anglais", "fr": "Français", "de": "Allemand", "es": "Espagnol", "pt": "Portugais"},
	"de": {"it": "Italienisch", "en": "Englisch", "fr": "Französisch", "de": "Deutsch", "es": "Spanisch", "pt": "Portugiesisch"},
	"es": {"it": "Italiano", "en": "Inglés", "fr": "Francés", "de": "Alemán", "es": "Español", "pt": "Portugués"},
	"pt": {"it": "Italiano", "en": "Inglês", "fr": "Francês", "de": "Alemão", "es": "Espanhol", "pt": "Português"},
}

// Parts of speech in each language, for the translations
var parts = map[string]map[string]string{
	"it": {"noun": "sostantivo", "verb": "verbo", "adj": "aggettivo", "adv": "avverbio", "pron": "pronome", "prep": "preposizione", "conj": "congiunzione", "intj": "interiezione", "det": "determinante", "article": "articolo", "num": "numerale", "phrase": "locuzione", "name": "nome proprio"},
	"en": {"noun": "noun", "verb": "verb", "adj": "adjective", "adv": "adverb", "pron": "pronoun", "prep": "preposition", "conj": "conjunction", "intj": "interjection", "det": "determiner", "article": "article", "num": "numeral", "phrase": "phrase", "name": "proper noun"},
	"fr": {"noun": "nom", "verb": "verbe", "adj": "adjectif", "adv": "adverbe", "pron": "pronom", "prep": "préposition", "conj": "conjonction", "intj": "interjection", "det": "déterminant", "article": "article", "num": "numéral", "phrase": "locution", "name": "nom propre"},
	"de": {"noun": "Substantiv", "verb": "Verb", "adj": "Adjektiv", "adv": "Adverb", "pron": "Pronomen", "prep": "Präposition", "conj": "Konjunktion", "intj": "Interjektion", "det": "Artikelwort", "article": "Artikel", "num": "Zahlwort", "phrase": "Wendung", "name": "Eigenname"},
	"es": {"noun": "sustantivo", "verb": "verbo", "adj": "adjetivo", "adv": "adverbio", "pron": "pronombre", "prep": "preposición", "conj": "conjunción", "intj": "interjección", "det": "determinante", "article": "artículo", "num": "numeral", "phrase": "locución", "name": "nombre propio"},
	"pt": {"noun": "substantivo", "verb": "verbo", "adj": "adjetivo", "adv": "advérbio", "pron": "pronome", "prep": "preposição", "conj": "conjunção", "intj": "interjeição", "det": "determinante", "article": "artigo", "num": "numeral", "phrase": "locução", "name": "nome próprio"},
}

type ref struct {
	Word string `json:"word"`
}
type translation struct {
	LangCode string `json:"lang_code"`
	Word     string `json:"word"`
	Sense    string `json:"sense"`
}

type item struct {
	Word     string   `json:"word"`
	LangCode string   `json:"lang_code"`
	Lang     string   `json:"lang"`
	Pos      string   `json:"pos"`
	PosTitle string   `json:"pos_title"`
	Etym     any      `json:"etymology_text"`
	Etyms    any      `json:"etymology_texts"`
	Tags     []string `json:"tags"`
	Sounds   []struct {
		Ipa  string   `json:"ipa"`
		Tags []string `json:"tags"`
	} `json:"sounds"`
	Forms []struct {
		Form string   `json:"form"`
		Tags []string `json:"tags"`
	} `json:"forms"`
	FormOf       []ref         `json:"form_of"`
	Translations []translation `json:"translations"`
	Senses       []struct {
		FormOf       []ref         `json:"form_of"`
		AltOf        []ref         `json:"alt_of"`
		Tags         []string      `json:"tags"`
		Translations []translation `json:"translations"`
		Glosses      []string      `json:"glosses"`
		Raw          []string      `json:"raw_glosses"`
		Examples     []struct {
			Text        string `json:"text"`
			English     string `json:"english"`
			Translation string `json:"translation"`
			Type        string `json:"type"`
			Ref         string `json:"ref"`
		} `json:"examples"`
	} `json:"senses"`
}

func cut(s string, n int) string {
	s = strings.Join(strings.Fields(s), " ")
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	s = string(r[:n])
	if i := strings.LastIndexByte(s, ' '); i > 0 {
		s = s[:i]
	}
	return s + "…"
}

// Italian Wiktionary has headword lines that look like meanings, such as
// "casa ( approfondimento) f sing".
var linkRe = regexp.MustCompile(`\(\s*(approfondimento|citazioni)\s*\)`)
var genderRe = regexp.MustCompile(`\s+(m|f)( e f)?( inv)?( sing| plur)?$`)

// Quotations from books and newspapers may have rights of their own, which
// Wiktionary's licence doesn't cover. They are left out: those with a source,
// and also those that only look like a quotation (a year or an author, verses,
// cuts, or simply a long text).
var yearRe = regexp.MustCompile(`\b(1[4-9]|20)\d\d\b`)
var authorRe = regexp.MustCompile(`([(\[][^()\[\]]*\p{Lu}[^()\[\]]*[)\]]|[—–]\s*\p{Lu}[^—–]{2,60})[.\s]*$`)
var cutRe = regexp.MustCompile(`…|\.\.\.|\[|[»”"]\.?\s*$`)

func quotation(text, ref, kind string, english bool) bool {
	return strings.TrimSpace(ref) != "" || (kind != "" && kind != "example") || (english && kind != "example") ||
		len([]rune(text)) > 120 || strings.Contains(text, "\n") ||
		yearRe.MatchString(text) || authorRe.MatchString(text) || cutRe.MatchString(text)
}

func has(tags []string, want ...string) bool {
	for _, t := range tags {
		for _, w := range want {
			if t == w {
				return true
			}
		}
	}
	return false
}

func etymology(v any) string {
	var lines []string
	switch x := v.(type) {
	case string:
		lines = strings.Split(x, "\n")
	case []any:
		for _, e := range x {
			if s, ok := e.(string); ok {
				lines = append(lines, s)
			}
		}
	}
	var out []string
	tree := false
	for _, l := range lines {
		l = strings.TrimSpace(l)
		if strings.HasPrefix(strings.ToLower(l), "etymology tree") {
			tree = true
			continue
		}
		if tree && len(strings.Fields(l)) < 5 {
			continue
		}
		tree = false
		if l != "" {
			out = append(out, l)
		}
	}
	return cut(strings.Join(out, " "), 320)
}

func convert(d *item) *pack.Entry {
	e := &pack.Entry{Word: d.Word, Lang: d.LangCode, Name: d.Lang, Pos: strings.ToLower(d.PosTitle)}
	if e.Pos == "" {
		e.Pos = strings.ReplaceAll(d.Pos, "_", " ")
	}
	for _, s := range d.Senses {
		g := s.Raw
		if len(g) == 0 {
			g = s.Glosses
		}
		text := ""
		for i := len(g) - 1; i >= 0 && text == ""; i-- {
			text = cut(g[i], 300)
		}
		if linkRe.MatchString(text) {
			text = strings.TrimSpace(linkRe.ReplaceAllString(text, ""))
			if genderRe.ReplaceAllString(text, "") == d.Word {
				continue
			}
		}
		if text == "" {
			continue
		}
		ex := [][]string{}
		for _, x := range s.Examples {
			if t := strings.TrimSpace(x.Text); t != "" && len(ex) < 2 && !quotation(t, x.Ref, x.Type, d.Etyms == nil && d.PosTitle == "") {
				tr := x.English
				if tr == "" {
					tr = x.Translation
				}
				ex = append(ex, []string{cut(t, 220), cut(tr, 220)})
			}
		}
		e.Senses = append(e.Senses, [2]any{text, ex})
		if len(e.Senses) == 12 {
			break
		}
	}
	if len(e.Senses) == 0 {
		return nil
	}
	for _, s := range d.Sounds {
		if s.Ipa != "" && (e.Ipa == "" || (d.LangCode == "en" && has(s.Tags, "Received-Pronunciation", "UK", "British"))) {
			e.Ipa = s.Ipa
			if has(s.Tags, "Received-Pronunciation", "UK", "British") {
				break
			}
		}
	}
	if has(d.Tags, "masculine") {
		e.Pos += ", m."
	} else if has(d.Tags, "feminine") {
		e.Pos += ", f."
	}
	if d.Pos == "noun" {
		for _, f := range d.Forms {
			if has(f.Tags, "plural") && !has(f.Tags, "genitive", "dative", "accusative", "archaic", "obsolete", "rare", "table-tags") && f.Form != "" && f.Form != "-" {
				e.Forms = "pl. " + cut(f.Form, 60)
				break
			}
		}
	}
	if e.Etym = etymology(d.Etyms); e.Etym == "" {
		e.Etym = etymology(d.Etym)
	}
	return e
}

// baseWords returns the words of which d is an inflected form.
func baseWords(d *item) []string {
	var out []string
	add := func(w string) {
		w = strings.Join(strings.Fields(w), " ")
		if w == "" || w == d.Word || len(w) > 80 || len(out) >= 4 {
			return
		}
		for _, o := range out {
			if o == w {
				return
			}
		}
		out = append(out, w)
	}
	for _, r := range d.FormOf {
		add(r.Word)
	}
	for _, s := range d.Senses {
		for _, r := range append(s.FormOf, s.AltOf...) {
			add(r.Word)
		}
		if len(s.FormOf) == 0 && len(s.AltOf) == 0 && len(s.Glosses) > 0 && (has(s.Tags, "form-of") || has(d.Tags, "form-of")) {
			// Marked as a form, but without the word: it ends the description
			f := strings.Fields(s.Glosses[len(s.Glosses)-1])
			if len(f) > 1 && len(f) < 16 {
				add(strings.Trim(f[len(f)-1], ".,;:()\"'«»“”"))
			}
		}
	}
	return out
}

// meaningful is "y" if d has a meaning of its own, besides being a form of another word.
func meaningful(d *item) string {
	for _, s := range d.Senses {
		if len(s.Glosses) > 0 && len(s.FormOf) == 0 && len(s.AltOf) == 0 && len(d.FormOf) == 0 && !has(s.Tags, "form-of") && !has(d.Tags, "form-of") {
			return "y"
		}
	}
	return "n"
}

// translated gathers the translations of d into lang, one line for each meaning.
func translated(d *item, lang string) *pack.Entry {
	all := d.Translations
	for _, s := range d.Senses {
		all = append(all, s.Translations...)
	}
	var order []string
	words := map[string][]string{}
	for _, t := range all {
		w := strings.Join(strings.Fields(t.Word), " ")
		if t.LangCode != lang || w == "" || len(w) > 120 {
			continue
		}
		k := cut(t.Sense, 90)
		if words[k] == nil {
			if len(order) == 8 {
				continue
			}
			order = append(order, k)
		}
		dup := len(words[k]) >= 6
		for _, o := range words[k] {
			dup = dup || o == w
		}
		if !dup {
			words[k] = append(words[k], w)
		}
	}
	if len(order) == 0 {
		return nil
	}
	pos := parts[lang][d.Pos]
	if pos == "" {
		pos = strings.ReplaceAll(d.Pos, "_", " ")
	}
	e := &pack.Entry{Word: d.Word, Lang: d.LangCode, Name: names[lang][d.LangCode], Pos: pos}
	for _, k := range order {
		line := strings.Join(words[k], ", ")
		if k != "" {
			line += " (" + k + ")"
		}
		e.Senses = append(e.Senses, [2]any{line, [][]string{}})
	}
	for _, s := range d.Sounds {
		if s.Ipa != "" {
			e.Ipa = s.Ipa
			break
		}
	}
	return e
}

// writer is a compressed temporary file that several sources share.
type writer struct {
	mu sync.Mutex
	f  *os.File
	z  *gzip.Writer
}

func newWriter(path string) *writer {
	f, err := os.Create(path)
	check(err)
	z, _ := gzip.NewWriterLevel(f, gzip.BestSpeed)
	return &writer{f: f, z: z}
}
func (w *writer) line(parts ...string) {
	w.mu.Lock()
	defer w.mu.Unlock()
	_, err := io.WriteString(w.z, strings.Join(parts, "\t")+"\n")
	check(err)
}
func (w *writer) close() { check(w.z.Close()); check(w.f.Close()) }

func check(err error) {
	if err != nil {
		panic(err)
	}
}

func lines(path string, do func([]byte)) {
	f, err := os.Open(path)
	check(err)
	defer f.Close()
	z, err := gzip.NewReader(bufio.NewReaderSize(f, 1<<20))
	check(err)
	r := bufio.NewReaderSize(z, 1<<20)
	for {
		line, err := r.ReadBytes('\n')
		if len(line) > 1 {
			do(line[:len(line)-1])
		}
		if err == io.EOF {
			return
		}
		check(err) // a cut file must not pass for a whole one
	}
}

func main() {
	if len(os.Args) != 4 {
		fmt.Fprintln(os.Stderr, "usage: builddict SOURCES_DIR TEMP_DIR OUT_DIR")
		os.Exit(2)
	}
	src, tmp, out := os.Args[1], os.Args[2], os.Args[3]
	defs, trs := map[string]*writer{}, map[string]*writer{}
	for _, l := range codes {
		defs[l] = newWriter(filepath.Join(tmp, l+".defs.gz"))
		trs[l] = newWriter(filepath.Join(tmp, l+".tr.gz"))
	}
	forms := newWriter(filepath.Join(tmp, "forms.gz"))
	read := func(file, edition string) {
		lines(filepath.Join(src, file), func(line []byte) {
			var d item
			// A field of an unexpected type is skipped; the rest still fills in.
			json.Unmarshal(line, &d)
			if d.Word == "" || !langs[d.LangCode] || strings.ContainsAny(d.Word, "\t\n") {
				return
			}
			k := strings.ToLower(d.Word)
			of := baseWords(&d)
			for _, b := range of {
				forms.line(k, d.LangCode, d.Word, b)
			}
			if e := convert(&d); e != nil {
				e.Of = of
				b, _ := json.Marshal(e)
				defs[edition].line(k, d.LangCode, meaningful(&d), string(b))
			}
			if d.LangCode != edition {
				return // an edition translates the words of its own language
			}
			for _, l := range codes {
				if l == edition {
					continue
				}
				if e := translated(&d, l); e != nil {
					b, _ := json.Marshal(e)
					trs[l].line(k, d.LangCode, "y", string(b))
				}
			}
		})
	}
	var wg sync.WaitGroup
	gate := make(chan bool, 3)
	for _, l := range codes {
		files := []string{"en-" + l + ".gz"}
		if l != "en" {
			files = append(files, l+".gz")
		}
		for _, f := range files {
			edition := "en"
			if f == l+".gz" {
				edition = l
			}
			wg.Add(1)
			go func() {
				defer wg.Done()
				gate <- true
				read(f, edition)
				<-gate
			}()
		}
	}
	wg.Wait()
	forms.close()
	for _, l := range codes {
		defs[l].close()
		trs[l].close()
	}
	for _, l := range codes {
		build(l, tmp, out)
	}
}

// build writes the dictionary of one language from the temporary files.
func build(lang, tmp, out string) {
	words := map[string][][]byte{}
	count := map[string]int{}
	has := map[string]bool{} // words with a meaning, not only "form of"
	known := map[string]bool{}
	total := map[string]int{}
	add := func(kind string, limit int) func([]byte) {
		return func(line []byte) {
			f := bytes.SplitN(line, []byte("\t"), 4)
			k, code := string(f[0]), string(f[1])
			n := kind + code + "\t" + k
			if count[n] >= limit {
				return
			}
			var e struct {
				Word string   `json:"w"`
				Of   []string `json:"of"`
			}
			check(json.Unmarshal(f[3], &e))
			if kind == "t" && lang == "en" && has[code+"\t"+e.Word] {
				return // the English edition already explains it in English
			}
			if string(f[2]) == "y" {
				has[code+"\t"+e.Word] = true
			}
			for _, b := range e.Of {
				known[code+"\t"+e.Word+"\t"+b] = true
			}
			count[n]++
			total[kind]++
			words[k] = append(words[k], append([]byte(nil), f[3]...))
		}
	}
	// Translations first: they answer the question at a glance
	if lang == "en" {
		lines(filepath.Join(tmp, lang+".defs.gz"), add("d", 8))
		lines(filepath.Join(tmp, lang+".tr.gz"), add("t", 4))
	} else {
		lines(filepath.Join(tmp, lang+".tr.gz"), add("t", 4))
		lines(filepath.Join(tmp, lang+".defs.gz"), add("d", 8))
	}
	lines(filepath.Join(tmp, "forms.gz"), func(line []byte) {
		f := strings.Split(string(line), "\t")
		if len(f) != 4 || !has[f[1]+"\t"+f[3]] || known[f[1]+"\t"+f[2]+"\t"+f[3]] {
			return
		}
		known[f[1]+"\t"+f[2]+"\t"+f[3]] = true
		b, _ := json.Marshal(map[string]any{"w": f[2], "lang": f[1], "of": []string{f[3]}})
		words[f[0]] = append(words[f[0]], b)
		total["f"]++
	})
	check(pack.Write(filepath.Join(out, lang+".rmdict"), words))
	b, _ := json.Marshal(map[string]any{"words": len(words), "definitions": total["d"], "translations": total["t"], "forms": total["f"]})
	check(os.WriteFile(filepath.Join(out, lang+".count"), b, 0o644))
	fmt.Println(lang, string(b))
}
