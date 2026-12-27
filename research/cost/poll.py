"""Run the Flutter entry point against the real account service, never a user DB."""

from pathlib import Path
import base64, os, subprocess, tempfile, time, socket, sys

here = Path(__file__).resolve().parents[2] / "mobile"
with tempfile.TemporaryDirectory() as folder:
    d = Path(folder)
    cert, key = d / "cert.pem", d / "key.pem"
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
            key,
            "-out",
            cert,
            "-subj",
            "/CN=127.0.0.1",
            "-addext",
            "subjectAltName=IP:127.0.0.1",
        ],
        check=True,
        stderr=subprocess.DEVNULL,
    )
    subprocess.run(
        ["go", "test", "-c", "-o", d / "accounts", "./cmd/accounts"],
        cwd=here.parent,
        check=True,
    )
    proc = subprocess.Popen(
        [d / "accounts","-test.run=^TestMeter$"],
        env=dict(
            os.environ,
            KEY=str(key),
            CERT=str(cert),
            ACCOUNT_DB=str(d / "test.db"),
            GG_METER=str(d),
        ),
    )
    try:
        for _ in range(100):
            if proc.poll() is not None:
                raise RuntimeError("Go service exited")
            try:
                with socket.create_connection(("127.0.0.1", 18467), timeout=0.2):
                    break
            except OSError:
                time.sleep(0.1)
        else:
            raise RuntimeError("Go service did not start")
        subprocess.run(
            [
                "flutter",
                "test",
                "--no-pub",
                "--reporter",
                "expanded",
                "tool/poll_test.dart",
                "--dart-define=CHAT_PORT=18467",
                "--dart-define=GG_METER="+str(d),
                "--dart-define=GG_PID="+str(proc.pid),
                "--dart-define=PUSH="+str("--push" in sys.argv).lower(),
                "--dart-define=CHAT_CA=" + base64.b64encode(cert.read_bytes()).decode(),
            ],
            cwd=here,
            check=True,
        )
    finally:
        proc.terminate()
        proc.wait()
