package main

import (
	"net/http/httptest"
	"testing"
)

func TestConcurrentRetries(t *testing.T) {
	s, err := openStore(":memory:")
	if err != nil {
		t.Fatal(err)
	}
	defer s.db.Close()
	who := int64(0)
	p := request{Who: &who, Body: "retry", Token: "0123456789abcdef0123456789abcdef"}
	results := make(chan error, 16)
	for i := 0; i < cap(results); i++ {
		go func() { _, err := s.handle(httptest.NewRequest("POST", "/send", nil), p); results <- err }()
	}
	for i := 0; i < cap(results); i++ {
		if err := <-results; err != nil {
			t.Fatal(err)
		}
	}
	rows, err := s.rows("SELECT * FROM messages WHERE id>3")
	if err != nil || len(rows) != 1 {
		t.Fatalf("rows=%v err=%v", rows, err)
	}
	p.Body = "changed"
	if _, err = s.handle(httptest.NewRequest("POST", "/send", nil), p); err != conflict {
		t.Fatal("expected conflict")
	}
}
