# ADR 001 · 端對端加密候選方案

狀態：待驗證。Phase 2a 僅採 HTTPS，伺服器能讀取明文。本紀錄沒有引入加密相依套件。

|候選|維護與授權|多裝置與整合成本|
|---|---|---|
|[Signal libsignal](https://github.com/signalapp/libsignal)|Signal 維護，AGPL-3.0。第三方介面支援與升級成本須驗證。採用前須審查散布與網路服務義務，不能假設原 MIT 即涵蓋。|[Sesame](https://signal.org/docs/specifications/sesame/) 描述非同步多裝置會話管理。仍需裝置目錄、撤銷與重新建立會話流程。|
|[Matrix Rust SDK](https://github.com/matrix-org/matrix-rust-sdk)|Element 維護，Apache-2.0。需核對鎖定版本、相依授權及聲明。|[Matrix 規格](https://spec.matrix.org/latest/client-server-api/#end-to-end-encryption) 定義裝置金鑰、驗證與跨裝置流程。需評估採用 Matrix 服務及同步語意對目前 Go 後端的影響。|

先以隔離原型評估完整 Matrix 技術棧的用量、安裝大小與離線恢復，再決定是否值得改動現有後端。若保留自有服務，另評估 libsignal 整合與授權，不自行拼裝協定。

進入封閉測試前須完成威脅模型、裝置綁定與驗證、金鑰變更告警、撤銷、離線亂序和重播測試、裝置遺失與加密備份還原、通知內容最小化、跨平台互通、版本維護責任及獨立安全審查。另列服務端可見的中繼資料。未通過前不標示 E2EE。

## Phase 2 decision · isolated evaluation only
Keep the MIT client free of libsignal dependencies. Evaluate the complete Matrix Rust SDK with a disposable Matrix homeserver separately. Check the [upstream license](https://github.com/matrix-org/matrix-rust-sdk/blob/main/LICENSE), exact revision, transitive licenses and notices before linking. No SDK is linked here.

Verify two devices for A and one for B. Capture server storage and push payloads for a unique synthetic marker, check that neither exposes message text, revoke A2, rotate sessions and verify A2 cannot decrypt subsequent messages. Exercise new-device verification, lost keys, replay, out-of-order delivery and recovery. Record metadata, cold-start, memory and binary cost. Require independent review and a Go interoperability decision before adoption. No E2EE claim.
