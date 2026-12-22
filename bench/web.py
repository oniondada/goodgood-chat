"""Run from project root in an isolated Linux environment. CSV on stdout."""
import base64
import csv
import hashlib
import os
import secrets
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from playwright.sync_api import sync_playwright, expect, Error
from fixture import build
from summary import FIELDS

url = 'https://127.0.0.1:8457'
writer = csv.writer(sys.stdout)
writer.writerow(FIELDS)


def record(metric, i, value):
    writer.writerow(['linux','cloud-x86_64','chromium','headless',metric,i,round(value,3)])


def run(d, pw):
    fixture = d/'fixture.db'
    build(fixture)
    with sqlite3.connect(fixture) as db:
        for i in range(1,31):
            start = time.perf_counter_ns()
            rows = db.execute('SELECT * FROM messages WHERE room=1 ORDER BY id DESC LIMIT 50').fetchall()
            elapsed = (time.perf_counter_ns()-start)/1e6
            assert len(rows)==50 and rows[0][0]==9900 and rows[-1][0]==5000
            record('host_sqlite_ms',i,elapsed)
    cert, key = str(d/'cert.pem'), str(d/'key.pem')
    subprocess.run(['openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','1',
                    '-keyout',key,'-out',cert,'-subj','/CN=127.0.0.1',
                    '-addext','subjectAltName=IP:127.0.0.1'],check=True,stderr=subprocess.DEVNULL)
    public = subprocess.check_output(['openssl','x509','-in',cert,'-pubkey','-noout'])
    der = subprocess.check_output(['openssl','pkey','-pubin','-outform','DER'],input=public)
    pin = base64.b64encode(hashlib.sha256(der).digest()).decode()
    subprocess.run(['go','build','-o',d/'accounts','./cmd/accounts'],check=True)
    path = d/'accounts.db'
    proc = subprocess.Popen([d/'accounts'],env=dict(os.environ,KEY=key,CERT=cert,ACCOUNT_DB=str(path),PORT='8457'))
    try:
        for i in range(1,11):
            browser = pw.chromium.launch(executable_path=shutil.which('chromium'),
                args=['--no-sandbox','--ignore-certificate-errors-spki-list='+pin])
            try:
                assert proc.poll() is None
                page = browser.new_page(is_mobile=True,has_touch=True,viewport={'width':390,'height':844})
                page.set_default_timeout(8000)
                try:
                    page.goto(url)
                except Error as err:
                    if 'ERR_CERT_VERIFIER_CHANGED' not in str(err):
                        raise
                    page.goto(url)
                page.wait_for_selector('#auth')
                for _ in range(100):
                    fcp = page.evaluate("performance.getEntriesByName('first-contentful-paint')[0]?.startTime")
                    if fcp is not None:
                        break
                    page.wait_for_timeout(20)
                record('navigation_fcp_ms',i,fcp)
                user = f'bench{i}'
                password = secrets.token_hex(16)
                page.evaluate('''() => {
                    const events = [
                        ['#login','submit','login',()=>document.querySelectorAll('article').length===100],
                        ['#contacts','click','open',()=>document.querySelectorAll('#log p').length===50],
                        ['#send','submit','send',()=>document.querySelector('#log p:last-child')?.textContent.includes('同步測試')]
                    ]
                    for(const [selector,event,key,done] of events){
                        document.querySelector(selector).addEventListener(event,()=>{
                            performance.mark(key)
                            const obs=new MutationObserver(()=>{
                                if(done()){performance.measure(key+'Done',key);obs.disconnect()}
                            })
                            obs.observe(document.body,{childList:true,subtree:true})
                        },{once:true,capture:true})
                    }
                }''')
                page.fill('#name',user)
                page.fill('#password',password)
                page.click('button[value=register]')
                expect(page.locator('output')).to_contain_text('請登入')
                # Populate only this run's isolated server DB after registration.
                with sqlite3.connect(path) as db:
                    db.execute("ATTACH DATABASE ? AS sample",(str(fixture),))
                    db.execute("INSERT INTO links(src,dst,state) SELECT ?,peer,'friends' FROM sample.contacts",(user,))
                    db.execute("""INSERT INTO texts(room,sender,body,stamp,token)
                        SELECT l.id,CASE WHEN m.sender='self' THEN ? ELSE m.sender END,m.body,m.stamp,printf('%032x',m.id)
                        FROM sample.messages m JOIN sample.contacts c ON c.room=m.room
                        JOIN links l ON l.dst=c.peer AND l.src=? ORDER BY m.id""",(user,user))
                page.fill('#password',password)
                page.click('#login button:first-of-type')
                expect(page.locator('article')).to_have_count(100)
                record('login_to_list_dom_ms',i,page.evaluate("performance.getEntriesByName('loginDone')[0].duration"))
                target = page.locator('article').filter(has_text='peer001').locator('button').first
                target.click()
                expect(page.locator('#log p')).to_have_count(50)
                expect(page.locator('#log p').last).to_contain_text('09900')
                record('open_to_history_dom_ms',i,page.evaluate("performance.getEntriesByName('openDone')[0].duration"))
                page.fill('#body','同步測試')
                page.click('#send button')
                expect(page.locator('#log p').last).to_contain_text('同步測試')
                record('send_to_own_dom_ms',i,page.evaluate("performance.getEntriesByName('sendDone')[0].duration"))
            finally:
                browser.close()
            with sqlite3.connect(path) as db:
                for table in ('reads','texts','bindings','links'):
                    db.execute('DELETE FROM '+table)
    finally:
        proc.terminate()
        proc.wait()


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as folder, sync_playwright() as pw:
        run(Path(folder), pw)
