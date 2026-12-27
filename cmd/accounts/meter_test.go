package main

import (
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"sync/atomic"
	"testing"
	"time"
)

type meter struct {
	net.Listener
	bytes atomic.Int64
}
type link struct {
	net.Conn
	m *meter
}

func (m *meter) Accept() (net.Conn, error) {
	c, e := m.Listener.Accept()
	if e != nil {
		return nil, e
	}
	return &link{c, m}, nil
}
func (c *link) Read(b []byte) (int, error) {
	n, e := c.Conn.Read(b)
	c.m.bytes.Add(int64(n))
	return n, e
}
func (c *link) Write(b []byte) (int, error) {
	n, e := c.Conn.Write(b)
	c.m.bytes.Add(int64(n))
	return n, e
}

// Test binary only. No control endpoints are added to the application.
func TestMeter(t *testing.T) {
	dir := os.Getenv("GG_METER")
	if dir == "" {
		t.Skip("run through research/cost/poll.py")
	}
	host := "127.0.0.1:18467"
	a := newApp(filepath.Join(dir, "probe.db"), host)
	defer a.db.Close()
	l, err := net.Listen("tcp", host)
	must(err)
	m := &meter{Listener: l}
	var down atomic.Bool
	srv := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/events" && down.Load() {
			http.Error(w, "test outage", 503)
			return
		}
		a.ServeHTTP(w, r)
	}), ReadTimeout: 5 * time.Second, WriteTimeout: 15 * time.Second, IdleTimeout: 30 * time.Second}
	go func() {
		for range time.Tick(20 * time.Millisecond) {
			_, err := os.Stat(filepath.Join(dir, "outage"))
			if down.Swap(err == nil) == false && err == nil {
				a.mu.Lock()
				for w := range a.watches {
					select {
					case <-w.stop:
					default:
						close(w.stop)
					}
				}
				a.mu.Unlock()
			}
			file := filepath.Join(dir, "bytes")
			if os.WriteFile(file+".tmp", []byte(strconv.FormatInt(m.bytes.Load(), 10)), 0600) != nil {
				return
			}
			if os.Rename(file+".tmp", file) != nil {
				return
			}
		}
	}()
	t.Fatal(srv.ServeTLS(m, os.Getenv("CERT"), os.Getenv("KEY")))
}
