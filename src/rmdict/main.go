// rmdict is the helper program of RemarkableDictionary on the tablet. The
// panel starts it through the qt-command-executor extension and reads the JSON
// lines it prints.
//
//	rmdict keyserver KEY_FILE [IP]
//	rmdict download BASE_URL LANG DIR
//	rmdict lookup DIR LANG,LANG FROM WORD...
//	rmdict check-qmd HASHTAB FILE.qmd
//	rmdict get-executor DEST.so
package main

import (
	"archive/tar"
	"compress/gzip"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"hash"
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"syscall"
	"time"

	"remarkabledictionary/pack"
)

var outMu sync.Mutex

func say(m map[string]any) {
	outMu.Lock()
	defer outMu.Unlock()
	b, _ := json.Marshal(m)
	fmt.Println(string(b))
}

func main() {
	a := append(os.Args[1:], "", "", "", "")
	n := len(os.Args) - 1
	switch {
	case a[0] == "keyserver" && n >= 2:
		keyServer(a[1], a[2])
	case a[0] == "download" && n == 4:
		if err := download(strings.TrimRight(a[1], "/"), a[2], a[3]); err != nil {
			say(map[string]any{"state": "error", "message": explain(err)})
			os.Exit(1)
		}
	case a[0] == "lookup" && n >= 5:
		lookup(a[1], strings.Split(a[2], ","), a[3], os.Args[5:])
	case a[0] == "check-qmd" && n == 3:
		if err := checkQmd(a[1], a[2]); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
	case a[0] == "get-executor" && n == 2:
		if err := getExecutor(a[1]); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
	default:
		fmt.Fprintln(os.Stderr, "usage: rmdict keyserver|download|lookup|check-qmd|get-executor ...")
		os.Exit(2)
	}
}

func explain(err error) string {
	var ne net.Error
	if errors.As(err, &ne) {
		return "No connection. Check the Wi-Fi and try again: the download will resume."
	}
	if errors.Is(err, syscall.ENOSPC) {
		return "Not enough free space on the tablet."
	}
	return err.Error()
}

var client = &http.Client{Transport: &http.Transport{
	Proxy:                 http.ProxyFromEnvironment,
	DialContext:           (&net.Dialer{Timeout: 15 * time.Second}).DialContext,
	TLSHandshakeTimeout:   15 * time.Second,
	ResponseHeaderTimeout: 30 * time.Second,
}}

type packInfo struct {
	File   string `json:"file"`
	Size   int64  `json:"size"`
	Sha256 string `json:"sha256"`
	Words  int    `json:"words"`
	Date   string `json:"date"`
}

var langRe = regexp.MustCompile(`^[a-z]{2,3}$`)
var fileRe = regexp.MustCompile(`^[A-Za-z0-9._-]+$`)

// download gets one dictionary. The file is written beside the installed one
// and takes its place only when it is complete and its checksum is right.
func download(base, lang, dir string) error {
	if !langRe.MatchString(lang) {
		return errors.New("Unknown language.")
	}
	say(map[string]any{"state": "progress", "done": 0, "total": 0})
	resp, err := client.Get(base + "/dictionaries.json")
	if err != nil {
		return err
	}
	var list map[string]packInfo
	err = json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&list)
	resp.Body.Close()
	if resp.StatusCode != 200 || err != nil {
		return fmt.Errorf("The list of dictionaries is not available (%d).", resp.StatusCode)
	}
	p, ok := list[lang]
	if !ok || !fileRe.MatchString(p.File) || p.Size <= 0 || len(p.Sha256) != 64 {
		return errors.New("There is no dictionary for this language yet.")
	}
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	// The name holds the checksum, so a part of another version is never resumed.
	part := filepath.Join(dir, lang+"."+p.Sha256[:12]+".part")
	if old, _ := filepath.Glob(filepath.Join(dir, lang+".*.part")); old != nil {
		for _, o := range old {
			if o != part {
				os.Remove(o)
			}
		}
	}
	f, err := os.OpenFile(part, os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		return err
	}
	defer f.Close()
	h := sha256.New()
	done, err := io.Copy(h, f)
	if err != nil {
		return err
	}
	if done > p.Size {
		h.Reset()
		done = 0
		f.Truncate(0)
		f.Seek(0, io.SeekStart)
	}
	var st syscall.Statfs_t
	if syscall.Statfs(dir, &st) == nil && int64(st.Bavail)*int64(st.Bsize) < p.Size-done+(50<<20) {
		return syscall.ENOSPC
	}
	for try := 0; done < p.Size; try++ {
		n, err := fetch(base+"/"+p.File, f, h, done, p.Size)
		if n < done { // the server started over
			h.Reset()
			f.Seek(0, io.SeekStart)
			if _, e := io.Copy(h, io.LimitReader(f, n)); e != nil {
				return e
			}
		}
		if n > done {
			try = 0
		}
		done = n
		if err != nil && (errors.Is(err, syscall.ENOSPC) || try >= 3) {
			return err
		}
		if done < p.Size {
			time.Sleep(2 * time.Second)
		}
	}
	say(map[string]any{"state": "checking"})
	if hex.EncodeToString(h.Sum(nil)) != p.Sha256 {
		f.Close()
		os.Remove(part)
		return errors.New("The download was damaged. Please start it again.")
	}
	if err := f.Sync(); err != nil {
		return err
	}
	d, err := pack.Open(part)
	if err != nil {
		os.Remove(part)
		return err
	}
	d.Close()
	if err := os.Rename(part, filepath.Join(dir, lang+".rmdict")); err != nil {
		return err
	}
	b, _ := json.Marshal(p)
	if err := os.WriteFile(filepath.Join(dir, lang+".json"), b, 0o600); err != nil {
		return err
	}
	say(map[string]any{"state": "done"})
	return nil
}

// fetch appends to f from byte "from" and returns how much of the file is there.
func fetch(url string, f *os.File, h hash.Hash, from, total int64) (int64, error) {
	r, err := http.NewRequest("GET", url, nil)
	if err != nil {
		return from, err
	}
	if from > 0 {
		r.Header.Set("Range", fmt.Sprintf("bytes=%d-", from))
	}
	resp, err := client.Do(r)
	if err != nil {
		return from, err
	}
	defer resp.Body.Close()
	switch {
	case from > 0 && resp.StatusCode == 206 && strings.HasPrefix(resp.Header.Get("Content-Range"), fmt.Sprintf("bytes %d-", from)):
	case resp.StatusCode == 200:
		from = 0
		h.Reset()
		if err := f.Truncate(0); err != nil {
			return 0, err
		}
	default:
		return from, fmt.Errorf("The dictionary could not be downloaded (%d).", resp.StatusCode)
	}
	if _, err := f.Seek(from, io.SeekStart); err != nil {
		return from, err
	}
	// Give up on a connection that sends nothing for 30 seconds.
	idle := time.AfterFunc(30*time.Second, func() { resp.Body.Close() })
	defer idle.Stop()
	buf := make([]byte, 128<<10)
	last, shown := time.Time{}, int64(-1)
	for from < total {
		n, err := resp.Body.Read(buf)
		idle.Reset(30 * time.Second)
		if int64(n) > total-from {
			n = int(total - from)
		}
		if n > 0 {
			if _, e := f.Write(buf[:n]); e != nil {
				return from, e
			}
			h.Write(buf[:n])
			from += int64(n)
		}
		// At most one step a second: the screen is e-ink.
		if pc := from * 100 / total; pc != shown && (time.Since(last) >= time.Second || from == total) {
			last, shown = time.Now(), pc
			say(map[string]any{"state": "progress", "done": from, "total": total})
		}
		if err != nil && from < total {
			if err == io.EOF {
				err = io.ErrUnexpectedEOF
			}
			return from, err
		}
	}
	return from, nil
}

// lookup tries each form of the word in each dictionary and prints the first match.
func lookup(dir string, langs []string, from string, words []string) {
	for _, l := range langs {
		if !langRe.MatchString(l) {
			continue
		}
		p, err := pack.Open(filepath.Join(dir, l+".rmdict"))
		if err != nil {
			continue
		}
		for _, w := range words {
			var all, exact, other []pack.Entry
			if b := p.Find(w); b == nil || json.Unmarshal(b, &all) != nil {
				continue
			}
			for _, e := range all {
				if from != "auto" && e.Lang != from {
					continue
				}
				if e.Word == w {
					exact = append(exact, e)
				} else {
					other = append(other, e)
				}
			}
			if out := append(exact, other...); len(out) > 0 {
				say(map[string]any{"dictionary": l, "entries": out})
				p.Close()
				return
			}
		}
		p.Close()
	}
	say(map[string]any{"entries": []int{}})
}

var idRe = regexp.MustCompile(`~&"?(\d+)&~|\[\[(\d+)\]\]`)

// checkQmd tells whether every name the qmd uses exists in this version of the
// reMarkable software. One that doesn't would crash its interface.
func checkQmd(hashtab, qmd string) error {
	b, err := os.ReadFile(hashtab)
	if err != nil {
		return err
	}
	known := map[string]bool{}
	for i := 0; i+12 <= len(b); {
		n := int(binary.BigEndian.Uint32(b[i+8 : i+12]))
		known[fmt.Sprint(binary.BigEndian.Uint64(b[i:i+8]))] = true
		i += 12 + n
	}
	q, err := os.ReadFile(qmd)
	if err != nil {
		return err
	}
	missing := 0
	for _, m := range idRe.FindAllSubmatch(q, -1) {
		if !known[string(m[1])+string(m[2])] {
			missing++
		}
	}
	if missing > 0 {
		return fmt.Errorf("%d names used by the extension don't exist in this software version", missing)
	}
	return nil
}

const executorURL = "https://github.com/asivery/rm-xovi-extensions/releases/download/v19-23052026/xovi-aarch64.tar.gz"
const executorSum = "32d64d1262ddc984e3235c7d0340a398fe6d5b3efa6a979865f5977b32630d27"

// getExecutor installs asivery's qt-command-executor from its official release.
func getExecutor(dest string) error {
	resp, err := client.Get(executorURL)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	b, err := io.ReadAll(io.LimitReader(resp.Body, 64<<20))
	if err != nil {
		return err
	}
	if s := sha256.Sum256(b); resp.StatusCode != 200 || hex.EncodeToString(s[:]) != executorSum {
		return errors.New("the qt-command-executor download failed or doesn't match its checksum")
	}
	z, err := gzip.NewReader(strings.NewReader(string(b)))
	if err != nil {
		return err
	}
	t := tar.NewReader(z)
	for {
		h, err := t.Next()
		if err != nil {
			return errors.New("qt-command-executor.so is not in the release")
		}
		if h.Typeflag == tar.TypeReg && filepath.Base(h.Name) == "qt-command-executor.so" {
			so, err := io.ReadAll(t)
			if err != nil {
				return err
			}
			if err := os.WriteFile(dest+".tmp", so, 0o644); err != nil {
				return err
			}
			return os.Rename(dest+".tmp", dest)
		}
	}
}
