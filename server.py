import json, os, sqlite3, time
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Condition

base = Path(__file__).parent
db = sqlite3.connect(os.getenv('DB', base/'chat.db'), check_same_thread=False)
lock = Condition()
db.executescript("""
CREATE TABLE IF NOT EXISTS messages(id INTEGER PRIMARY KEY, sender INTEGER, body TEXT, stamp INTEGER, token TEXT UNIQUE);
CREATE TABLE IF NOT EXISTS seen(person INTEGER PRIMARY KEY, upto INTEGER);
INSERT OR IGNORE INTO seen VALUES(0,0),(1,0);
""")
if not db.execute('SELECT 1 FROM messages').fetchone():
    with db:
        for i, body in enumerate(['週六去淡水騎車嗎？','好啊！幾點集合？','早上九點，捷運站一號出口見 🚲']):
            db.execute('INSERT INTO messages VALUES(NULL,?,?,?,?)',(1-i%2,body,int(time.time()-300+60*i),str(i)))

class Handler(BaseHTTPRequestHandler):
    def reply(self, data, mime='application/json'):
        self.send_response(200)
        self.send_header('Content-Type',mime)
        self.send_header('Content-Length',str(len(data)))
        self.send_header('Cache-Control','no-store')
        self.end_headers()
        try:
            self.wfile.write(data)
        except ConnectionError:
            pass

    def do_GET(self):
        page = self.path.split('?')[0]
        if page in ('/','/index.html'):
            self.reply((base/'index.html').read_bytes(),'text/html; charset=utf-8')
        elif page == '/sw.js':
            self.reply((base/'sw.js').read_bytes(),'text/javascript')
        elif page == '/app.webmanifest':
            self.reply((base/'app.webmanifest').read_bytes(),'application/manifest+json')
        else:
            self.send_error(404)

    def do_POST(self):
        try:
            size = int(self.headers['Content-Length'])
            if not 0 < size <= 16000 or self.headers['Content-Type'] != 'application/json':
                raise ValueError
            p = json.loads(self.rfile.read(size))
            who = p['who']
            if type(who)!=int or who not in (0,1):
                raise ValueError
            with lock, db:
                latest = db.execute('SELECT max(id) FROM messages').fetchone()[0]
                if self.path == '/history':
                    before = p.get('before', latest + 1)
                    if type(before) != int or not 0 < before < 2**63:
                        raise ValueError
                    rows = db.execute('SELECT * FROM messages WHERE id<? ORDER BY id DESC LIMIT 51', (before,)).fetchall()
                    page = rows[:50][::-1]
                    older = len(rows) > 50
                    unseen = 0
                    if older:
                        unseen = db.execute('SELECT count(*) FROM messages WHERE sender!=? AND id<? AND id>(SELECT upto FROM seen WHERE person=?)', (who, page[0][0], who)).fetchone()[0]
                    result = [page, older, unseen]
                elif self.path == '/sync':
                    cursor = p['cursor']
                    if type(cursor)!=int or cursor<0:
                        raise ValueError
                    if latest == cursor:
                        lock.wait(15)
                    result = db.execute('SELECT * FROM messages WHERE id>? ORDER BY id LIMIT 100',(cursor,)).fetchall()
                elif self.path == '/send':
                    body, token = p['body'].strip(), p['token']
                    if not 0<len(body)<=1000 or not isinstance(token,str) or len(token)!=32:
                        raise ValueError
                    db.execute('INSERT OR IGNORE INTO messages VALUES(NULL,?,?,?,?)',(who,body,int(time.time()),token))
                    result = db.execute('SELECT * FROM messages WHERE token=?',(token,)).fetchone()
                    lock.notify_all()
                elif self.path == '/read':
                    upto = p['upto']
                    if type(upto)!=int or not 0<=upto<=latest:
                        raise ValueError
                    db.execute('UPDATE seen SET upto=max(upto,?) WHERE person=?',(upto,who))
                    result = []
                else:
                    raise ValueError
                seen = db.execute('SELECT upto FROM seen WHERE person=?',(who,)).fetchone()[0]
            self.reply(json.dumps([result,seen]).encode())
        except (KeyError,ValueError,TypeError,AttributeError,OverflowError):
            self.send_error(400)

if __name__=='__main__':
    ThreadingHTTPServer(('127.0.0.1',int(os.getenv('PORT','8080'))),Handler).serve_forever()
