// Temporary web page to enter the Claude API key from a phone or computer.
// It never prints the key, and stops after a key is saved, after five wrong
// codes, or after five minutes.
package main

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"fmt"
	"html/template"
	"math/big"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"
)

var page = template.Must(template.New("p").Parse(`<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>RemarkableDictionary</title>
<style>body{font:17px system-ui;max-width:26rem;margin:2rem auto;padding:0 1rem;color:#111;background:#fff}
input,button{font:inherit;width:100%;box-sizing:border-box;padding:.7rem;margin:.3rem 0 1rem;border:1px solid #111;border-radius:4px;background:#fff;color:#111}
button{background:#111;color:#fff}.m{border:1px solid #111;padding:.7rem;border-radius:4px}small{color:#555}</style>
<h1>Claude API key</h1>{{if .Msg}}<p class="m">{{.Msg}}</p>{{end}}{{if not .Done}}
<form method="post" action="/" autocomplete="off"><label>Code shown on the tablet
<input name="code" inputmode="numeric" maxlength="6" required></label>
<label>API key<input name="key" type="password" placeholder="sk-ant-..." autocomplete="off" required></label>
<button>Save on the tablet</button></form>
<small>The key goes straight to your reMarkable over your local network, without encryption. Use this only on a Wi-Fi you trust.</small>{{end}}</html>`))

var keyRe = regexp.MustCompile(`^sk-ant-[A-Za-z0-9_-]{20,250}$`)

func localIP() string {
	c, err := net.Dial("udp4", "192.0.2.1:9") // picks the outgoing address, sends nothing
	if err != nil {
		return ""
	}
	defer c.Close()
	return c.LocalAddr().(*net.UDPAddr).IP.String()
}

// check asks Anthropic whether the key works: "ok", "bad" or "unknown".
func check(key string) string {
	r, _ := http.NewRequest("GET", "https://api.anthropic.com/v1/models?limit=1", nil)
	r.Header.Set("x-api-key", key)
	r.Header.Set("anthropic-version", "2023-06-01")
	resp, err := (&http.Client{Timeout: 10 * time.Second}).Do(r)
	if err != nil {
		return "unknown"
	}
	defer resp.Body.Close()
	switch resp.StatusCode {
	case 200:
		return "ok"
	case 401:
		return "bad"
	}
	return "unknown"
}

func store(path, key string) error {
	f, err := os.CreateTemp(filepath.Dir(path), ".key-*") // created with mode 0600
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if _, err = f.WriteString(key + "\n"); err == nil {
		err = f.Sync()
	}
	if e := f.Close(); err == nil {
		err = e
	}
	if err != nil {
		return err
	}
	return os.Rename(f.Name(), path)
}

func keyServer(path, ip string) {
	if ip == "" {
		ip = localIP()
	}
	if ip == "" {
		say(map[string]any{"state": "error", "message": "No network. Turn on Wi-Fi and try again."})
		return
	}
	n, err := rand.Int(rand.Reader, big.NewInt(1000000))
	if err != nil {
		os.Exit(1)
	}
	code := fmt.Sprintf("%06d", n)
	ln, err := net.Listen("tcp4", ip+":8787")
	if err != nil {
		say(map[string]any{"state": "error", "message": "Could not open the page: port 8787 is busy."})
		return
	}
	end := make(chan string, 1)
	stop := func(s string) {
		select {
		case end <- s:
		default:
		}
	}
	var mu sync.Mutex
	wrong, finished := 0, false
	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		h := w.Header()
		h.Set("Cache-Control", "no-store")
		h.Set("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'")
		h.Set("Referrer-Policy", "no-referrer")
		show := func(status int, msg string, done bool) {
			w.WriteHeader(status)
			page.Execute(w, map[string]any{"Msg": msg, "Done": done})
		}
		if r.URL.Path != "/" {
			http.NotFound(w, r)
			return
		}
		if r.Method != http.MethodPost {
			show(200, "", false)
			return
		}
		r.Body = http.MaxBytesReader(w, r.Body, 4096)
		if r.ParseForm() != nil {
			show(400, "The form could not be read.", false)
			return
		}
		mu.Lock()
		defer mu.Unlock()
		if finished {
			show(410, "This page has expired. Start it again from the tablet.", true)
			return
		}
		if subtle.ConstantTimeCompare([]byte(strings.TrimSpace(r.PostForm.Get("code"))), []byte(code)) != 1 {
			wrong++
			if wrong >= 5 {
				finished = true
				show(403, "Too many wrong codes. Start again from the tablet.", true)
				stop("locked")
				return
			}
			show(403, "Wrong code. Check it on the tablet.", false)
			return
		}
		key := strings.TrimSpace(r.PostForm.Get("key"))
		if !keyRe.MatchString(key) {
			show(400, "This does not look like a Claude API key: it should start with sk-ant-.", false)
			return
		}
		res := check(key)
		if res == "bad" {
			show(400, "Claude rejected this key. Nothing was saved.", false)
			return
		}
		if err := store(path, key); err != nil {
			show(500, "The key could not be saved on the tablet.", false)
			return
		}
		finished = true
		if res == "ok" {
			show(200, "Key saved and working. You can close this page.", true)
			stop("saved")
		} else {
			show(200, "Key saved, but it could not be checked with Claude. You can close this page.", true)
			stop("saved_unchecked")
		}
	})
	srv := &http.Server{Handler: mux, ReadTimeout: 15 * time.Second, WriteTimeout: 30 * time.Second, MaxHeaderBytes: 8192}
	go srv.Serve(ln)
	say(map[string]any{"state": "ready", "url": "http://" + ip + ":8787", "code": code})
	result := "expired"
	select {
	case result = <-end:
	case <-time.After(5 * time.Minute):
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	srv.Shutdown(ctx)
	say(map[string]any{"state": result})
}
