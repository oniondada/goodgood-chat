# ADR 002 · 手機客戶端選型與驗收

**待選擇**。保留 Web 作為可用手機驗收的基準。若目標是單人同時維護 iOS 與 Android，建議先做 Flutter 相同功能的實驗版，和原生參考版同機評測。若首要目標是 iPhone 上最小資源占用及平台整合，優先做 Swift 版再補 Kotlin。尚無數據顯示任一框架必然較快。

|路線|先實作|日後成本與淘汰條件|
|---|---|---|
|SwiftUI + Kotlin Compose|兩個原生清單、對話、資料庫和安全儲存介面|可直接調整各平台生命週期和安全策略。要維護兩套 UI、無障礙與回歸測試。若維護時間不可負擔，改評估共用層。|
|Flutter|一套 Dart UI 與同步邏輯，平台端只提供必要能力|同一套功能可同時迭代。仍須分別維護簽署、平台橋接、外掛版本及真機測試。若體積、冷啟、輸入或安全門檻未達標，先分析瓶頸，再評估原生。|
|Web／PWA|沿用既有 HTTPS 帳號版、合成資料與離線快照|最少安裝步驟。網站儲存可能被清理，不能把瀏覽器離線副本視為硬體保護金鑰或完整原生備份。|

原生版本先共用資料契約與測例。若重複維護同步狀態機變成主要成本，可用 [Kotlin Multiplatform](https://kotlinlang.org/docs/multiplatform/kmp-overview.html) 分享網路及資料層，保留原生介面。只有在需要多端共用既有 Rust 元件時才考慮 [Rust FFI](https://doc.rust-lang.org/nomicon/ffi.html)，額外驗證生命週期、錯誤轉換、複製成本、各架構產物及授權。Flutter 以[平台通道](https://docs.flutter.dev/platform-integration/platform-channels)傳遞操作請求，避免傳遞可匯出的長期金鑰。第一輪不疊加三套語言。

## 裝置安全介面
- 以不含使用者名稱的帳號槽位與原對話 binding 區隔資料。介面為 create、unlock、seal、open、purge，回傳 locked、invalidated、unavailable 或成功。鎖定畫面、切換帳號或回到背景時丟棄明文。金鑰失效禁止自動建立新金鑰覆寫舊檔。要求明確清除或重新驗證後重建可取得的內容。排除明文資料庫、WAL、日誌、通知預覽及系統備份。
- iOS 使用 [Keychain 存取類別](https://support.apple.com/en-hk/guide/security/secb0694df1a/web)保護小型金鑰，測試 WhenPasscodeSetThisDeviceOnly 及使用者在場要求。未設裝置密碼時停用；移除密碼後既有項目不能依賴。重裝、換機及生物辨識變更均需驗證。不要把整份 SQLite 放進 Keychain。
- Android 使用 [Keystore](https://developer.android.com/privacy-and-security/keystore) 的不可匯出金鑰及使用者驗證，記錄 KeyInfo 安全層級。StrongBox、硬體保護及演算法支援依機型而異。嚴格模式無法滿足要求時停用，不能默默退回明文。對照鎖屏、移除鎖屏、生物辨識變更與備份還原。
- 安全儲存與[端對端加密](ADR-001-e2ee.md)分別審查。本次只定義契約，沒有原生金鑰實測。SQLite 測試檔全是公開合成資料，禁止放真實訊息。

## iPhone 實際路徑
1. 目前可在 iPhone 瀏覽器使用既有私人示範站。它沒有部署本分支的帳號版。Linux 上的 127.0.0.1 只對 Linux 本機有效。
2. 自行編譯 Swift 或 Flutter iOS 都要可用的 macOS、相容 Xcode 與 iOS SDK。先用模擬器查版面。實機開發須能配對 iPhone、信任開發裝置、按要求開啟 Developer Mode、設定 Team 和唯一 bundle ID 並完成開發簽署。無法連接 iPhone 的遠端 Mac 不保證能做直接安裝。[Flutter 官方設定](https://docs.flutter.dev/platform-integration/ios/setup)
3. [Apple 個人測試](https://developer.apple.com/help/account/basics/about-your-developer-account/)允許免費 Apple Account 使用 Personal Team。描述檔七天到期需重建重裝，能力有限。只有手機無法完成這套 Xcode 流程。
4. 若由具權限的建置者交付 [TestFlight](https://developer.apple.com/testflight/)，測試者只需 iPhone、TestFlight 和邀請。發行端需開發者計畫資格、App Store Connect 權限、簽署和上傳，外部測試可能需審查。公開上架另需符合當期 SDK 要求、[隱私揭露](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/)、截圖、版本與[送審](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app)。此研究沒有申辦、購買、簽署或上傳。

## 選擇門檻
先過隔離、重送、資料恢復與無障礙測試。再由產品負責人選擇優先級。建議暫用同機原生版作參照，若 Flutter 冷啟與 RSS 的 p95 差距均在 15% 內、慢幀率增加不超過 1 個百分點，且可明顯減少雙平台變更工時，優先 Flutter。這是待討論的實驗門檻，沒有量測結論。包體和耗電另列絕對差異，超出裝置可用空間或電力預算時需重評。每版另記錄新增「未讀篩選」所需開發、測試與平台修補工時。

[共同契約、合成資料及執行方法](../bench/README.md)
