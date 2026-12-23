# Development archives · 開發封裝

From a clean checkout in mobile/ use Flutter 3.50.4 and Python 3.10+. Run flutter pub get --enforce-lockfile. Follow [platform dependencies](RECOVERY.md). Use a disposable machine with a clean build directory. Do not pass credentials or CHAT_CA. No certificates, live test configuration, database or key files belong in a development package.

| Host | Build | Archive |
|---|---|---|
| Windows x64 | flutter build windows --debug --no-pub | ZIP |
| Linux x64 | flutter build linux --debug --no-pub | tar.gz |
| macOS | flutter build macos --debug --no-pub | ditto ZIP with app bundle |

Run `python3 tool/package_debug.py ../out` (Windows uses python). The script rejects selected sensitive extensions and escaping symlinks, packages only the build bundle, extracts into a fresh directory, compares regular file paths and SHA-256 hashes and emits an archive checksum. Linux also checks the executable bit. This is a content comparison, not reproducible binary signing. CI archives remain ephemeral on the runner. Do not redistribute debug builds or assume this extension check replaces review. macOS may use local ad hoc signing. No distribution certificate, notarization or installer is supplied.

每個平台仍須在乾淨帳號上驗證下載完整性、安裝、冷啟、登入、離線、通知、更新保留待傳、更新中斷復原、移除與重裝隔離。記錄作業系統、CPU、commit、大小、雜湊、時間及錯誤。確認安裝來源、正式簽章與依賴授權後才可發佈。不可為了測試而關閉系統保護。
