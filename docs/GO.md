# Go 同步實驗 / Go sync experiment

Use Linux, Go 1.23+ with cgo and a C compiler, Python 3.10+, Playwright and Chromium as in the README. Run from the project root in an isolated environment.

```sh
go mod verify
go test ./...
go build -o /tmp/goodgood .
CHAT_BIN=/tmp/goodgood python3 test.py
python3 test.py
python3 compare.py /tmp/goodgood
PORT=8081 /tmp/goodgood
```

Open http://127.0.0.1:8081/ and http://127.0.0.1:8081/?b in two windows. Use a separate origin for each DB. Never run two servers against the same database. The Go default is go-chat.db. The [go-sqlite3 driver](go-sqlite3-LICENSE.txt) is fetched by Go. No production authentication or E2EE.

## 同步行為
Go 與 Python 共用 JSON、SQLite 格式和長輪詢。Go 以單一 DB 連線序列化操作，先訂閱再查詢，寫入完成才喚醒訂閱者。最多補 100 則。重送使用同一識別碼，Go 對內容不符的重試回覆 409。僅支援單程序，長時間離線後以前景重開取得最新 50 則，更早內容手動載入。永久錯誤的重試仍需改善。

在 localhost 或 HTTPS 首次成功載入並完成 Service Worker 安裝後，可離線重開根路徑。每個角色在同源 localStorage 留下最近 50 則、草稿及待傳佇列，均為明文。測試後清除網站資料，會一併失去未傳內容。勿混用不同資料庫與相同來源。離線時無法確定未讀數。無背景傳送、完整離線歷史或加密備份。選配 Worker 未支援離線重開。

## Reproducible comparison
Linux loopback, fresh temporary SQLite databases, same front end and 105 alternating sends. Each send is followed by a sync request then a duplicate retry outside the timed interval. Drop five warmups. Measure the two HTTP calls together, including Python client overhead. Ready measures process launch through first history response. Peak RSS uses Linux VmHWM. One illustrative run with Go 1.27.5 and Python 3.12:

|Server|Ready ms|p50 ms|p95 ms|Peak RSS KiB|
|---|---:|---:|---:|---:|
|Python|200.3|7.98|27.39|15088|
|Go|28.2|4.21|10.32|12528|

Single run, sequential traffic, no TLS. This does not measure phone install size, cold launch, battery, handset memory, cellular delivery or concurrent capacity. Repeat on target hardware before choosing a stack.
