# GoodGood Chat 開發規格

目標是點開就能讀、弱網也能寫。速度、通訊和隱私優先。基本功能免費，不加廣告、動態牆或無關入口。附加功能按需載入。測試版的兩個角色共用明文資料，只用合成文字。

## 體驗與資料自主
先顯示裝置紀錄，最近 50 則優先，更早內容分頁讀取。草稿按帳號與對話隔離，傳送前持久化，斷線顯示待傳，重連依序重試，伺服器確認後才移除。已送出不代表對方已讀。最終以手機 SQLite 保存主要歷史，提供完整匯出、選用 Google Drive、iCloud 或 NAS 加密備份與還原驗證。媒體快取可設限，只清除可重新取得的副本。

## 交付順序與驗收
0. 規格、手機流程、跨後端契約及量測基線。現有分頁與雙人聊天供技術驗證。
1. 真實註冊登入、登出撤銷、好友邀請與封鎖。兩個獨立帳號驗證越權拒絕。評估 Email、Passkey 或 Apple/Google，不要求簡訊及通訊錄。
2. 即時與離線同步、跨裝置去重與缺口補齊。採用成熟且經審查的端對端加密方案，驗證金鑰變更及裝置撤銷後才標示 E2EE。
3. 群組、圖片、檔案、免費自製貼圖，驗證成員權限與流量上限。
4. 免費收回、編輯、預約、已讀開關及工作／私人通知。明示收回不能保證移除對方已保存的副本。
5. 匯出、備份還原演練、效能與安全審查。
6. 封閉測試，記錄真機與弱網回歸。語音視訊、企業管理另期評估。

## 架構決策
保留 Python 基線。先讓 Go 共用現有 HTTP 契約和 SQLite 測試，再評估 WebSocket、Protobuf、PostgreSQL 和可攜 Docker 部署。需要時再引入 Redis/NATS、R2/S3、APNs/FCM 或 WebRTC。台灣區雲端與物件儲存須先比較成本，不預設採購。
採用 Flutter 共用原生客戶端核心及 Go API。保留瀏覽器專用傳輸層並以相同合約測試。
每版記錄安裝大小、冷啟至可讀時間、記憶體峰值、固定工作量耗電及雙端延遲 p50/p95。標出裝置、樣本、網路與未測項，後端數據不得替代真機結果。

## 已選定 Flutter + Go / Client decision
以 Flutter 共用 iOS / Android 介面，Go 提供帳號與訊息服務，保留 PWA 作效能對照。下一步驗證平台安全儲存、實機弱網和記憶體，未通過前不啟用明文持久化。
Flutter is the chosen shared client. Keep Go and the web comparison baseline. Gate durable storage on platform key protection, revocation and real-device recovery tests. [Build and test](../mobile/README.md).

## Required releases · 必要交付
Android、iOS、Windows、macOS、Linux 可安裝原生版本與 Chrome、Edge、Safari、Firefox 網頁版皆為正式交付必要項。Phase 2 先驗證受保護的恢復、同步及各平台基線。未完成基本驗收前不進入 Phase 3。
All platforms require the [acceptance matrix](PLATFORMS.md). Track native recovery separately from E2EE.
