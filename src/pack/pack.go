// Package pack reads and writes the offline dictionaries: one file per
// language, made of compressed blocks of entries sorted by lower-case word,
// followed by an index of the first word of each block.
package pack

import (
	"bufio"
	"bytes"
	"compress/flate"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"sort"
	"strings"
)

const Magic = "RMDICT1\n"
const blockSize = 32 << 10
const maxBlock = 64 << 20

// Entry is one dictionary entry. Senses are [meaning, [[example, translation], ...]].
type Entry struct {
	Word   string   `json:"w"`
	Lang   string   `json:"lang"`
	Name   string   `json:"name"`
	Pos    string   `json:"pos"`
	Ipa    string   `json:"ipa,omitempty"`
	Forms  string   `json:"forms,omitempty"`
	Etym   string   `json:"etym,omitempty"`
	Senses [][2]any `json:"senses"`
}

type block struct {
	Key string `json:"k"`
	Off int64  `json:"o"`
	Len int64  `json:"n"`
}

// Write stores entries (already encoded, by lower-case word) in path.
func Write(path string, words map[string][][]byte) error {
	keys := make([]string, 0, len(words))
	for k := range words {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	f, err := os.Create(path)
	if err != nil {
		return err
	}
	defer f.Close()
	w := bufio.NewWriterSize(f, 1<<20)
	w.WriteString(Magic)
	off := int64(len(Magic))
	var index []block
	var buf, z bytes.Buffer
	first := ""
	flush := func() error {
		if buf.Len() == 0 {
			return nil
		}
		z.Reset()
		c, _ := flate.NewWriter(&z, flate.BestCompression)
		c.Write(buf.Bytes())
		c.Close()
		index = append(index, block{first, off, int64(z.Len())})
		off += int64(z.Len())
		buf.Reset()
		_, err := w.Write(z.Bytes())
		return err
	}
	for _, k := range keys {
		if buf.Len() == 0 {
			first = k
		}
		fmt.Fprintf(&buf, "%s\t[%s]\n", k, bytes.Join(words[k], []byte(",")))
		if buf.Len() >= blockSize {
			if err := flush(); err != nil {
				return err
			}
		}
	}
	if err := flush(); err != nil {
		return err
	}
	z.Reset()
	c, _ := flate.NewWriter(&z, flate.BestCompression)
	if err := json.NewEncoder(c).Encode(index); err != nil {
		return err
	}
	c.Close()
	w.Write(z.Bytes())
	var tail [8]byte
	binary.BigEndian.PutUint64(tail[:], uint64(off))
	w.Write(tail[:])
	w.WriteString(Magic)
	if err := w.Flush(); err != nil {
		return err
	}
	return f.Close()
}

type File struct {
	f     *os.File
	index []block
}

func Open(path string) (*File, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	bad := func() (*File, error) { f.Close(); return nil, errors.New("not a valid dictionary file") }
	st, err := f.Stat()
	if err != nil || st.Size() < 24 {
		return bad()
	}
	var tail [16]byte
	if _, err := f.ReadAt(tail[:], st.Size()-16); err != nil || string(tail[8:]) != Magic {
		return bad()
	}
	off := int64(binary.BigEndian.Uint64(tail[:8]))
	if off < 8 || off > st.Size()-16 {
		return bad()
	}
	p := &File{f: f}
	r := flate.NewReader(io.NewSectionReader(f, off, st.Size()-16-off))
	if json.NewDecoder(r).Decode(&p.index) != nil {
		return bad()
	}
	return p, nil
}

func (p *File) Close() { p.f.Close() }

// Find returns the JSON list of entries for a word, whatever its case, or nil.
func (p *File) Find(word string) []byte {
	key := strings.ToLower(word)
	i := sort.Search(len(p.index), func(i int) bool { return p.index[i].Key > key }) - 1
	if i < 0 {
		return nil
	}
	b := p.index[i]
	data, err := io.ReadAll(io.LimitReader(flate.NewReader(io.NewSectionReader(p.f, b.Off, b.Len)), maxBlock))
	if err != nil {
		return nil
	}
	head := []byte(key + "\t")
	for len(data) > 0 {
		n := bytes.IndexByte(data, '\n')
		if n < 0 {
			return nil
		}
		if bytes.HasPrefix(data[:n], head) {
			return data[len(head):n]
		}
		data = data[n+1:]
	}
	return nil
}
