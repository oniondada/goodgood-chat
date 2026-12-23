# ADR 003 · Phase 2 傳輸架構與成本

狀態為提案，等待 Adam 選擇。保留 Flutter + Go 開發主線，建議下一個實驗只替換收訊輪詢，以輕量推送提示搭配現有游標補抓、服務端授權和冪等識別碼。先在相同條件下比較前景延遲、閒置流量、耗電、掉線恢復與撤銷。此方案仍由 Go 處理明文，若要求服務端不可讀，必須先完成加密方案再開放敏感資料。不要自行移植或拼裝 Megolm。

另一選項是讓完整 Matrix 服務處理加密訊息，Go 限於帳號與關係管理。已證實隔離測試可行，代價是額外服務、身分與房間權限同步、金鑰生命週期、依賴體積及維運。兩者都未達正式發佈標準。未改動產品服務、平台解鎖門檻或既有部署。

## 測法與結果

[重跑方式](../research/cost/README.md) · [原始數據](../research/cost/measurements.jsonl)。基線 730da1a，Linux x86-64，Go 1.27.5、Flutter 3.50.4、Dart 3.14.4、Node 24.22.3、Python 3.12.14。五輪交替先後順序，每輪各自新建資料庫、兩帳號、三個客戶端會話，一個房間雙向輪流發 12 則各 64 bytes 的隨機 ASCII 文字，每則等另外兩個會話都收到再發下一則。兩組內容獨立，避免讓 Go 基線看見加密組標記。全程回環網路，Go 用 HTTPS，Synapse 僅本機 HTTP。沒有網際網路 RTT、推播、背景、媒體、多人併發或實機。以下為五輪中位數，延遲合併各 60 筆。

| 指標 | Dart ChatApi + Go | Matrix JS/Rust + Synapse + Go 控制 |
|---|---:|---:|
| Go 服務啟動至首次 HTTPS 成功 | 202 ms | 197 ms |
| 另啟 Synapse 至版本 API 可用 | 無 | 1,756 ms |
| 客戶端程序啟動到測試房間就緒 | 888 ms | 2,959 ms |
| 客戶端 RSS 合計 | 10.65 MiB | 127.20 MiB |
| 伺服器 RSS 合計 | 11.27 MiB | 128.27 MiB |
| 12 則測試的伺服器 CPU 時間 | 30 ms | 550 ms |
| 測試結束資料庫及其輔助檔 | 0.066 MiB | 6.242 MiB |
| 收到訊息 p50 / p95 | 5.01 / 7.58 ms | 68.32 / 156.33 ms |

以 [Dart 探針](../research/cost/probe.dart) 編譯 AOT，直接匯入 App 的 ChatApi。基線發送後立刻查詢，Matrix 以 SDK 同步、解密並每 1 ms 檢查事件。兩邊發送前都查 Go 關係。測量從權限查詢開始到第二個收件端取得文字為止。基線沒有 E2EE。混合組在每次計時後另核對 SQLite 記錄。兩組進程數、連線、語言和工作量不同，不可把差額全歸因於加密或解讀成 Flutter 客戶端效能。

客戶端就緒含 Go 合成註冊與登入。混合組另含三個 Matrix 登入、裝置核對及加密房間建立，Synapse 帳號預先建立。這不是 App 冷啟秒數。三個會話共用測試程序，混合組另計 Dart 控制程序。RSS 是第 12 則後的快照，會重算共享頁面。CPU 取程序 user + system 差值，粒度約 10 ms。資料庫含 schema、裝置狀態及 WAL，不能線性外推成每則儲存量。

## 體積和維運

量到的磁碟位元組數為 Go 去符號執行檔 9,019,432、Dart AOT 探針 7,363,048、npm 依賴樹約 21,843,000（含 4,926,729 的 WASM 檔）、Synapse Python 虛擬環境約 216,204,384。後兩項含開發檔案並依賴外部執行環境。沒有量到任何平台的正式安裝增量、Flutter + Rust 整合後的大小或真機啟動、峰值與耗電。

小型自架優先 Go。混合模式除了 Go 還需常駐 homeserver、額外資料庫、裝置與金鑰管理、更新、監控、備份及一致性修復。正式 Synapse 資料庫、反向代理、網路出口和台灣用戶負載都未量測。未估月費，沒有購買服務。下一次成本驗收應量 24 小時閒置、不同連線數、尖峰吞吐、備份和每月出口，再依當時區域價格及合適主機級距試算。

## Flutter 前景診斷

[單次獨立測試](../research/cost/poll.json) 走真實 Go HTTPS 與三個 Flutter ChatModel，維持現有 1.5 秒計時器。每則等另外兩個模型收到再發下一則，12 則到達 p50 1,499 ms、p95 1,503 ms。這種連續發送會跟輪詢節奏同步，不能推算一般隨機到達的平均等待。測試引擎啟動後建立登入頁 widget 約 777 ms，三個模型完成註冊、登入及開啟對話約 1,053 ms，結束 RSS 261.6 MiB，包含 debug 測試引擎。沒有啟用裝置儲存。這筆數據解釋收訊等待，不能與 Node 的啟動和 RSS 做原生等價比較。

## 加密最小整合與邊界

[程式](../research/cost/transport.mjs) 將既有 Go 帳號、邀請、接受、好友權限和封鎖接到隔離的 Matrix 測試客戶端。控制子程序只接受固定的 check 和 block。加密組使用自己的 Go 資料庫，訊息本文不進入控制 API。五輪均通過，另一次由 npm ci 重裝後亦通過，後者不列入統計。

- 三個記憶體內的 SDK 實例兩兩核對 Ed25519 公開指紋，錯誤值不符，正確值才透過 SDK 設為本機已驗證並讀回。此處信任測試程序交換指紋，沒有真人 SAS、QR、跨簽章、未知裝置預設拒絕或安全帳號綁定。
- 每輪 12 則加上斷線和撤銷各一則。逐筆檢查 Synapse SQLite 的加密事件與密文欄位，兩邊資料庫及輔助檔找不到任何本文標記，Go 訊息表為零。這只驗證正常資料路徑，不能證明所有記錄、記憶體和備份均無洩漏。測試共用 OS 身分，正式環境需分離權限。伺服器仍能得知帳號、房間、時間或流量。
- 讓 Bob 第二個裝置的 sync 回應失敗，確認收不到該則，再恢復同步並解密補收。沒有測整台裝置斷網、離線冷啟或加密待傳跨重啟。以原 transaction ID 重送相同加密 PUT 得到同一 event ID，事件數不增加。這是 API 冪等驗證，不涵蓋惡意密文重播。
- 第二裝置登出，舊權杖回 401，裝置清單移除。發件端明確呼叫 SDK 輪替會話。舊裝置仍有舊金鑰，缺少新會話金鑰且解密失敗，保留裝置可以讀取。未測強制遠端撤銷、自動輪替或抹除既有副本。
- Go 封鎖後同一個測試客戶端拒絕發送，事件數不增。**Go 無法單憑此檢查限制另一個直接連 Synapse 的客戶端。** 正式整合需解決伺服器端房間成員同步、身分綁定、跨服務一致性和離線撤銷。不能把此實驗視為 App 已完成 E2EE。

## 六平台能力

| 平台 | Flutter + Go 或現有瀏覽器 | Matrix 方案仍須驗證 |
|---|---|---|
| Android | 已有 Debug 編譯與 Keystore 介面 | Kotlin 綁定、Flutter 橋接、背景同步、Keystore 與安裝增量 |
| iOS | 模擬器無簽章建置、Keychain 介面 | Swift 綁定、真機金鑰、APNs、記憶體 |
| Windows | Debug、DPAPI、短效唯讀原型 | 原生 ABI、受保護的加密狀態、更新與撤銷 |
| macOS | Debug、Keychain 介面 | 簽章沙箱、原生綁定與狀態保護 |
| Linux | Debug、Secret Service | 本次只有 Node 回環驗證，仍需桌面橋接及鎖定恢復 |
| Web | Go 瀏覽器版，曾驗 Chromium | JS SDK + WASM，待測 Chrome、Edge、Safari、Firefox 的 IndexedDB、CSP、複數分頁與清除行為 |

參考 [JS SDK 的 Node 與瀏覽器支援](https://github.com/matrix-org/matrix-js-sdk/tree/v45.4.0#supported-platforms) 和 [Rust SDK 綁定](https://github.com/matrix-org/matrix-rust-sdk/tree/0b5a3e131fd3ea1ab707f39b9e39266ac6842e96)。未驗證單一 Flutter 套件橫跨六平台。保留現有冷啟動限制。

## 授權與採用條件

- [產品 MIT](../LICENSE) 再散布須保留著作權及授權聲明。既有 Flutter、Dart 套件、Go 依賴及原生平台元件沿用原授權與聲明。研究程式沒有修改產品依賴。
- [npm 鎖檔](../research/cost/package-lock.json) 17 個套件條目，12 MIT、5 Apache-2.0。直接核對 matrix-js-sdk 45.4.0 和 @matrix-org/matrix-sdk-crypto-wasm 19.3.1 的 LICENSE。依 [Apache 2.0 第 4 節](https://www.apache.org/licenses/LICENSE-2.0#redistribution)，散布時附授權文本，修改檔標註變更，保留適用歸屬及原始碼聲明，若含 NOTICE 則依條款提供適用內容。這兩個 npm 套件未見獨立 NOTICE。保留專利與商標界線，不能把第三方套件改標 MIT。WASM 內嵌 Rust 相依仍待完整軟體清單與聲明審查。
- Synapse 1.167.1 wheel 標記 AGPL-3.0-or-later 或 Element 商業授權。本次僅在本機獨立執行未修改版，未散布。依 [AGPL 第 13 節](https://www.gnu.org/licenses/agpl-3.0.html#section13)，修改版提供網路互動時須向遠端使用者顯著提供免費取得該版對應原始碼的機會。散布涵蓋作品或二進位另須遵守第 4–6 節等授權、修改、對應原始碼及適用的安裝資訊義務。獨立服務透過標準網路 API 互通不直接改變本案 MIT 程式的授權。若整合成單一衍生作品須重新審查。
- [Python 版本清單](../research/cost/requirements.txt) 固定 59 項，含多種授權，沒有鎖 wheel 雜湊。僅供隔離實驗。上線或散布前另查全部依賴、商業條件、維護與安全公告，不能將本次核對視為法律核准。
