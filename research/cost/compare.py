"""Linux only. Run from an isolated staging directory with private temporary data."""

import json, os, secrets, shutil, ssl, subprocess, sys, tempfile, time
from contextlib import ExitStack
from pathlib import Path
from urllib.request import urlopen
import yaml

root = Path(__file__).resolve().parent
os.umask(0o077)
now = time.monotonic_ns


def elapsed(start):
    return round((now() - start) / 1e6, 2)


def usage(p, prefix):
    info = Path(f"/proc/{p.pid}/stat").read_text().split()
    return {
        prefix + "RSS": int(info[23]) * os.sysconf("SC_PAGE_SIZE"),
        prefix
        + "CPUms": 1000 * (int(info[13]) + int(info[14])) / os.sysconf("SC_CLK_TCK"),
    }


def launch(stack, cmd, **kw):
    p = subprocess.Popen(cmd, stderr=subprocess.DEVNULL, **kw)

    def stop():
        if p.poll() is None:
            p.terminate()
            p.wait(timeout=10)

    stack.callback(stop)
    return p


def service(stack, cmd, url, context=None, **kw):
    start = now()
    p = launch(stack, cmd, stdout=subprocess.DEVNULL, **kw)
    for _ in range(600):
        if p.poll() is not None:
            raise RuntimeError("server failed")
        try:
            with urlopen(url, timeout=1, context=context) as res:
                if res.status == 200:
                    return p, elapsed(start)
        except OSError:
            time.sleep(0.01)
    raise RuntimeError("startup timeout")


def database(prefix):
    return sum(p.stat().st_size for p in Path(".").glob(prefix + ".db*"))


def trial(matrix):
    with tempfile.TemporaryDirectory() as tmp, ExitStack() as stack:
        os.chdir(tmp)
        stack.callback(os.chdir, root)
        out = {"mode": "hybrid" if matrix else "baseline"}
        name = "control" if matrix else "baseline"
        subprocess.run(
            [
                "openssl",
                "req",
                "-x509",
                "-newkey",
                "rsa:2048",
                "-nodes",
                "-days",
                "1",
                "-keyout",
                "key.pem",
                "-out",
                "cert.pem",
                "-subj",
                "/CN=127.0.0.1",
                "-addext",
                "subjectAltName=IP:127.0.0.1",
            ],
            check=True,
            stderr=subprocess.DEVNULL,
        )
        go, out["goStart"] = service(
            stack,
            [root / "accounts"],
            "https://127.0.0.1:18465/",
            ssl.create_default_context(cafile="cert.pem"),
            env=dict(
                os.environ,
                KEY="key.pem",
                CERT="cert.pem",
                ACCOUNT_DB=name + ".db",
                PORT="18465",
            ),
        )
        payload = [secrets.token_hex(32) for _ in range(12)]
        if matrix:
            home = [sys.executable, "-m", "synapse.app.homeserver"]
            config = Path("homeserver.yaml")
            subprocess.run(
                home
                + [
                    "--server-name",
                    "localhost",
                    "--config-path",
                    config,
                    "--generate-config",
                    "--report-stats=no",
                ],
                check=True,
                stdout=subprocess.DEVNULL,
            )
            d = yaml.safe_load(config.read_text())
            d.update(
                listeners=[
                    dict(
                        port=18090,
                        type="http",
                        tls=False,
                        bind_addresses=["127.0.0.1"],
                        resources=[dict(names=["client"])],
                    )
                ],
                trusted_key_servers=[],
                federation_domain_whitelist=[],
                report_stats=False,
                url_preview_enabled=False,
                allow_public_rooms_over_federation=False,
                rc_message={"per_second": 100, "burst_count": 100},
            )
            config.write_text(yaml.safe_dump(d))
            base = "http://127.0.0.1:18090"
            syn, out["synStart"] = service(
                stack, home + ["-c", config], base + "/_matrix/client/versions"
            )
            creds = {}
            for u in ["alice", "bob"]:
                creds[u] = secrets.token_hex(24)
                if subprocess.call(
                    [
                        shutil.which("register_new_matrix_user"),
                        "-c",
                        config,
                        "-u",
                        u,
                        "--no-admin",
                        "-p",
                        creds[u],
                        base,
                    ],
                    stdout=subprocess.DEVNULL,
                ):
                    raise RuntimeError("registration")
            cmd = ["node", root / "transport.mjs"]
            inp = dict(creds=creds, payload=payload, probe=str(root / "probe"))
        else:
            cmd = [root / "probe", "baseline"]
            inp = payload
        t = now()
        client = launch(
            stack, cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
        )
        client.stdin.write(json.dumps(inp))
        client.stdin.close()
        for line in client.stdout:
            if matrix and not line.startswith("METRIC "):
                continue
            obj = (
                json.loads(line[7:])
                if matrix
                else ({"ready": True} if line.strip() == "READY" else json.loads(line))
            )
            if "error" in obj:
                raise RuntimeError(obj)
            if "ready" in obj:
                out["ready"] = elapsed(t)
                initial = usage(go, "go")
                if matrix:
                    initial.update(usage(syn, "syn"))
            if "samples" in obj:
                out["batchMs"] = elapsed(t) - out["ready"]
                out.update(usage(go, "go"))
                out["goDB"] = database(name)
                if matrix:
                    out.update(usage(syn, "syn"))
                    out["synDB"] = database("homeserver")
                for k, v in initial.items():
                    if k.endswith("CPUms"):
                        out[k] -= v
            out.update({k: v for k, v in obj.items() if k != "ready"})
        if client.wait() != 0 or len(out["samples"]) != 12:
            raise RuntimeError("probe failed")
        if matrix and not out.get("verified"):
            raise RuntimeError("verification failed")
        print(json.dumps(out), flush=True)


for i in range(int(sys.argv[1])):
    for mode in [False, True] if i % 2 == 0 else [True, False]:
        trial(mode)
