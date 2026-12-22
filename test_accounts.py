"""Run in an isolated Linux environment with Playwright and system Chromium."""
import os, secrets, shutil, sqlite3, subprocess, tempfile, time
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
        browser=pw.chromium.launch(executable_path=shutil.which('chromium'),args=['--no-sandbox'])
        def new():
            page=browser.new_context(ignore_https_errors=True,is_mobile=True,has_touch=True,
                                  viewport={'width':375,'height':812}).new_page()
            page.goto(origin)
            page.wait_for_selector('#auth')
            return page
        def post(page,path,data=None,csrf='',source=origin):
            return page.request.post(origin+'/'+path,data=data or {},headers={'Origin':source,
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
        a,b,c=[new() for _ in range(3)]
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
        # A second device receives unread counts independently of the open chat.
        device=new()
        kd=signin(device,'alice',passwords[0])
        a.context.set_offline(True)
        a.fill('#body','斷線佇列')
        click(a,'傳送')
        expect(a.locator('#queue')).to_contain_text('待傳 1')
        a.fill('#body','斷線草稿')
        for i in range(105):
            item={'room':room,'body':f'補齊{i}','token':secrets.token_hex(16)}
            cursor=post(b,'send',item,kb).json()
        assert post(b,'send',item,kb).json()==cursor
        assert post(b,'send',dict(item,body='conflict'),kb).status==409
        expect(device.locator('#contacts')).to_contain_text('未讀 105',timeout=10000)
        a.context.set_offline(False)
        expect(a.locator('#log p')).to_have_count(108,timeout=20000)
        assert [m.split('補齊')[1].startswith(str(i)) for i,m in enumerate(
            a.locator('#log p').all_text_contents()[2:107])].count(True)==105
        expect(a.locator('#body')).to_have_value('斷線草稿')
        expect(a.locator('#queue')).to_be_empty()
        a.locator('#log').evaluate('el=>el.scrollTop=el.scrollHeight')
        expect(device.locator('#contacts')).not_to_contain_text('未讀',timeout=10000)
        click(device,'聊天')
        expect(device.locator('#log p')).to_have_count(50)
        click(device,'載入更早訊息')
        expect(device.locator('#log p')).to_have_count(100)
        click(device,'載入更早訊息')
        expect(device.locator('#log p')).to_have_count(108)
        print('PASS 105-message gap, offline queue, draft, unread on second device, history')
        def lose_ack(route):
            assert route.fetch().ok
            route.abort()
        a.route('**/send',lose_ack,times=1)
        a.fill('#body','回覆遺失')
        click(a,'傳送')
        expect(a.locator('#queue')).to_be_empty(timeout=15000)
        expect(b.locator('#log')).to_contain_text('回覆遺失',timeout=10000)
        assert b.locator('#log p').filter(has_text='回覆遺失').count()==1
        a.route('**/send',lambda r:r.fulfill(status=400,json='拒絕'),times=1)
        a.fill('#body','永久錯誤')
        click(a,'傳送')
        expect(a.locator('#queue')).to_contain_text('未送出 1')
        device.context.set_offline(True)
        device.fill('#body','封鎖前待傳')
        click(device,'傳送')
        click(b,'返回')
        click(b,'封鎖')
        expect(b.locator('#contacts')).to_contain_text('解除封鎖')
        for page,k in [(a,ka),(b,kb)]:
            for path in ('send','sync'):
                assert post(page,path,{'room':room},k).status==403
        device.context.set_offline(False)
        expect(device.locator('#chat')).to_be_hidden(timeout=10000)
        assert device.locator('#body').is_disabled()
        assert post(a,'unblock',{'room':room},ka).status==403
        click(b,'解除封鎖')
        expect(b.locator('#contacts')).not_to_contain_text('alice')
        assert post(a,'sync',{'room':room},ka).status==403
        expect(a.locator('#chat')).to_be_hidden()
        room2=invite()
        assert room!=room2
        click(b,'接受')
        click(a,'聊天')
        assert post(a,'sync',{'room':room2},ka).json()==[]
        a.fill('#body','未送出草稿')
        click(a,'登出')
        a.wait_for_selector('#auth')
        assert post(a,'me').status==401
        a.context.add_cookies([cookie])
        assert post(a,'sync',{'room':room2},ka).status==401
        signin(a,'carol',passwords[2])
        assert a.input_value('#body')==''
        assert not a.evaluate('localStorage.length+sessionStorage.length')
        assert not a.locator('#log').inner_text()
        assert a.evaluate('document.documentElement.scrollWidth<=innerWidth')
        print('PASS block, unblock, new conversation, logout replay and browser account switch')
        click(a,'登出')
        a.wait_for_selector('#auth')
        def attempt(name):
            return post(a,'login',{'name':name,'password':secrets.token_hex(16)})
        assert attempt('alice').json()==attempt('nobody').json()
        assert 429 in [attempt('nobody').status for _ in range(6)]
        with sqlite3.connect(db) as conn:
            assert all(row[0].startswith(b'$2') for row in conn.execute('SELECT hash FROM users'))
        with sqlite3.connect(db) as conn:
            assert conn.execute("SELECT count(*) FROM texts WHERE body IN ('永久錯誤','封鎖前待傳')").fetchone()[0]==0
        device.context.set_offline(True)
        click(device,'登出')
        expect(device.locator('#auth')).to_be_visible()
        device.context.set_offline(False)
        device.reload()
        expect(device.locator('#auth')).to_be_visible()
        assert post(device,'me').status in (401,403)
        # In-flight retry cannot cross an account change in another tab.
        other=b.context.new_page()
        other.goto(origin)
        expect(other.locator('#auth')).to_be_visible()
        click(b,'聊天')
        b.route('**/send',lambda route:route.abort())
        b.fill('#body','不可跨帳號')
        click(b,'傳送')
        expect(b.locator('#queue')).to_contain_text('待傳')
        signin(other,'carol',passwords[2])
        expect(b.locator('#auth')).to_be_visible()
        assert b.locator('#body').is_disabled()
        assert b.locator('#queue').text_content()==''
        assert post(b,'sync',{'room':room2},kb).status==403
        assert post(other,'contacts',csrf=kb).status==403
        assert not b.evaluate('localStorage.length+sessionStorage.length')
        print('PASS lost ack, permanent errors, blocked queue, offline logout and multi-tab switch')
        print('PASS generic errors, throttling and bcrypt storage')
    finally:
        proc.terminate()
        proc.wait()
