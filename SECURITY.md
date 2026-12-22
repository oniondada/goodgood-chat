# Security / 安全

See the [offline snapshot threat model](docs/OFFLINE.md) before enabling local retention. Test data only. No E2EE.

See [Phase 2a risks](docs/ACCOUNTS.md) for the separate HTTPS test application. The following applies to the original demo.
This experimental release has no production support. Keep it isolated. No login, membership checks, E2EE, rate limits or automatic data expiry. SQLite, D1 and the browser outbox may hold plaintext. Never use real conversations. Keep deployment bindings private.

Use GitHub private vulnerability reporting if enabled. Otherwise request a private channel in an issue without technical details. Share affected version, impact and a minimal synthetic reproduction privately. Never attach credentials or real data.

本版僅供隔離測試，沒有正式維護保證、登入、成員驗證、端對端加密、限流或自動清除。資料庫及瀏覽器可能保存明文。若已啟用 GitHub 私人漏洞通報，請使用該功能，否則僅以議題索取私人聯絡方式。私下提供版本、影響及合成重現案例，勿附密鑰或真實資料。

Go and Python cache the app shell, recent messages, drafts and pending sends in the browser. Clear site data after synthetic testing. Do not reuse the same origin for different databases.
