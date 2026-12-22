from playwright.sync_api import sync_playwright, expect
import os, subprocess, sys, tempfile, time, shutil
with tempfile.TemporaryDirectory() as d, sync_playwright() as pw:
    def start():
        p=subprocess.Popen(([os.environ['CHAT_BIN']] if 'CHAT_BIN' in os.environ else [sys.executable,'server.py']),env=dict(os.environ,PORT='8119',DB=d+'/test.db'),stderr=subprocess.DEVNULL)
        time.sleep(.3)
        assert p.poll() is None
        return p
    p=start()
    try:
        browser=pw.chromium.launch(executable_path=shutil.which('chromium'),args=['--no-sandbox'])
        a,b=[browser.new_page(viewport={'width':w,'height':h},is_mobile=True,has_touch=True) for w,h in [(390,844),(360,740)]]
        url='http://127.0.0.1:8119/'
        a.goto(url)
        a.wait_for_selector('strong')
        print('loadEventEnd ms, encoded HTML bytes',a.evaluate('()=>{let n=performance.getEntriesByType("navigation")[0];return [n.loadEventEnd,n.encodedBodySize]}'))
        a.screenshot(path='list.png')
        b.goto(url)
        b.select_option('select','1')
        a.click('#row')
        def send(page,msg):
            page.fill('input',msg)
            page.click('#send')
        send(a,'收到！我帶早餐，你想吃什麼？')
        b.wait_for_selector('strong')
        b.click('#row')
        expect(b.locator('p').last).to_have_text('收到！我帶早餐，你想吃什麼？')
        send(b,'蛋餅加辣，謝謝你！')
        expect(a.locator('p').last).to_have_text('蛋餅加辣，謝謝你！')
        a.screenshot(path='chat.png')
        assert a.title()=="GoodGood Chat"
        assert a.evaluate("document.documentElement.scrollWidth<=innerWidth")
        for page in (a,b):
            assert page.evaluate('document.documentElement.scrollWidth<=innerWidth')
        print('PASS two-way, unread, viewport 390x844 & 360x740')
        p.terminate();p.wait()
        a.evaluate('navigator.serviceWorker.ready.then(()=>true)')
        a.fill('input','離線草稿')
        a.reload()
        expect(a.locator('input')).to_have_value('離線草稿')
        expect(a.locator('p').last).to_have_text('蛋餅加辣，謝謝你！')
        send(a,'重連測試')
        a.wait_for_selector('text=待傳送')
        a.reload()
        expect(a.locator('input')).to_have_value('')
        expect(a.locator('p').last).to_have_text('重連測試')
        print('PASS offline reload, draft, outbox')
        p=start()
        expect(b.locator('p').last).to_have_text('重連測試',timeout=25000)
        expect(a.locator('#status')).to_have_text('已連線')
        time.sleep(.3)
        p.terminate();p.wait();p=start()
        b.reload()
        expect(b.locator('p')).to_have_count(6)
        expect(b.locator('p').last).to_have_text('重連測試')
        b.click('#back')
        b.reload()
        expect(b.locator("#preview")).to_contain_text("重連測試")
        expect(b.locator('strong')).to_be_hidden()
        print('PASS stopped server, queued send, reconnect, second restart, reload, 6 messages, read cursor')
        for i in range(105):
            response=a.request.post(url+'send',data={'who':0,'body':f'歷史{i}','token':f'{i:032x}'})
            assert response.ok
        b.reload()
        expect(b.locator('strong')).to_have_text('105')
        b.click('#row')
        expect(b.locator('p')).to_have_count(50)
        expect(b.locator('p').first).to_have_text('歷史55')
        b.click('#older')
        expect(b.locator('p')).to_have_count(100)
        expect(b.locator('p').first).to_have_text('歷史5')
        assert b.locator('p').nth(50).bounding_box()['y'] < 740
        b.click('#older')
        expect(b.locator('p')).to_have_count(111)
        expect(b.locator('#older')).to_have_count(0)
        assert len(set(b.locator('p').all_text_contents()))==111
        print('PASS 111 messages, 105 unread, 50 + 50 + 11')
    finally:
        p.terminate();p.wait()
