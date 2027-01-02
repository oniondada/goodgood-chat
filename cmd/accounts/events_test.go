package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

func TestWSS(t *testing.T) {
	a := newApp(":memory:", "")
	defer a.db.Close()
	ts := httptest.NewUnstartedServer(a)
	a.host = ts.Listener.Addr().String()
	origin := "https://" + a.host
	a.exec("INSERT INTO links(src,dst,state) VALUES('alice','bob','friends')")
	for _, u := range []string{"alice", "bob", "eve", "short"} {
		a.sessions[u] = session{u, u + "-proof", time.Now().Add(time.Minute)}
	}
	ts.StartTLS()
	defer ts.Close()
	d := websocket.Dialer{TLSClientConfig: ts.Client().Transport.(*http.Transport).TLSClientConfig}
	dial := func(u, o, proof string, status int) *websocket.Conn {
		t.Helper()
		h := http.Header{}
		h.Set("Cookie", cookieName+"="+u)
		h.Set("Origin", o)
		h.Set("X-Session", proof)
		c, r, e := d.Dial("wss://"+a.host+"/events", h)
		if r == nil || r.StatusCode != status {
			t.Fatalf("expected %d got %v %v", status, r, e)
		}
		if c != nil {
			t.Cleanup(func() { c.Close() })
		}
		return c
	}
	open := func(u string) *websocket.Conn { return dial(u, origin, u+"-proof", 101) }
	call := func(user, path string, p input) result {
		r := httptest.NewRequest("POST", origin+path, nil)
		r.AddCookie(&http.Cookie{Name: cookieName, Value: user})
		r.Header.Set("X-Session", user+"-proof")
		return a.action(httptest.NewRecorder(), r, p)
	}
	read := func(c *websocket.Conn, want string) {
		t.Helper()
		c.SetReadDeadline(time.Now().Add(time.Second))
		_, b, err := c.ReadMessage()
		if want == "closed" {
			if err == nil || strings.Contains(err.Error(), "timeout") {
				t.Fatalf("expected close, got %q %v", b, err)
			}
		} else if want == "silent" {
			if err == nil || !strings.Contains(err.Error(), "timeout") {
				t.Fatalf("unexpected notification %q %v", b, err)
			}
		} else if err != nil || string(b) != want {
			t.Fatalf("got %q %v", b, err)
		}
	}
	dial("bob", "https://example.org", "bob-proof", 403)
	dial("bob", origin, "wrong", 403)
	dial("unknown", origin, "bad", 401)
	bob, eve := open("bob"), open("eve")
	msg := input{Room: 1, Token: strings.Repeat("a", 32), Body: "synthetic"}
	if call("eve", "/send", msg).status != 403 {
		t.Fatal("nonmember")
	}
	ack := call("alice", "/send", msg)
	if ack.status != 200 {
		t.Fatal(ack)
	}
	read(bob, "sync")
	if call("alice", "/send", msg) != ack {
		t.Fatal("retry")
	}
	read(eve, "silent")
	read(bob, "silent")
	bob.Close()
	bob = open("bob")
	call("alice", "/block", input{Room: 1})
	read(bob, "sync")
	if call("bob", "/sync", input{Room: 1}).status != 403 || call("alice", "/send", msg).status != 403 {
		t.Fatal("blocked")
	}
	call("bob", "/logout", input{})
	read(bob, "closed")
	dial("bob", origin, "bob-proof", 401)
	a.mu.Lock()
	a.sessions["short"] = session{"short", "short-proof", time.Now().Add(200 * time.Millisecond)}
	a.mu.Unlock()
	read(open("short"), "closed")
	dial("short", origin, "short-proof", 401)
	writer := open("alice")
	if err := writer.WriteMessage(websocket.TextMessage, []byte("input")); err != nil {
		t.Fatal(err)
	}
	read(writer, "closed")
	for i := 0; i < 6; i++ {
		open("alice")
	}
	for i := 0; i < 14; i++ {
		dial("alice", origin, "alice-proof", 429)
	}
	call("alice", "/logout", input{})
}

func TestPendingHintsCoalesce(t *testing.T) {
	w := &watch{user: "alice", wake: make(chan struct{}, 1)}
	a := &app{watches: map[*watch]bool{w: true}}
	a.hint("alice")
	a.hint("alice")
	if len(w.wake) != 1 {
		t.Fatal("expected one pending hint")
	}
	<-w.wake
	a.hint("alice")
	if len(w.wake) != 1 {
		t.Fatal("new hint lost after draining pending hint")
	}
}

func TestResumeCursorSkipsOtherRooms(t *testing.T) {
	a := newApp(":memory:", "127.0.0.1:8443")
	defer a.db.Close()
	a.sessions["active"] = session{"alice", "proof", time.Now().Add(time.Minute)}
	a.exec("INSERT INTO links(src,dst,state) VALUES('alice','bob','friends'),('alice','carol','friends')")
	a.exec("INSERT INTO texts(room,sender,body) VALUES(1,'bob','seen'),(2,'carol','other'),(1,'bob','missed')")

	r := httptest.NewRequest("POST", "https://"+a.host+"/sync", strings.NewReader(`{"room":1,"after":1}`))
	r.AddCookie(&http.Cookie{Name: cookieName, Value: "active"})
	r.Header.Set("Origin", "https://"+a.host)
	r.Header.Set("Content-Type", "application/json")
	r.Header.Set("X-Session", "proof")
	w := httptest.NewRecorder()
	a.ServeHTTP(w, r)
	if w.Code != 200 || strings.TrimSpace(w.Body.String()) != `[[3,"bob","missed",null]]` {
		t.Fatalf("unexpected catch-up: %d %s", w.Code, w.Body.String())
	}
}

func TestBlockRevokesPendingCatchup(t *testing.T) {
	a := newApp(":memory:", "127.0.0.1:8443")
	defer a.db.Close()
	for _, user := range []string{"alice", "bob"} {
		a.sessions[user] = session{user, user + "-proof", time.Now().Add(time.Minute)}
	}
	a.exec("INSERT INTO links(src,dst,state) VALUES('alice','bob','friends')")
	a.exec("INSERT INTO texts(room,sender,body) VALUES(1,'alice','seen'),(1,'alice','pending')")
	post := func(user, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest("POST", "https://"+a.host+path, strings.NewReader(body))
		r.AddCookie(&http.Cookie{Name: cookieName, Value: user})
		r.Header.Set("Origin", "https://"+a.host)
		r.Header.Set("Content-Type", "application/json")
		r.Header.Set("X-Session", user+"-proof")
		w := httptest.NewRecorder()
		a.ServeHTTP(w, r)
		return w
	}
	const cursor = `{"room":1,"after":1}`
	if w := post("bob", "/sync", cursor); w.Code != 200 || !strings.Contains(w.Body.String(), "pending") {
		t.Fatal("expected pending message before block")
	}
	if post("alice", "/block", `{"room":1}`).Code != 200 {
		t.Fatal("block failed")
	}
	if w := post("bob", "/sync", cursor); w.Code != 403 || strings.Contains(w.Body.String(), "pending") {
		t.Fatal("stale cursor exposed a blocked conversation")
	}
}

func TestOldCursorAfterRefriend(t *testing.T) {
	a := newApp(":memory:", "127.0.0.1:8443")
	defer a.db.Close()
	for _, user := range []string{"alice", "bob"} {
		a.sessions[user] = session{user, user + "-proof", time.Now().Add(time.Minute)}
	}
	a.exec("INSERT INTO links(src,dst,state) VALUES('alice','bob','blocked')")
	a.exec("INSERT INTO texts(room,sender,body) VALUES(1,'alice','seen'),(1,'alice','old')")
	post := func(user, path, body string, want int) string {
		t.Helper()
		r := httptest.NewRequest("POST", "https://"+a.host+path, strings.NewReader(body))
		r.Header.Set("Origin", "https://"+a.host)
		r.Header.Set("Content-Type", "application/json")
		r.Header.Set("X-Session", user+"-proof")
		r.AddCookie(&http.Cookie{Name: cookieName, Value: user})
		w := httptest.NewRecorder()
		a.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s got %d, want %d", path, w.Code, want)
		}
		return strings.TrimSpace(w.Body.String())
	}
	post("alice", "/unblock", `{"room":1}`, 200)
	a.exec("INSERT INTO links(src,dst,state) VALUES('alice','bob','pending')")
	post("bob", "/accept", `{"room":2}`, 200)
	post("bob", "/sync", `{"room":1,"after":1}`, 403)
	if got := post("bob", "/sync", `{"room":2,"after":1}`, 200); got != "[]" {
		t.Fatalf("old history leaked into new room: %s", got)
	}
}
