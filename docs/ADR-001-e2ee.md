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

### Isolated evidence · desktop phase

Review target [Matrix Rust SDK 0b5a3e1](https://github.com/matrix-org/matrix-rust-sdk/tree/0b5a3e131fd3ea1ab707f39b9e39266ac6842e96) has an Apache-2.0 root license. The upstream [crypto](https://github.com/matrix-org/matrix-rust-sdk/actions/runs/50784862493/job/156720389204), [SQLite crypto store](https://github.com/matrix-org/matrix-rust-sdk/actions/runs/50784862493/job/156720389373) and [Complement Crypto](https://github.com/matrix-org/matrix-rust-sdk/actions/runs/50784862968/job/156720285483) checks reported success. These results belong to upstream. Keep any future dependency under its own license, preserve notices, audit the resolved dependency graph and review the integration before shipping.

Offline test from mobile/ with Python 3, PyYAML and GitHub CLI, using public examples under the [Matrix spec license](https://github.com/matrix-org/matrix-spec/blob/a54c00c461d4d116d1e09355b7d37e7fef2d03c2/LICENSE). No fixtures are redistributed.

```sh
set -eu
samples=$(mktemp -d)
for x in 'm.room.encrypted$megolm' 'm.room.message$m.text'; do
  gh api "repos/matrix-org/matrix-spec/contents/data/event-schemas/examples/$x.yaml?ref=a54c00c461d4d116d1e09355b7d37e7fef2d03c2" --jq .content | base64 -d > "$samples/$x.yaml"
done
python3 tool/matrix_envelope_check.py "$samples"
```

This checks selected fields and rejects a plaintext example, missing ciphertext, a body field and a synthetic preview leak. It cannot establish ciphertext authenticity, absence of other leaks, compatibility of the Go service, revocation or SDK interoperability. No SDK code or homeserver ran in this test.

### Live isolated interoperability lab

[Reproduction](../research/matrix/README.md). A temporary unmodified Synapse 1.167.1 loopback server and matrix-js-sdk 45.4.0 with Rust crypto WASM 19.3.1 passed the synthetic two-account, three-client lab. Alice sent to both Bob devices, Bob replied, then Bob's second device logged out. Its token returned HTTP 401 and its device disappeared. After **explicit** sender session rotation, the remaining device decrypted a new event. The removed client retained the earlier room key but had no new key and failed to decrypt the new event. The harness kept the removed client running for this check. A prior stopped-client test was inconclusive and excluded.

Each of the three fetched encrypted events matched the corresponding SQLite event ciphertext. No synthetic body marker was found in event JSON, database or WAL. This narrow observation cannot establish that all server components, metadata, logs, backups or active attacks are safe. No automated rotation, malicious server, identity verification, recovery or production app interoperability was tested. The earlier format-only test remains a separate negative control.

Decision: retain Matrix as an isolated candidate. SDK and WASM report Apache-2.0. Synapse is an independent AGPL-3.0/commercial service used unmodified in the lab only. No service code, SDK, licenses for redistribution, server config or test database enters the MIT app. Before adoption require full dependency and service license review, verified device enrollment, revocation policy, independent review and comparative resource measurements. GoodGood Chat still sends plaintext to Go over TLS.

See [ADR 003](ADR-003-transport.md) for the measured Go control and Matrix integration experiment.
