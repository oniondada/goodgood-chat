# Transport cost lab

Use a disposable, private Linux x86-64 environment with Python 3.12, Node 24, npm, OpenSSL, a C compiler, Go with cgo and Flutter 3.50.4 (Dart 3.14.4). Use free ports 18465, 18090 and 18467. The experiments create throwaway local accounts. Synapse registration uses synthetic secrets in CLI arguments. Do not use shared hosts, real accounts, shell tracing or publish runtime logs. The two servers run as the same test OS user. No host-level isolation is claimed.

From the repository root, stage dependencies outside the checkout. Run without competing builds. The Python list pins the observed versions, without hashes. Review package sources before reuse. Only the npm lock includes integrity metadata.

```sh
set -eu
umask 077
lab=$(mktemp -d)
cp research/cost/{compare.py,transport.mjs,requirements.txt,package*.json,summary.py} "$lab/"
go build -trimpath -ldflags='-s -w' -o "$lab/accounts" ./cmd/accounts
dart compile exe research/cost/probe.dart -o "$lab/probe"
(
  cd "$lab"
  python3 -m venv v
  . v/bin/activate
  python -m pip install --only-binary=:all: -r requirements.txt
  python -m pip check
  npm ci --ignore-scripts --no-audit --no-fund
  python compare.py 5 >measurements.jsonl
  python summary.py
  du -sb accounts probe node_modules v
)
(cd mobile && flutter pub get --enforce-lockfile)
python3 research/cost/poll.py
```

Use Bash for brace expansion. Discard the scratch environment when finished. The Flutter test uses the actual app model with foreground polling, three in-process sessions and no platform storage. Its first widget timing is measured after the test engine starts. The transport trials use independent 64-byte random ASCII markers for each arm to prevent accidental reuse of baseline plaintext in the encrypted arm. Summary output uses the per-run median and range, plus pooled message median and nearest-rank p95. Read [ADR 003](../../docs/ADR-003-transport.md) before interpreting these numbers.
