# Required platform acceptance · 必要平台驗收

Every row must pass A–D before release. A build alone leaves all four gates open.
每一列都要以正式候選版、兩個獨立測試帳號與第三台同帳號裝置驗收。每次記錄 OS、版本、安裝來源、commit 與結果。

- A 帳號和同步。註冊、登出、撤銷、好友、跨平台收發 55 則、順序、未讀及兩台同帳號同步。
- B 離線。斷線編輯、待傳重啟、遺失確認、慢速及間歇網路、自動補傳、無重複。
- C 保護。鎖機、換帳號、封鎖、金鑰失效、備份還原均不得洩漏或錯送。不可用時禁用持久化。
- D 通知。前景、背景、關閉程序、權限拒絕、退出帳號後撤銷、鎖定畫面隱私與點擊導向。

| Target | Protection and extra checks | A–D |
|---|---|---|
| iOS | Keychain, device passcode removal, APNs | Pending |
| Android | Keystore, backup exclusion, FCM | Pending |
| Windows | DPAPI probe passed, signed installer pending | Pending |
| macOS | Data Protection Keychain bridge, signed sandbox and notarization pending | Pending |
| Linux | Secret Service probe passed with GNOME Keyring, package verification pending | Pending |
| Chrome | Web gates below, Android and desktop | Pending |
| Edge | Web gates below, Windows | Pending |
| Safari | Web gates below, iOS and macOS | Pending |
| Firefox | Web gates below, desktop | Pending |

Desktop release gates include clean install, cold launch, upgrade preserving protected queues, interrupted update recovery, uninstall and reinstall data isolation on each OS. Native Flutter runners are development targets. No installers are published.

Web gates cover responsive layouts at 320/768/1440 px, keyboard, HTTPS, CSP, Origin/CSRF, session expiry across tabs, private browsing, storage eviction, service worker upgrades, weak network replay and notification support or explicit fallback. The Go browser baseline uses its own transport. Flutter dart:io code cannot compile as web without a browser adapter. Share the Go contract and sync fixtures first.

## Desktop development evidence · 9e41ecf

[CI](https://github.com/oniondada/goodgood-chat/actions/runs/51204887410) built Windows and Linux Debug clients and ran the respective cross-process DPAPI and isolated libsecret probes. Local Linux also exercised Flutter state restoration over a test channel using an isolated GNOME keyring. The test server simulated lost acknowledgements. The separate Go HTTPS test exercised live message exchange. All release gates remain pending, including signed macOS Keychain behavior and installer lifecycle. Windows DPAPI and Linux Secret Service do not protect against malicious code already running as the same OS user.

[Windows cold start](COLD.md) and [development package checks](PACKAGING.md) are experimental. A successful archive round trip leaves the installer, signing, launch, update and uninstall gates open.
