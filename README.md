# GoodGood Chat · 0.1.0-rc.1

Desktop recovery experiments use current-user DPAPI, macOS Keychain and Linux Secret Service. Windows also has an opt-in [offline reader](docs/COLD.md). Online access requires a separate login. See [limitations and tests](docs/RECOVERY.md).

Required releases include Android, iOS, installable native Windows, macOS and Linux clients, and web access in Chrome, Edge, Safari and Firefox. See [acceptance gates](docs/PLATFORMS.md) and [experimental device recovery](docs/RECOVERY.md). All release gates remain open.

[Flutter + Go development client](mobile/README.md) · Mobile sources and real HTTPS tests. The web baseline remains available below.

[Mobile architecture decision](docs/ADR-002-mobile.md) · [Benchmark kit](bench/README.md)

[Phase 2b · Opt-in offline snapshots](docs/OFFLINE.md)

**Phase 2a** · [Local HTTPS accounts and friends](docs/ACCOUNTS.md) — run `./run-accounts.sh`. The demo below remains separate and unauthenticated.

[Go sync experiment](docs/GO.md) · [Roadmap](docs/ROADMAP.md)


[繁體中文](README.zh-TW.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

A mobile-first chat prototype exploring how little infrastructure a two-person conversation needs. The Traditional Chinese UI uses browser APIs and system fonts. The default server has no pip dependencies.

<img src="docs/demo.png" width="300" alt="Two fictional riders arranging breakfast in the chat">

## Run and try it
From the repository root with Python 3.10+ and SQLite support:

```sh
python3 server.py
```

Open [小安](http://127.0.0.1:8080/) and [阿澄](http://127.0.0.1:8080/?b) in separate browser windows. Open the conversation in the first, send a line and check the unread badge in the second. Reply, then refresh. The top-right selector also lets one person try both roles. Use one tab per role. Ctrl+C stops the process. Optional settings: PORT=8080 and DB=chat.db (default file next to server.py). Keep it on loopback and use fictional text only.

## How it works
- index.html sends JSON to /send, /sync and /read. The server commits text to SQLite and wakes long polls (15 second timeout). On startup /history returns the newest 50 messages and an unread count for older rows. Tap 載入更早訊息 to fetch another 50 before the earliest visible ID. Live sync fetches up to 100 new messages per batch by increasing ID. Times use Asia/Taipei.
- A browser localStorage outbox retries pending sends with the same random identifier. SQLite uniqueness suppresses duplicate inserts. 已送出 means server acceptance. Read position advances monotonically per demo role at the visible conversation bottom.
- Optional worker.mjs shares the UI and API. build.mjs embeds the page into dist/server/index.js with short polling (~1.5 s between foreground requests). It expects a D1 binding named DB and initializes its own tables. No hosting credentials or deployment automation included.

## Develop and verify
Edit index.html and reload. Restart Python after server changes. On Linux with system chromium on PATH, use a disposable isolated test environment (the test launches Chromium without its sandbox):

```sh
python3 -m venv .venv
. .venv/bin/activate
python -m pip install playwright
python test.py
```

The browser test uses a temporary DB on port 8119, writes list.png and chat.png, tests bidirectional messaging, unread state, reconnect and restarts. For the optional Worker, run `node build.mjs && node test.mjs` with Node 24. This tests handlers with a local SQLite adapter. Hosted D1, separate authenticated accounts and physical iPhones remain unverified.

## Boundaries and roadmap
Both roles share plaintext data. Anyone with access can impersonate either role. Background sync pauses, clearing browser storage loses pending sends, and loaded pages stay in memory until refresh. Thread-per-request and a shared lock suit small demos. Next: access controls and abuse prevention, then key management and E2EE review, native clients and push notifications. None of those production features ship here.

## AI-assisted development
Adam Chung leads the project and defines the product direction. Codex assisted with implementation, test scenarios and documentation. Only synthetic fixtures are included. No third-party library or artwork is bundled. Playwright and Chromium are separately installed test tools.

## License
[MIT](LICENSE) · Copyright (c) 2026 Adam Chung
