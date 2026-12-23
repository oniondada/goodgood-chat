# Disposable Matrix experiment

Synthetic data only. Use a private single-user Linux sandbox, Node 24 and Python 3.12 with port 18090 free. Registration uses the upstream CLI with short-lived synthetic credentials in process arguments. Avoid shared hosts, shell tracing and log uploads. From this folder copy only the two harness sources into a fresh scratch directory. Do not install these tools into the client.

```sh
set -eu
umask 077
work=$(mktemp -d)
cp run.py lab.mjs "$work/"
cd "$work"
python3 -m venv v
. v/bin/activate
python -m pip install --only-binary=:all: matrix-synapse==1.167.1
npm install --ignore-scripts --no-audit --no-fund matrix-js-sdk@45.4.0
python run.py
```

The server binds only to loopback. The harness runs with a fresh temporary database, no trusted key servers, no federation destinations and no telemetry. It generates throwaway accounts and passes their credentials to Node via stdin. Crypto state stays in memory. It shuts down the service and removes the temporary server directory on normal exit. Destroy the sandbox afterward. Dependency resolution is isolated but not fully locked. Never publish logs or use real credentials. Check [ADR 001](../../docs/ADR-001-e2ee.md) for exact limits.
