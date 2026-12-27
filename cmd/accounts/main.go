// Local account prototype. Run on a dedicated HTTPS origin.
package main

import (
	"crypto/rand"
	"database/sql"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	_ "github.com/mattn/go-sqlite3"
	"golang.org/x/crypto/bcrypt"
	"io"
	"log"
	"net/http"
	"os"
	"regexp"
	"strings"
	"sync"
	"time"
)

//go:embed offline.js
var offlineJS []byte

//go:embed shell.js
var shell []byte

//go:embed account.html
var html []byte

//go:embed account.js
var js []byte

const cookieName = "__Host-gg"
const lifetime = 8 * time.Hour
const cost = 11

var valid = regexp.MustCompile("^[a-z0-9_]{3,32}$")
var codePattern = regexp.MustCompile("^[a-f0-9]{32}$")

type session struct {
	user, csrf string
	expires    time.Time
}
type app struct {
	db       *sql.DB
	host     string
	dummy    []byte
	mu       sync.Mutex
	watches  map[*watch]bool
	sessions map[string]session
	hits     map[string]int
	reset    time.Time
}
type input struct {
	Name, Password, Code, Body, Token string
	Room, Before, After, Upto         int64
}
type result struct {
	status int
	value  any
}

var denied = result{403, "拒絕存取"}
var bad = result{400, "請檢查輸入"}
var ok = result{200, true}

func random(n int) string {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		panic(err)
	}
	return hex.EncodeToString(b)
}
func must(err error) {
	if err != nil {
		panic(err)
	}
}
func newApp(path, host string) *app {
	db, err := sql.Open("sqlite3", path)
	must(err)
	db.SetMaxOpenConns(1)
	_, err = db.Exec(`
 CREATE TABLE IF NOT EXISTS users(name TEXT PRIMARY KEY,hash BLOB NOT NULL,code TEXT UNIQUE);
 CREATE TABLE IF NOT EXISTS slots(owner TEXT PRIMARY KEY,slot TEXT UNIQUE);
 CREATE TABLE IF NOT EXISTS bindings(room INTEGER PRIMARY KEY,binding TEXT UNIQUE);
 CREATE TABLE IF NOT EXISTS links(id INTEGER PRIMARY KEY AUTOINCREMENT,src TEXT,dst TEXT,state TEXT);
 CREATE UNIQUE INDEX IF NOT EXISTS pair ON links(min(src,dst),max(src,dst));
 CREATE TABLE IF NOT EXISTS reads(room INTEGER,reader TEXT,upto INTEGER NOT NULL,PRIMARY KEY(room,reader));
 CREATE TABLE IF NOT EXISTS texts(id INTEGER PRIMARY KEY,room INTEGER,sender TEXT,body TEXT,stamp INTEGER,token TEXT,UNIQUE(room,sender,token));
 CREATE INDEX IF NOT EXISTS history ON texts(room,id);
 `)
	must(err)
	dummy, err := bcrypt.GenerateFromPassword([]byte(random(24)), cost)
	must(err)
	return &app{db: db, host: host, dummy: dummy, sessions: map[string]session{}}
}
func (a *app) limit(key string, max int) bool {
	if !time.Now().Before(a.reset) {
		a.hits = map[string]int{}
		a.reset = time.Now().Add(time.Minute)
	}
	a.hits[key]++
	return a.hits[key] > max
}
func (a *app) exec(q string, args ...any) bool {
	res, err := a.db.Exec(q, args...)
	must(err)
	n, err := res.RowsAffected()
	must(err)
	return n > 0
}
func (a *app) list(q string, args ...any) [][]any {
	rows, err := a.db.Query(q, args...)
	must(err)
	defer rows.Close()
	cols, err := rows.Columns()
	must(err)
	out := [][]any{}
	for rows.Next() {
		vals := make([]any, len(cols))
		dest := make([]any, len(cols))
		for i := range vals {
			dest[i] = &vals[i]
		}
		must(rows.Scan(dest...))
		out = append(out, vals)
	}
	must(rows.Err())
	return out
}
func setCookie(w http.ResponseWriter, id string, age int) {
	http.SetCookie(w, &http.Cookie{Name: cookieName, Value: id, Path: "/", HttpOnly: true, Secure: true, SameSite: http.SameSiteStrictMode, MaxAge: min(age, 0)})
}
func (a *app) login(w http.ResponseWriter, path string, p input, old string) result {
	name := strings.ToLower(p.Name)
	if a.limit("global", 40) || a.limit("user:"+name, 6) {
		return result{429, "嘗試過多，請稍後再試"}
	}
	if !valid.MatchString(name) || len(p.Password) < 12 || len(p.Password) > 72 {
		return bad
	}
	if path == "/register" {
		hash, err := bcrypt.GenerateFromPassword([]byte(p.Password), cost)
		must(err)
		a.exec("INSERT INTO users VALUES(?,?,?) ON CONFLICT(name) DO NOTHING", name, hash, random(16))
		return result{200, "若帳號可用，已完成註冊。請登入。"}
	}
	var hash []byte
	err := a.db.QueryRow("SELECT hash FROM users WHERE name=?", name).Scan(&hash)
	if err == sql.ErrNoRows {
		hash = a.dummy
	} else {
		must(err)
	}
	if bcrypt.CompareHashAndPassword(hash, []byte(p.Password)) != nil || err != nil {
		return result{401, "帳號或密碼錯誤"}
	}
	a.revoke(old)
	id := random(32)
	a.sessions[id] = session{name, random(32), time.Now().Add(lifetime)}
	setCookie(w, id, int(lifetime.Seconds()))
	return result{200, []any{a.sessions[id].csrf, int(lifetime.Seconds())}}
}

// Serialize relationship checks and writes so a simultaneous block cannot race a send.
func (a *app) action(w http.ResponseWriter, r *http.Request, p input) result {
	a.mu.Lock()
	defer a.mu.Unlock()
	for id, s := range a.sessions {
		if !time.Now().Before(s.expires) {
			a.revoke(id)
		}
	}
	id := ""
	if c, err := r.Cookie(cookieName); err == nil {
		id = c.Value
	}
	path := r.URL.Path
	s, found := a.sessions[id]
	if path == "/register" || path == "/login" {
		return a.login(w, path, p, id)
	}
	if !found {
		return result{401, "請重新登入"}
	}
	if r.Header.Get("X-Session") != s.csrf {
		return result{403, "登入已變更"}
	}
	me := s.user
	if path == "/me" {
		var code string
		must(a.db.QueryRow("SELECT code FROM users WHERE name=?", me).Scan(&code))
		a.exec("INSERT OR IGNORE INTO slots VALUES(?,?)", me, random(16))
		var slot string
		must(a.db.QueryRow("SELECT slot FROM slots WHERE owner=?", me).Scan(&slot))
		return result{200, []string{me, s.csrf, code, slot}}
	}
	switch path {
	case "/logout":
		a.revoke(id)
		setCookie(w, "", -1)
		return ok
	case "/contacts":
		a.exec("INSERT OR IGNORE INTO bindings SELECT id,lower(hex(randomblob(16))) FROM links WHERE state='friends' AND (src=? OR dst=?)", me, me)
		return result{200, a.list(`SELECT l.id,src,dst,state,
 (SELECT count(*) FROM texts t WHERE t.room=l.id AND t.sender<>? AND t.id>coalesce(r.upto,0) AND l.state='friends'),coalesce((SELECT binding FROM bindings WHERE room=l.id),'')
 FROM links l LEFT JOIN reads r ON r.room=l.id AND r.reader=?
 WHERE src=? OR (dst=? AND state!='blocked') ORDER BY l.id DESC`, me, me, me, me)}
	case "/invite":
		if a.limit("invite:"+me, 20) {
			return result{429, "請稍後再試"}
		}
		if !codePattern.MatchString(p.Code) {
			return bad
		}
		if a.exec("INSERT OR IGNORE INTO links(src,dst,state) SELECT ?,name,'pending' FROM users WHERE code=? AND name!=?", me, p.Code, me) {
			var other string
			must(a.db.QueryRow("SELECT name FROM users WHERE code=?", p.Code).Scan(&other))
			a.hint(me, other)
		}
		return ok
	}
	var src, dst, state string
	err := a.db.QueryRow("SELECT src,dst,state FROM links WHERE id=? AND (src=? OR dst=?)", p.Room, me, me).Scan(&src, &dst, &state)
	if err == sql.ErrNoRows {
		return denied
	}
	must(err)
	peer := src
	if me == src {
		peer = dst
	}
	if state == "blocked" {
		if path != "/unblock" || me != src {
			return denied
		}
		a.exec("DELETE FROM links WHERE id=?", p.Room)
		a.hint(me)
		return ok
	}
	switch path {
	case "/block":
		a.exec("UPDATE links SET src=?,dst=?,state='blocked' WHERE id=?", me, peer, p.Room)
		a.hint(me, peer)
		return ok
	case "/accept", "/reject":
		if dst != me || state != "pending" {
			return denied
		}
		if path == "/accept" {
			a.exec("UPDATE links SET state='friends' WHERE id=?", p.Room)
		} else {
			a.exec("DELETE FROM links WHERE id=?", p.Room)
		}
		a.hint(me, peer)
		return ok
	}
	if state != "friends" {
		return denied
	}
	switch path {
	case "/binding":
		a.exec("INSERT OR IGNORE INTO bindings VALUES(?,?)", p.Room, random(16))
		var binding string
		must(a.db.QueryRow("SELECT binding FROM bindings WHERE room=?", p.Room).Scan(&binding))
		return result{200, binding}
	case "/sync":
		if p.After < 0 || (p.After > 0 && p.Before != 0) {
			return bad
		}
		if p.After > 0 {
			return result{200, a.list("SELECT id,sender,body,stamp FROM texts WHERE room=? AND id>? ORDER BY id LIMIT 50", p.Room, p.After)}
		}
		if p.Before < 0 {
			return bad
		}
		return result{200, a.list("SELECT id,sender,body,stamp FROM texts WHERE room=? AND (?=0 OR id<?) ORDER BY id DESC LIMIT 50", p.Room, p.Before, p.Before)}
	case "/read":
		if p.Upto <= 0 {
			return bad
		}
		// A cursor must identify an actual message in this conversation.
		if a.exec(`INSERT INTO reads(room,reader,upto)
 SELECT room,?,id FROM texts WHERE room=? AND id=?
 ON CONFLICT(room,reader) DO UPDATE SET upto=excluded.upto WHERE excluded.upto>upto`, me, p.Room, p.Upto) {
			a.hint(me)
		}
		return ok
	case "/send":
		body := strings.TrimSpace(p.Body)
		if len(body) == 0 || len([]rune(body)) > 1000 || !codePattern.MatchString(p.Token) {
			return bad
		}
		if a.exec("INSERT OR IGNORE INTO texts(room,sender,body,stamp,token) VALUES(?,?,?,?,?)", p.Room, me, body, time.Now().Unix(), p.Token) {
			a.hint(me, peer)
		}
		var original string
		var cursor int64
		must(a.db.QueryRow("SELECT body,id FROM texts WHERE room=? AND sender=? AND token=?", p.Room, me, p.Token).Scan(&original, &cursor))
		if original != body {
			return result{409, "重送內容不一致"}
		}
		return result{200, cursor}
	}
	return bad
}
func (a *app) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	defer func() {
		if recover() != nil {
			http.Error(w, "internal error", 500)
		}
	}()
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Content-Security-Policy", "default-src 'self'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Referrer-Policy", "no-referrer")
	if r.Host != a.host || r.TLS == nil {
		http.Error(w, "invalid host", 403)
		return
	}
	if r.Method == "GET" {
		switch r.URL.Path {
		case "/events":
			a.events(w, r)
		case "/":
			w.Header().Set("Content-Type", "text/html;charset=utf-8")
			w.Write(html)
		case "/offline.js":
			w.Header().Set("Content-Type", "text/javascript")
			w.Write(offlineJS)
		case "/shell.js":
			w.Header().Set("Content-Type", "text/javascript")
			w.Write(shell)
		case "/account.js":
			w.Header().Set("Content-Type", "text/javascript")
			w.Write(js)
		default:
			http.NotFound(w, r)
		}
		return
	}
	if r.Method != "POST" || r.Header.Get("Origin") != "https://"+a.host || r.Header.Get("Content-Type") != "application/json" {
		http.Error(w, "forbidden", 403)
		return
	}
	var p input
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16000))
	d.DisallowUnknownFields()
	if d.Decode(&p) != nil || d.Decode(&struct{}{}) != io.EOF {
		http.Error(w, "bad request", 400)
		return
	}
	res := a.action(w, r, p)
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(res.status)
	json.NewEncoder(w).Encode(res.value)
}
func main() {
	path := os.Getenv("ACCOUNT_DB")
	if path == "" {
		path = "accounts.db"
	}
	port := os.Getenv("PORT")
	if port == "" {
		port = "8443"
	}
	host := "127.0.0.1:" + port
	app := newApp(path, host)
	srv := http.Server{Addr: host, Handler: app, ReadTimeout: 5 * time.Second, WriteTimeout: 15 * time.Second, IdleTimeout: 30 * time.Second}
	log.Println("https://" + host)
	log.Fatal(srv.ListenAndServeTLS(os.Getenv("CERT"), os.Getenv("KEY")))
}
