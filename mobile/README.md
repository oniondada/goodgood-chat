# GoodGood Chat · Flutter + Go

繁體中文介面，限合成測試資料。註冊、登入、好友碼邀請與接受、封鎖、未讀及一對一文字使用 cmd/accounts 的真實 HTTPS API。每次前景輪詢 1.5 秒，最近 50 則、待傳標示與退避重試。只有送達伺服器並同步回來的訊息才列入對話。登出清空狀態。手機版實驗性保存最近對話、草稿及待傳。Windows 可啟用短效離線唯讀，其他平台重啟需連線重新登入，未實作推播或 E2EE。勿使用真實帳號。

Use Flutter 3.50.4 (Dart 3.14.4), Go 1.23+ with cgo, Python 3 and OpenSSL. Run in mobile/:

```sh
flutter pub get --enforce-lockfile
flutter analyze
flutter build bundle --debug --no-pub
python3 smoke.py
```

The smoke runner starts a temporary Go database on 127.0.0.1:8465 and trusts only its temporary public test certificate in the test client. It runs Flutter widget tests including a real two-account exchange. Plain flutter test skips the live case without CHAT_CA. The bundle is a debug asset bundle, not an installable package.

## 開發機測試 / Local device test
Use two independent emulator instances, each reaching the same development host at loopback port 8443 (Android: adb reverse tcp:8443 tcp:8443 per device). Run from the repository root in an isolated shell:

```sh
umask 077
d=$(mktemp -d)
export CERT="$d/cert.pem" KEY="$d/key.pem" ACCOUNT_DB="$d/accounts.db"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -keyout "$KEY" -out "$CERT" -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1
go run ./cmd/accounts
```

In another shell under mobile/, point CERT to that **public** cert, never the private key. On iOS use DER instead of PEM when required by SecurityContext.

```sh
flutter run --dart-define=CHAT_CA="$(openssl x509 -in "$CERT" -outform DER | openssl base64 -A)"
```

每台裝置分別註冊及登入，展開好友碼並互加，接受後互傳文字。App 僅連本機 HTTPS，實體 iPhone 的 localhost 並非開發機。iOS 建置需要 Xcode。開發結束清除臨時目錄。若不能核對憑證，連線將失敗，請勿停用 TLS 驗證。

Project code is MIT. Generated Flutter template and Material notices are included separately. No mobile release signing or store distribution is configured.

## Recovery and desktop development
See [device recovery](../docs/RECOVERY.md) and [platform requirements](../docs/PLATFORMS.md). Run flutter build linux --debug, flutter build windows --debug or flutter build macos --debug on the corresponding host after dependency setup. These development runners share the Go loopback API and attempt protected desktop recovery after online login. No installer, production identity, update channel or notification integration yet.

桌面版開發入口沿用 Flutter 及本機 Go API。使用各自的作業系統編譯，可測試系統保護的本機恢復。安全儲存無法讀取時僅使用記憶體。尚未提供安裝包，僅供合成資料試驗。Linux 編譯需 libsecret-1-dev。
