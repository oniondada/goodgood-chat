package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestSessionExpiry(t *testing.T) {
	a := newApp(":memory:", "127.0.0.1:8443")
	defer a.db.Close()
	a.sessions["expired"] = session{"alice", "test", time.Now().Add(-time.Second)}
	origin := "https://" + a.host
	req := httptest.NewRequest("POST", origin+"/contacts", strings.NewReader("{}"))
	req.Header.Set("Origin", origin)
	req.Header.Set("X-Session", "test")
	req.Header.Set("Content-Type", "application/json")
	req.AddCookie(&http.Cookie{Name: cookieName, Value: "expired"})
	w := httptest.NewRecorder()
	a.ServeHTTP(w, req)
	if w.Code != 401 || len(a.sessions) != 0 {
		t.Fatal("expired session retained", w.Code)
	}
}

func TestReadCursorBoundaries(t *testing.T) {
	a := newApp(":memory:", "127.0.0.1:8443")
	defer a.db.Close()
	a.sessions["active"] = session{"alice", "proof", time.Now().Add(time.Minute)}
	a.exec("INSERT INTO links(src,dst,state) VALUES('alice','bob','friends'),('bob','carol','friends')")
	a.exec("INSERT INTO texts(room,sender,body) VALUES(1,'bob','first'),(2,'bob','private'),(1,'bob','last')")
	call := func(path string, p input) result {
		req := httptest.NewRequest("POST", "https://"+a.host+path, nil)
		req.AddCookie(&http.Cookie{Name: cookieName, Value: "active"})
		req.Header.Set("X-Session", "proof")
		return a.action(httptest.NewRecorder(), req, p)
	}
	if call("/read", input{Room: 2, Upto: 2}).status != 403 {
		t.Fatal("unrelated room")
	}
	if call("/sync", input{Room: 2, After: 1}).status != 403 {
		t.Fatal("unrelated sync")
	}
	for _, test := range []struct{ cursor, want int64 }{{2, 2}, {1, 1}, {3, 0}, {1, 0}} {
		if call("/read", input{Room: 1, Upto: test.cursor}).status != 200 {
			t.Fatal("read")
		}
		rows := call("/contacts", input{}).value.([][]any)
		if rows[0][4] != test.want {
			t.Fatalf("unread %v, want %d", rows, test.want)
		}
	}
}
