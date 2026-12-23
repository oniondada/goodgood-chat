# Windows cold-start experiment · 僅供合成訊息

1. 以 Windows Debug 版連線登入，開啟一個有訊息的好友對話，返回清單。先確認沒有儲存錯誤，再按「產生離線唯讀碼」。另行保管顯示 60 秒的專用碼，不要傳給他人。
2. 結束程序（不要按登出），斷網重開。填入帳號及專用碼，點「離線唯讀解鎖」。僅顯示已載入對話各最多 50 則訊息。草稿與待傳不顯示。90 秒、權限到期、切到背景或按鎖定就隱藏。重啟不提供登入或自動傳送。
3. 鎖定後另行連線登入。重新確認好友權限後，Windows 上恢復的待傳需在各對話手動確認補傳。暫停期間新增訊息會一併排隊。登出、已知失效與封鎖要求清除對應資料。舊碼不能復原，重新登入可產生新碼。

Only Windows exposes this opt-in experiment. The trusted boundary is one private OS profile with working current-user DPAPI, one process and a trusted clock. The code contains a 32-hex account slot and a separately generated 128-bit random secret. A SHA-256 verifier is inside the protected snapshot. No login password, cookie, server session or raw unlock secret is persisted by the app. This is an application lock. Software running as the OS user could read DPAPI records directly. Avoid clipboard history and shared devices.

Issuance refreshes authorization and caps access at ten minutes or the remaining local session lifetime, whichever is shorter. Reading checks the account, code, interval, room participants and generation. Missing data, denied storage, bad format, an invalid code or an observed clock before issuance fail closed. Reopening offline cannot detect unseen revocation, snapshot rollback, arbitrary clock tampering or failed deletion. An older grant can survive interrupted writes or failed erasure until expiry. Keep all real accounts out of this prototype. Other native platforms retain their online reauthentication requirement pending separate platform review. The existing browser vault is unchanged.

Dart packages crypto 3.0.7 and typed_data 1.4.0 are pinned in pubspec.lock. Both ship BSD-style three-clause notices from the maintained [Dart core repository](https://github.com/dart-lang/core). Preserve their package licenses in Flutter notices. No message encryption protocol is introduced.
