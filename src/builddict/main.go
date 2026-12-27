// builddict makes an offline dictionary from kaikki.org's extracts of
// Wiktionary (JSON lines, gzip). It reads the extracts from stdin or files.
//
//	builddict OUT.rmdict FILE.jsonl.gz... ("-" is stdin)
//
// The choice of what to keep follows Charlie Allom's build_offline_dictionary.py.
package main

import (
	"bufio"
	"compress/gzip"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"regexp"
	"strings"

	"remarkabledictionary/pack"
)

var langs = map[string]bool{"it": true, "en": true, "fr": true, "de": true, "es": true, "pt": true}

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
	Senses []struct {
		Glosses  []string `json:"glosses"`
		Raw      []string `json:"raw_glosses"`
		Examples []struct {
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

func main() {
	if len(os.Args) < 3 {
		fmt.Fprintln(os.Stderr, "usage: builddict OUT.rmdict FILE.jsonl.gz... (- is stdin)")
		os.Exit(2)
	}
	words := map[string][][]byte{}
	count := map[string]int{}
	per := map[string]int{}
	total := 0
	for _, name := range os.Args[2:] {
		var in io.Reader = os.Stdin
		if name != "-" {
			f, err := os.Open(name)
			if err != nil {
				panic(err)
			}
			in = f
		}
		z, err := gzip.NewReader(bufio.NewReaderSize(in, 1<<20))
		if err != nil {
			panic(err)
		}
		r := bufio.NewReaderSize(z, 1<<20)
		for {
			line, err := r.ReadBytes('\n')
			if len(line) > 1 {
				var d item
				// A field of an unexpected type is skipped; the rest still fills in.
				json.Unmarshal(line, &d)
				if d.Word != "" && langs[d.LangCode] && !strings.ContainsAny(d.Word, "\t\n") {
					k := strings.ToLower(d.Word)
					if n := d.LangCode + "\t" + k; count[n] < 8 {
						if e := convert(&d); e != nil {
							b, _ := json.Marshal(e)
							words[k] = append(words[k], b)
							count[n]++
							per[d.LangCode]++
							total++
						}
					}
				}
			}
			if err == io.EOF {
				break
			}
			if err != nil {
				panic(err) // a cut download must not pass for a whole dictionary
			}
		}
	}
	if err := pack.Write(os.Args[1], words); err != nil {
		panic(err)
	}
	json.NewEncoder(os.Stdout).Encode(map[string]any{"words": len(words), "entries": total, "languages": per})
}
