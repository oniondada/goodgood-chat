# Phase 1 · 帳號與好友 / Accounts and friends

This branch adds a separate local HTTPS application. The root Go command, Python and Worker remain unauthenticated benchmarks. Never expose them or this prototype to public traffic.

## 本機試用
Linux，Go 1.23+、cgo、C 編譯器、OpenSSL 及支援 BroadcastChannel 的現代瀏覽器。在專案根目錄執行：

```sh
./run-accounts.sh
```

使用獨立測試瀏覽器設定檔，開啟 https://127.0.0.1:8443/ 。指令產生一天有效的本機自簽憑證，瀏覽器會提示未受信任。僅在自己的隔離測試環境使用。也可提供受信任的本機 CERT 與 KEY 檔案路徑，執行 go run ./cmd/accounts。不要把金鑰提交至 Git。不同連接埠仍可能共用 Cookie，請勿與其他不受信任的服務共用主機。

使用兩個獨立瀏覽器設定檔，各自註冊虛構帳號並登入。將乙的好友碼貼到甲的邀請欄，乙接受後雙方可聊天。註冊不驗證真實姓名或 Email。請用獨立測試密碼。封鎖立即停止後續伺服器存取，已交付的副本無法收回。解除後須重新邀請，產生新對話。帳號與訊息保存在 accounts.db，可由 ACCOUNT_DB 自訂。伺服器重啟會使所有登入失效。

## Verify
Run from the root with the Linux Chromium and Playwright setup in README. Browser automation uses a disposable local TLS certificate, temporary DB and isolated profiles. Use an isolated machine because the test launches Chromium without its sandbox.

```sh
go test ./...
go vet ./...
go mod verify
python3 test_accounts.py
python3 test.py
go build -o /tmp/goodgood-base .
CHAT_BIN=/tmp/goodgood-base python3 test.py
```

## 安全邊界與待辦
- 密碼使用 [Go bcrypt](x-crypto-LICENSE.txt)，成本 11，12–72 位元組。帳號限 ASCII，不分大小寫。註冊重複與成功訊息相同，登入不存在帳號仍驗算虛擬雜湊。僅接受隨機好友碼，沒有帳號目錄。好友碼可長期重用，後續須支援換碼。
- 單程序記憶體固定一分鐘視窗，每帳號 6 次、全站 40 次登入或註冊，每人 20 次邀請。重新啟動會重設，惡意流量仍可能造成拒絕服務。bcrypt 和資料庫操作共用鎖，限小規模測試。
- 256 位元隨機 session，8 小時絕對期限，登出撤銷當前 session。Secure、HttpOnly、SameSite Strict、限定主機。API 驗證 HTTPS、Host、Origin 及 JSON，已登入操作另外核對 session 專屬 CSRF 值。伺服器由 session 取得身分，依邀請方向、成員資格與好友狀態逐次授權。
- 所有訊息為明文，封鎖後舊資料仍留在資料庫。尚無清除期限、匯出、帳號恢復、全裝置撤銷、Email 驗證、OAuth、Passkey、E2EE 或正式安全審計。未使用真實聯絡人或外部服務。
- 前景約 1.5 秒輪詢，先取最近 50 則。草稿及重試識別碼僅於目前對話記憶體保留，斷線後需手動重送。離開、登出或重新載入即清除。登出需連線取得確認。此獨立入口尚未移植示範版的未讀數、離線重開及自動補送。下一步先測多分頁、斷線與撤銷競態，再加入分帳號本機儲存。
