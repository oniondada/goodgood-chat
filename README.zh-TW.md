# GoodGood Chat · 0.1.0-rc.1

桌面恢復實驗採用 Windows DPAPI、macOS 鑰匙圈與 Linux Secret Service。Windows 可選用[離線唯讀實驗](docs/COLD.md)，上線仍須登入，詳見[限制與測試](docs/RECOVERY.md)。

正式版必須提供 Android、iOS、Windows、macOS、Linux 可安裝原生客戶端，以及支援 Chrome、Edge、Safari、Firefox 的網頁版。目前仍在開發，詳見[驗收矩陣](docs/PLATFORMS.md)與[本機恢復限制](docs/RECOVERY.md)。

[Flutter + Go 手機開發版](mobile/README.md) · 本機 HTTPS 雙帳號測試。下方保留網頁基準版。

[手機技術選型](docs/ADR-002-mobile.md) · [測試方法及原始數據](bench/README.md)

[第二階段 B · 限時離線副本與解鎖](docs/OFFLINE.md)

**第二階段 A** · [帳號與好友操作說明](docs/ACCOUNTS.md) · 執行 `./run-accounts.sh`。以下為獨立的免登入基準版。

[Go 同步實驗與測試](docs/GO.md) · [產品規格與路線圖](docs/ROADMAP.md)


[English](README.md) · [參與開發](CONTRIBUTING.md) · [安全說明](SECURITY.md)

用手機瀏覽器體驗雙人文字聊天。以原生 HTML、CSS、JavaScript、系統字型和 Python 標準庫完成，核心服務無須安裝套件。

<img src="docs/demo.png" width="300" alt="兩位虛構角色約騎車與早餐的對話">

## 自架與驗收
在專案根目錄以支援 SQLite 的 Python 3.10 以上版本執行 `python3 server.py`。預設只監聽本機，PORT 可改連接埠，DB 可改資料庫路徑，預設為程式旁的 chat.db。按 Ctrl+C 停止。

開兩個視窗，分別使用[小安](http://127.0.0.1:8080/)和[阿澄](http://127.0.0.1:8080/?b)。小安開啟對話發訊息，阿澄確認未讀後回覆，重新整理檢查紀錄。單人也能從右上角切換身分。每個身分限一個活躍分頁，請只輸入虛構內容。

## 架構與取捨
- index.html 透過 /send、/sync、/read 交換 JSON。Python 將訊息存進 SQLite，再喚醒等候中的請求。首次只載入最新 50 則，未讀數包含較早的訊息。點「載入更早訊息」可每次往前讀取 50 則。長輪詢最多等 15 秒，按序號每批補至多 100 筆，顯示台北時間。
- localStorage 暫存待傳訊息，重試沿用相同識別碼，由資料庫唯一限制去重。「已送出」表示伺服器已收下。對話可見且捲到底端時更新該角色的已讀位置。
- 選配的 worker.mjs 使用相同介面，搭配名為 DB 的 D1 綁定自動建表。build.mjs 將頁面嵌入 dist/server/index.js，前景約每 1.5 秒輪詢。未附部署環境或憑證。

## 開發與測試
修改網頁後重新整理，修改 Python 後重啟。Linux 需有 chromium 指令。測試會停用瀏覽器沙箱，請在隔離的拋棄式環境執行。

```sh
python3 -m venv .venv
. .venv/bin/activate
python -m pip install playwright
python test.py
```

測試使用 8119 埠與暫存資料庫，覆寫 list.png 和 chat.png，檢查雙向收發、未讀、斷線及重啟。選配後端用 Node 24 執行 `node build.mjs && node test.mjs`，以本機 SQLite 模擬資料庫介面。尚未驗收雲端 D1、跨真實帳號或 iPhone 實機。

## 限制與路線
兩個角色皆可任選，明文共用，請勿開放公網。切至背景會暫停同步，清除瀏覽器資料會遺失待傳訊息。每個請求使用一條執行緒，資料庫共用鎖，已載入的頁面會保留在記憶體直到重新整理。下一步先處理正式認證、授權和防濫用，再設計金鑰管理與端對端加密，後續評估原生 App 和推播。

## AI 輔助開發（AI-assisted development）
Adam Chung 主導專案並決定產品方向，Codex 協助撰寫程式、測試與文件。只使用合成資料，沒有打包第三方函式庫或外部美術素材。Playwright 與 Chromium 由測試者另行安裝。

## 授權
[MIT](LICENSE) · Copyright (c) 2026 Adam Chung
