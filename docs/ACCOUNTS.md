# Phase 2a · 帳號與好友 / Accounts and friends

[Phase 2b · 離線副本操作與威脅模型](OFFLINE.md)（以下原有記憶體限制適用於未建立副本的預設流程）。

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
- 256 位元隨機 session，8 小時絕對期限，在線登出撤銷當前 session。Secure、HttpOnly、SameSite Strict、限定主機。API 驗證 HTTPS、Host、Origin 及 JSON，登入後所有 API 另核對僅由登入回傳、保存在該分頁記憶體的 session 驗證值。伺服器由 session 取得身分，依邀請方向、成員資格與好友狀態逐次授權。
- 所有訊息為明文，封鎖後舊資料仍留在資料庫。尚無清除期限、匯出、帳號恢復、全裝置撤銷、Email 驗證、OAuth、Passkey、E2EE 或正式安全審計。未使用真實聯絡人或外部服務。

## Phase 2a 同步與隱私

- 分頁重新載入一律重新登入。每次登入換新 session，其他分頁透過 BroadcastChannel 鎖定，伺服器會拒絕舊驗證值。離線登出先銷毀當頁狀態，若未收到確認，遠端 session 可能持續至到期、下次相同 Cookie 登入或重啟。已發出的請求可能已生效。背景頁回前景需連線覆核好友狀態才重新顯示內容。
- 僅在已登入且已開啟的對話支援離線撰寫與排隊。草稿、待傳及歷史僅放在目前分頁記憶體，依登入工作階段及對話隔離，返回清單再開啟時先重新授權。伺服器拒絕、封鎖、登出、重新載入或關閉會清除對應狀態。沒有離線冷啟、加密儲存或 E2EE。無網路時無法得知其他裝置剛進行的封鎖，已顯示的文字無法遠端收回。
- 前景每 1.5 秒輪詢。首次讀最新 50 則，往前用 before，補漏用 after 依伺服器 ID 升序取滿 50 再續取。ID 全站共用，不假設單一對話連號。讀到畫面底端才送出該對話已讀位置，依帳號單調遞增。初次開啟會將當時更早的訊息一併視為已讀。歷史頁在此分頁內保留，尚未設定記憶體上限。
- 每個對話依序重試，識別碼由瀏覽器隨機產生，伺服器依對話、寄件者和識別碼去重。網路、408、429 及 5xx 延後 1–16 秒再試，其他永久錯誤停止重送並顯示失敗數。跨裝置同步已確認訊息和已讀位置，不同步草稿。保留 HTTP 作為恢復通道，後續 WebSocket 僅作喚醒通知，重連仍以游標重新授權補齊。
- 測試涵蓋 105 則斷線補齊、雙工作階段未讀、遺失確認、永久錯誤、封鎖待傳、換帳號與離線登出。只在隔離的本機 Chromium 驗證，尚無真機或正式安全審計。[加密候選評估](ADR-001-e2ee.md)
