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
