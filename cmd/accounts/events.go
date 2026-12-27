package main

import (
	"errors"
	"net/http"
	"time"

	"github.com/gorilla/websocket"
)

// Signal only changes visible to the authenticated account. A single outstanding
// hint covers every room. All room data is fetched through the authorized API.
type watch struct {
	id, user   string
	wake, stop chan struct{}
}

// Called with a.mu held, never waiting for socket I/O.
func (a *app) hint(users ...string) {
	for w := range a.watches {
		for _, u := range users {
			if w.user == u {
				select {
				case w.wake <- struct{}{}:
				default:
				}
				break
			}
		}
	}
}
func (a *app) revoke(id string) {
	delete(a.sessions, id)
	for w := range a.watches {
		if w.id == id {
			select {
			case <-w.stop:
			default:
				close(w.stop)
			}
		}
	}
}

func (a *app) reserve(r *http.Request) (*watch, time.Time, int) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.limit("ws:all", 240) {
		return nil, time.Time{}, 429
	}
	c, err := r.Cookie(cookieName)
	if err != nil {
		return nil, time.Time{}, 401
	}
	s, ok := a.sessions[c.Value]
	if !ok || !time.Now().Before(s.expires) {
		return nil, time.Time{}, 401
	}
	if len(r.Header.Values("X-Session")) != 1 || s.csrf == "" || r.Header.Get("X-Session") != s.csrf {
		return nil, time.Time{}, 403
	}
	if a.limit("ws:"+s.user, 20) || len(a.watches) >= 128 {
		return nil, time.Time{}, 429
	}
	n := 0
	for other := range a.watches {
		if other.user == s.user {
			n++
		}
	}
	if n >= 6 {
		return nil, time.Time{}, 429
	}
	w := &watch{c.Value, s.user, make(chan struct{}, 1), make(chan struct{})}
	if a.watches == nil {
		a.watches = make(map[*watch]bool)
	}
	a.watches[w] = true
	return w, s.expires, 0
}

func (a *app) events(out http.ResponseWriter, r *http.Request) {
	origin := func(req *http.Request) bool {
		return len(req.Header.Values("Origin")) == 1 && req.Header.Get("Origin") == "https://"+a.host
	}
	if !origin(r) || r.URL.RawQuery != "" || !websocket.IsWebSocketUpgrade(r) {
		http.Error(out, "forbidden", 403)
		return
	}
	w, expires, status := a.reserve(r)
	if status != 0 {
		http.Error(out, "unavailable", status)
		return
	}
	defer func() { a.mu.Lock(); delete(a.watches, w); a.mu.Unlock() }()
	up := websocket.Upgrader{CheckOrigin: origin, HandshakeTimeout: 4 * time.Second}
	conn, err := up.Upgrade(out, r, nil)
	if err != nil {
		return
	}
	defer conn.Close()
	done := make(chan struct{})
	conn.SetReadLimit(64)
	// The native client sends periodic control pings. No application input.
	_ = conn.SetReadDeadline(time.Now().Add(65 * time.Second))
	var last time.Time
	conn.SetPingHandler(func(s string) error {
		if time.Since(last) < time.Second {
			return errors.New("ping limit")
		}
		last = time.Now()
		_ = conn.SetReadDeadline(last.Add(65 * time.Second))
		return conn.WriteControl(websocket.PongMessage, []byte(s), last.Add(time.Second))
	})
	conn.SetPongHandler(func(string) error { return errors.New("unexpected pong") })
	go func() { defer close(done); _, _, _ = conn.ReadMessage() }()
	expiry := time.NewTimer(time.Until(expires))
	defer expiry.Stop()
	for {
		select {
		case <-done:
			return
		case <-w.stop:
			return
		case <-expiry.C:
			return
		case <-w.wake:
			a.mu.Lock()
			s, ok := a.sessions[w.id]
			a.mu.Unlock()
			if !ok || s.user != w.user || !time.Now().Before(expires) {
				return
			}
			_ = conn.SetWriteDeadline(time.Now().Add(2 * time.Second))
			if conn.WriteMessage(websocket.TextMessage, []byte("sync")) != nil {
				return
			}
			// Coalesce bursts at most ten hints/second/connection.
			select {
			case <-w.stop:
				return
			case <-done:
				return
			case <-expiry.C:
				return
			case <-time.After(100 * time.Millisecond):
			}
		}
	}
}
