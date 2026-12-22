# Mobile comparison kit · 手機效能與功能比較

[選型及安全前提](../docs/ADR-002-mobile.md) · [HTTPS 測試入口](../docs/ACCOUNTS.md) · [原始樣本](web-sample.csv)

## 重現 Web 測試
從專案根目錄使用 Go、cgo、OpenSSL、Python 3、Playwright 和系統 Chromium。只在隔離 Linux 測試環境執行，瀏覽器停用沙箱，暫時信任本次產生的自簽憑證公鑰。程序在 127.0.0.1:8457 建立暫存 Go 帳號版，測試結束移除資料。無外部帳號、網站或金鑰。

```sh
python3 bench/web.py > /tmp/web.csv
python3 bench/summary.py /tmp/web.csv
python3 bench/summary.py bench/web-sample.csv
python3 bench/fixture.py /tmp/mobile-fixture.db
```

最後一行供裝置測試單獨產生全新資料庫，目標已存在時拒絕覆寫。將檔案作為測試資源複製到各客戶端沙箱，正式安裝大小另建不含該檔案的相同設定版本。100 個對話、每個 100 則，共 10,000 則繁中及 emoji 訊息。room=1 的最新 50 則 id 從 9900 到 5000，每次減 100。對話列表按 room 降序。既有 Web 版以好友列表為基準，沒有原生 SQLite，另測 Python 主機 SQLite 連續查詢，不混入手機成績。

## 同一組功能契約
- 固定選 peer001。啟動分兩組，未登入顯示鎖定頁、已解鎖合成資料顯示可操作列表。輸入密碼、登入驗證和資料解密不得算成純 UI 時間。SQLite 以相同索引及查詢載入，再反轉為時間順序。冷 DB 與同連線暖查詢分開記。
- 帳號版 API 一律同來源 HTTPS POST JSON。原服務限 loopback 且驗證 Host/Origin。實機先用內嵌合成資料跑離線項，聯網項需另備受信任且裝置可達的隔離測試端，不能直接把手機 localhost 當開發機。不要關閉憑證驗證。沒有該端點就將聯網項留空。
- /register 與 /login 送 name、password。登入回應為 [分頁驗證值,存活秒數]，配合安全 Cookie；/me、/contacts 及其後請求帶 X-Session。原生測試需以伺服器接受的 Origin 發送，登入資料僅放記憶體。/contacts 每列 [room,src,dst,state,未讀數,binding]。只開 friends，使用回傳 room，不把合成資料的 room 當伺服器 ID。
- /sync 送 room，最新頁或 before 頁降序，after 補漏升序，最多 50 則，每列 [id,sender,body,stamp]，時間為 Unix 秒。/send 送 room、body、32 位十六進位隨機 token，回傳伺服器 id。重試沿用 token。/read 送 room、upto。驗收延續 105 則缺口、確認遺失、對方封鎖及重新邀請、更換帳號與離線重開，測試見 test_accounts.py 和 test_offline.py。測試報表不記錄密碼、權杖、解鎖碼、裝置序號或聊天內容。

## 真機測試卡
每個系統使用同一台實機交替跑兩種客戶端。記錄匿名機型、OS、編譯器、Git 提交、電池健康、溫度、更新率與網路。相同亮度、字級、電量範圍和省電設定，關閉其他前景負載，降溫後交換順序。記錄失敗與重試原因。每組 3 次預熱不計，30 次冷啟、30 次暖啟分列。測試版僅檢查功能。以實機 release 量體積與啟動，另用 profile 做診斷，禁止混合 [Flutter build modes](https://docs.flutter.dev/testing/build-modes)。不得用模擬器耗電替代實機。

|指標|固定操作與採集|
|---|---|
|cold_first_ms / cold_ready_ms|保留資料、終止程序再啟動。分開記錄第一畫面與第 100 筆列表資料可操作時間。iOS 用 [XCTest launch](https://developer.apple.com/documentation/xctest/xctapplicationlaunchmetric) 及 signpost，Android 用 [Macrobenchmark](https://developer.android.com/topic/performance/benchmarking/macrobenchmark-metrics) StartupTimingMetric 和 reportFullyDrawn。Flutter 使用相同 OS 外部量測。|
|download_bytes / install_bytes|相同 CPU 架構、精簡後、排除測資和除錯符號。用 iOS App Size Report、Android 裝置對應分割包與安裝後佔用，下載與安裝分開。不要直接比較 IPA 和 AAB。[包體量測](https://docs.flutter.dev/perf/app-size)|
|rss_peak_kib / footprint_kib|啟動、列表、聊天連續捲動 60 秒及閒置 30 秒，分段量測。記錄 Android dumpsys meminfo 的 RSS，iOS Instruments 的 physical footprint 單列，取不到 RSS 留空。|
|frame_p95_ms / slow_frames_pct|列表上下各 10 趟，再開對話讀 50+50 則。固定每次滑動起點 80%、終點 20%、時長 400ms，反向同理。記錄畫面幀時間 p95 與超過刷新週期比例。Android FrameTimingMetric、iOS Instruments。|
|sqlite_ms / own_ack_ms / peer_visible_ms|對同份測資執行下列查詢。連線測試每秒一次共 100 則，另記同一測試控制程序的單調時鐘從傳送到收件端可見，標註 UI 自動化輪詢間隔，勿相減兩台未同步時鐘。|
|energy_mwh|固定網路、亮度及刷新率，先測 15 分鐘空閒，再測 15 分鐘每 5 秒一則與固定捲動，重複三組。僅支援實際能量的裝置或外接電表填入，Android PowerMetric 需先確認裝置支援。iOS 相對分數單列，不能換算 mWh。|
|unlock_ms / purge_ms|真機執行建立、鎖定、解鎖、撤銷與清除，使用者輸入時間另列。驗證離線遺失裝置、移除密碼、登出、多分頁和新帳號無法重送舊內容。安全不通過直接停止比較。|

```sql
SELECT * FROM messages WHERE room=1 ORDER BY id DESC LIMIT 50;
```

匯出 UTF-8 CSV，標頭為 `platform,device,client,mode,metric,run,value`，run 從 1 開始。不同 OS 版本、網路、場景與編譯設定使用不同檔案。每次原始測值一列，缺測不填零。用 `python3 bench/summary.py measurements.csv` 產生按組 nearest-rank p50/p95；少於 20 次的 p95 即樣本最大值。單次體積值只報一次。

## 本輪結果
Linux x86_64、Go 1.27.5、Chromium 156 headless、390×844 觸控視窗、同機 HTTPS。找不到 Xcode、Swift、Flutter、Dart、Android SDK、adb、Gradle、Kotlin、Rust、KVM 或 USB 裝置映射。有 Java。未連接手機，未建置 APK、IPA 或安裝 PWA。沒有手機冷啟、包體、RSS、耗電、安全儲存或原生捲動成績。

|毫秒|n|p50|p95|
|---|---:|---:|---:|
|全新瀏覽器導覽至首次內容繪製|10|144.0|212.0|
|登入提交至 100 筆好友 DOM|10|492.4|603.1|
|開啟對話至 50 則訊息 DOM|10|47.2|75.3|
|傳送至自己的訊息 DOM|10|28.0|32.5|
|主機 SQLite 同連線查詢|30|0.051|0.153|

瀏覽器程序建立時間不在導覽內。每輪新帳號，清單包含密碼驗證，訊息以 MutationObserver 記 DOM 變更，未等合成畫面。自己看見訊息不代表對方已收到。固定網頁資源四檔原始總長 21,640 bytes，不等於傳輸量或手機安裝大小。
