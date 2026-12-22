package main

import (
	"database/sql"
	_ "embed"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"os"
	"regexp"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	_ "github.com/mattn/go-sqlite3"
)

//go:embed sw.js
var sw []byte

//go:embed index.html
var page []byte

//go:embed app.webmanifest
var manifest []byte

type server struct {
	db      *sql.DB
	mu      sync.Mutex
	changed chan struct{}
}
type request struct {
	Who, Cursor, Before, Upto *int64
	Body, Token               string
}

var tokenPattern = regexp.MustCompile("^[0-9a-f]{32}$")
var invalid = errors.New("invalid request")
var conflict = errors.New("conflicting retry")

func openStore(path string) (*server, error) {
	db, err := sql.Open("sqlite3", path)
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(1)
	_, err = db.Exec(`BEGIN;
 CREATE TABLE IF NOT EXISTS messages(id INTEGER PRIMARY KEY,sender INTEGER,body TEXT,stamp INTEGER,token TEXT UNIQUE);
 CREATE TABLE IF NOT EXISTS seen(person INTEGER PRIMARY KEY,upto INTEGER);
 INSERT OR IGNORE INTO seen VALUES(0,0),(1,0);
 INSERT INTO messages(sender,body,stamp,token)
 SELECT sender,body,unixepoch()-age,token FROM (
 SELECT 1 sender,'週六去淡水騎車嗎？' body,300 age,'0' token
 UNION ALL SELECT 0,'好啊！幾點集合？',240,'1'
 UNION ALL SELECT 1,'早上九點，捷運站一號出口見 🚲',180,'2'
 ) WHERE NOT EXISTS(SELECT 1 FROM messages);
 COMMIT;`)
	if err != nil {
		db.Close()
		return nil, err
	}
	return &server{db: db, changed: make(chan struct{})}, nil
}

func (s *server) rows(query string, args ...any) ([][]any, error) {
	rows, err := s.db.Query(query, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	result := [][]any{}
	for rows.Next() {
		var id, sender, stamp int64
		var body, token string
		if err = rows.Scan(&id, &sender, &body, &stamp, &token); err != nil {
			return nil, err
		}
		result = append(result, []any{id, sender, body, stamp, token})
	}
	return result, rows.Err()
}

// Subscribe before querying so an insert between query and wait cannot be missed.
func (s *server) syncRows(r *http.Request, cursor int64) ([][]any, error) {
	s.mu.Lock()
	changed := s.changed
	s.mu.Unlock()
	const q = "SELECT * FROM messages WHERE id>? ORDER BY id LIMIT 100"
	batch, err := s.rows(q, cursor)
	if err != nil || len(batch) > 0 {
		return batch, err
	}
	select {
	case <-r.Context().Done():
		return batch, nil
	case <-time.After(15 * time.Second):
		return batch, nil
	case <-changed:
		return s.rows(q, cursor)
	}
}

func (s *server) handle(r *http.Request, p request) (any, error) {
	who := *p.Who
	switch r.URL.Path {
	case "/sync":
		if p.Cursor == nil || *p.Cursor < 0 {
			return nil, invalid
		}
		return s.syncRows(r, *p.Cursor)
	case "/history":
		before := int64(1<<63 - 1)
		if p.Before != nil {
			before = *p.Before
		}
		if before < 1 {
			return nil, invalid
		}
		rows, err := s.rows("SELECT * FROM messages WHERE id<? ORDER BY id DESC LIMIT 51", before)
		if err != nil {
			return nil, err
		}
		more := len(rows) > 50
		var count int
		if more {
			rows = rows[:50]
			err = s.db.QueryRow("SELECT count(*) FROM messages WHERE sender!=? AND id<? AND id>(SELECT upto FROM seen WHERE person=?)", who, rows[49][0], who).Scan(&count)
			if err != nil {
				return nil, err
			}
		}
		for i, j := 0, len(rows)-1; i < j; i, j = i+1, j-1 {
			rows[i], rows[j] = rows[j], rows[i]
		}
		return []any{rows, more, count}, nil
	case "/send":
		body := strings.TrimSpace(p.Body)
		if body == "" || utf8.RuneCountInString(body) > 1000 || !tokenPattern.MatchString(p.Token) {
			return nil, invalid
		}
		result, err := s.db.Exec("INSERT INTO messages(sender,body,stamp,token) VALUES(?,?,?,?) ON CONFLICT(token) DO NOTHING", who, body, time.Now().Unix(), p.Token)
		if err != nil {
			return nil, err
		}
		if n, _ := result.RowsAffected(); n > 0 {
			s.mu.Lock()
			close(s.changed)
			s.changed = make(chan struct{})
			s.mu.Unlock()
		}
		rows, err := s.rows("SELECT * FROM messages WHERE token=?", p.Token)
		if err != nil {
			return nil, err
		}
		if len(rows) != 1 || rows[0][1] != who || rows[0][2] != body {
			return nil, conflict
		}
		return rows[0], nil
	case "/read":
		if p.Upto == nil || *p.Upto < 0 {
			return nil, invalid
		}
		_, err := s.db.Exec("UPDATE seen SET upto=max(upto,min(?,(SELECT max(id) FROM messages))) WHERE person=?", *p.Upto, who)
		return []any{}, err
	}
	return nil, invalid
}

func (s *server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if r.Method == "GET" {
		switch r.URL.Path {
		case "/", "/index.html":
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			w.Write(page)
		case "/sw.js":
			w.Header().Set("Content-Type", "text/javascript")
			w.Write(sw)
		case "/app.webmanifest":
			w.Header().Set("Content-Type", "application/manifest+json")
			w.Write(manifest)
		default:
			http.NotFound(w, r)
		}
		return
	}
	var p request
	data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 16000))
	if r.Method != "POST" || r.Header.Get("Content-Type") != "application/json" || err != nil || json.Unmarshal(data, &p) != nil || p.Who == nil || (*p.Who != 0 && *p.Who != 1) {
		http.Error(w, "invalid", 400)
		return
	}
	result, err := s.handle(r, p)
	var seen int64
	if err == nil {
		err = s.db.QueryRow("SELECT upto FROM seen WHERE person=?", *p.Who).Scan(&seen)
	}
	switch err {
	case nil:
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode([]any{result, seen})
	case invalid:
		http.Error(w, "invalid", 400)
	case conflict:
		http.Error(w, "conflict", 409)
	default:
		http.Error(w, "storage error", 500)
	}
}
func main() {
	port, path := os.Getenv("PORT"), os.Getenv("DB")
	if port == "" {
		port = "8080"
	}
	if path == "" {
		path = "go-chat.db"
	}
	s, err := openStore(path)
	if err != nil {
		log.Fatal(err)
	}
	srv := http.Server{Addr: "127.0.0.1:" + port, Handler: s, ReadTimeout: 5 * time.Second, WriteTimeout: 20 * time.Second, IdleTimeout: 30 * time.Second}
	log.Fatal(srv.ListenAndServe())
}
