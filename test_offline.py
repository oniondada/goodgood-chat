"""Run in an isolated Linux environment with Playwright and system Chromium."""
import base64, hashlib, os, secrets, shutil, sqlite3, subprocess, tempfile, time
from playwright.sync_api import sync_playwright, expect

with tempfile.TemporaryDirectory() as d, sync_playwright() as pw:
    key, cert, db = [d+'/'+x for x in ('key.pem','cert.pem','accounts.db')]
    subprocess.run(['openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','1',
                    '-keyout',key,'-out',cert,'-subj','/CN=127.0.0.1',
                    '-addext','subjectAltName=IP:127.0.0.1'],check=True,stderr=subprocess.DEVNULL)
    subprocess.run(['go','build','-o',d+'/accounts','./cmd/accounts'],check=True)
    proc=subprocess.Popen([d+'/accounts'],env=dict(os.environ,KEY=key,CERT=cert,ACCOUNT_DB=db,PORT='8449'))
    origin='https://127.0.0.1:8449'
    try:
        public=subprocess.check_output(['openssl','x509','-in',cert,'-pubkey','-noout'])
        der=subprocess.check_output(['openssl','pkey','-pubin','-outform','DER'],input=public)
        pin=base64.b64encode(hashlib.sha256(der).digest()).decode()
        browser=pw.chromium.launch(executable_path=shutil.which('chromium'),args=['--no-sandbox','--ignore-certificate-errors-spki-list='+pin])
        def persistent(offline=False):
            ctx=pw.chromium.launch_persistent_context(d+'/profile',executable_path=shutil.which('chromium'),
                args=['--no-sandbox','--ignore-certificate-errors-spki-list='+pin],
                viewport={'width':375,'height':812},is_mobile=True,has_touch=True)
            ctx.set_offline(offline)
            page=ctx.pages[0]
            page.goto(origin)
            page.wait_for_selector('#auth',timeout=7000)
            return page
        def new():
            page=browser.new_context(is_mobile=True,has_touch=True,
                                  viewport={'width':375,'height':812}).new_page()
            page.on('pageerror',lambda e:print(str(e)[:150]))
            page.goto(origin)
            page.wait_for_selector('#auth')
            return page
        def post(page,path,data=None,csrf='',source=origin):
            return page.request.post(origin+'/'+path,ignore_https_errors=True,data=data or {},headers={'Origin':source,
                                      'X-Session':csrf,'Content-Type':'application/json'})
        def click(page,label):
            page.get_by_role('button',name=label,exact=True).click(timeout=6000)
        def signin(page,name,password,register=False):
            page.fill('#name',name)
            if register:
                page.fill('#password',password)
                click(page,'註冊')
                expect(page.locator('output')).to_contain_text('請登入')
            page.fill('#password',password)
            with page.expect_response('**/login') as res:
                click(page,'登入')
            expect(page.locator('#title')).to_contain_text(name)
            return res.value.json()[0]
        a,b,c=persistent(),new(),new()
        assert post(c,'sync',{'room':1}).status==401
        assert post(c,'register',source='https://example.org').status==403
        passwords=[secrets.token_hex(16) for _ in range(3)]
        ka,kb,kc=[signin(page,name,password,True) for page,name,password in zip(
            (a,b,c),('alice','bobby','carol'),passwords)]
        cookie=a.context.cookies()[0]
        assert cookie['secure'] and cookie['httpOnly'] and cookie['sameSite']=='Strict'
        assert post(a,'contacts').status==403
        assert post(a,'contacts',csrf=ka,source='https://example.org').status==403
        def invite():
            a.fill('#friend',b.input_value('#code'))
            click(a,'送出邀請')
            expect(b.locator('#contacts')).to_contain_text('alice')
            return post(a,'contacts',csrf=ka).json()[0][0]
        room=invite()
        assert post(a,'sync',{'room':room},ka).status==403
        assert post(a,'accept',{'room':room},ka).status==403
        click(b,'拒絕')
        expect(a.locator('#contacts')).not_to_contain_text('bobby')
        room=invite()
        click(b,'接受')
        click(a,'聊天')
        click(b,'聊天')
        a.fill('#body','測試早安')
        click(a,'傳送')
        expect(b.locator('#log')).to_contain_text('測試早安')
        b.fill('#body','測試回覆')
        click(b,'傳送')
        expect(a.locator('#log')).to_contain_text('測試回覆')
        for endpoint in ('sync','send','block','accept','reject','unblock'):
            assert post(c,endpoint,{'room':room},kc).status==403
        assert post(c,'contacts',csrf=kc).json()==[]
        assert post(c,'sync',{'room':room,'who':'alice'},kc).status==400
        print('PASS independent registration, login, CSRF, invite/reject/accept, chat and isolation')
        def save(page):
            click(page,'建立離線副本')
            page.wait_for_selector('#issuedKey',timeout=5000)
            secret=page.input_value('#issuedKey')
            assert len(secret)==96
            click(page,'已另存解鎖碼')
            return secret
        def unlock(page,name,key):
            page.fill('#name',name)
            page.fill('#secret',key)
            click(page,'離線解鎖')
        def reopen(page):
            ctx=page.context
            page.close()
            page=ctx.new_page()
            page.goto(origin)
            expect(page.locator('#auth')).to_be_visible()
            assert not page.locator('#log').text_content()
            return page
        def restore(page,key):
            page.fill('#secret',key)
            page.once('dialog',lambda dialog:dialog.accept())
            click(page,'解鎖並恢復待傳')
        def stored(page):
            return page.evaluate('JSON.stringify(localStorage)')
        a.fill('#body','副本草稿')
        print('SW',a.evaluate('navigator.serviceWorker.controller?.state'),a.locator('#vault').is_visible())
        key_a=save(a)
        assert not any(x in stored(a) for x in [key_a,ka,'alice','副本草稿','測試早安',passwords[0]])
        assert a.context.cookies()[0]['expires']==-1
        a.context.close()
        a=persistent(True)
        print('restored cookie metadata',[(x['name'],x['expires']) for x in a.context.cookies()]); assert all(x['expires']==-1 for x in a.context.cookies())
        assert a.locator('#history').text_content()==''
        saved=a.evaluate('localStorage.getItem(localStorage.key(0))')
        a.evaluate('''()=>{const k=localStorage.key(0),r=JSON.parse(localStorage[k])
            r.cipher=(r.cipher[0]==='f'?'0':'f')+r.cipher.slice(1)
            localStorage[k]=JSON.stringify(r)}''')
        unlock(a,'alice',key_a)
        expect(a.locator('output')).to_contain_text('無法解鎖')
        expect(a.locator('#reader')).to_be_hidden()
        a.evaluate('(raw)=>localStorage.setItem(localStorage.key(0),raw)',saved)
        unlock(a,'carol',key_a)
        expect(a.locator('output')).to_contain_text('無法解鎖')
        unlock(a,'alice',key_a[:32]+secrets.token_hex(32))
        expect(a.locator('output')).to_contain_text('無法解鎖')
        unlock(a,'alice',key_a)
        expect(a.locator('#history')).to_contain_text('測試早安')
        expect(a.locator('#edit')).to_have_value('副本草稿')
        for i in range(3):
            a.fill('#edit',f'離線文字{i}')
            click(a,'加入待傳')
            expect(a.locator('#pendingCount')).to_have_text(f'待傳 {i+1}')
        a.fill('#edit','重開草稿')
        click(a,'保存草稿')
        expect(a.locator('output')).to_have_text('草稿已保存')
        other=a.context.new_page()
        other.goto(origin)
        unlock(other,'alice',key_a)
        expect(other.locator('#reader')).to_be_visible()
        expect(a.locator('#reader')).to_be_hidden()
        assert not a.locator('#history').text_content()
        click(other,'鎖定')
        other.close()
        a=reopen(a)
        unlock(a,'alice',key_a)
        expect(a.locator('#edit')).to_have_value('重開草稿')
        expect(a.locator('#pendingCount')).to_have_text('待傳 3')
        click(a,'鎖定')
        assert a.locator('#history').text_content()==''
        print('PASS offline reopen, wrong identity/key, saved draft and queue')
        a.context.set_offline(False)
        assert post(a,'me').status in (401,403)
        assert post(a,'send',{'room':room,'body':'拒絕','token':secrets.token_hex(16)}).status in (401,403)
        signin(a,'carol',passwords[2])
        expect(a.locator('#vault')).to_be_hidden()
        assert '重開草稿' not in a.locator('body').inner_text()
        click(a,'登出')
        expect(a.locator('output')).to_have_text('已登出')
        ka=signin(a,'alice',passwords[0])
        click(a,'聊天')
        expect(a.locator('#log')).to_contain_text('測試早安')
        restore(a,key_a)
        expect(a.locator('#body')).to_have_value('重開草稿')
        expect(b.locator('#log')).to_contain_text('離線文字2',timeout=10000)
        a.fill('#body','')
        restore(a,key_a)
        expect(a.locator('#body')).to_have_value('重開草稿')
        expect(a.locator('#queue')).to_be_empty()
        with sqlite3.connect(db) as conn:
            assert conn.execute("SELECT body FROM texts WHERE body LIKE '離線文字%' ORDER BY id").fetchall()==[(f'離線文字{i}',) for i in range(3)]
        print('PASS account switch, authenticated restore, sequence and replay deduplication')
        click(b,'返回')
        click(b,'封鎖')
        expect(a.locator('#chat')).to_be_hidden(timeout=10000)
        assert stored(a)=='{}'
        assert post(a,'binding',{'room':room},ka).status==403
        click(b,'解除封鎖')
        expect(b.locator('#contacts')).not_to_contain_text('alice')
        invite()
        click(b,'接受')
        click(a,'聊天')
        expect(a.locator('#body')).to_be_enabled()
        key2=save(a)
        a.context.set_offline(True)
        click(a,'登出')
        assert stored(a)=='{}'
        a=reopen(a)
        unlock(a,'alice',key2)
        expect(a.locator('output')).to_contain_text('無法解鎖')
        print('PASS block purge, new room and offline logout')
        a.context.set_offline(False)
        signin(a,'alice',passwords[0])
        click(a,'聊天')
        expect(a.locator('#body')).to_be_enabled()
        save(a)
        a.context.clear_cookies()
        expect(a.locator('#auth')).to_be_visible(timeout=8000)
        assert stored(a)=='{}'
        print('PASS session invalidation, browser process restart, tamper and tab lock')
        a.context.close()
    finally:
        proc.terminate()
        proc.wait()
