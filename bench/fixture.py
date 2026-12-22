"""Generate disposable synthetic data. Never open an existing file for writing."""
import sqlite3
import sys
from pathlib import Path

SCHEMA = """
CREATE TABLE contacts(room INTEGER PRIMARY KEY, peer TEXT UNIQUE);
CREATE TABLE messages(id INTEGER PRIMARY KEY, room INTEGER, sender TEXT, body TEXT, stamp INTEGER);
CREATE INDEX history ON messages(room,id);
"""


def build(path):
    Path(path).touch(exist_ok=False)
    db = sqlite3.connect(path)
    with db:
        db.executescript(SCHEMA)
        db.executemany("INSERT INTO contacts VALUES (?,?)",
                       [(i, f"peer{i:03}") for i in range(1, 101)])
        db.executemany("INSERT INTO messages VALUES (?,?,?,?,?)",
                       [(i, i % 100 + 1, f"peer{i%100+1:03}" if i // 100 % 2 else "self",
                         f"測試訊息 {i:05} "+("週末一起騎車嗎？🚲 " * (1 + i % 3)),
                         1700000000+i) for i in range(10000)])
    db.close()


if __name__ == "__main__":
    build(sys.argv[1])
