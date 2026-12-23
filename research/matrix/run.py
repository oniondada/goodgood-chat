"""One disposable loopback-only Matrix lab. Run outside the app and CI."""
import json
import os
from pathlib import Path
import secrets
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

import yaml

script = Path(__file__).resolve().with_name('lab.mjs')
home = [sys.executable, '-m', 'synapse.app.homeserver']
base = 'http://127.0.0.1:18090'
os.umask(0o077)
with tempfile.TemporaryDirectory() as folder:
    os.chdir(folder)
    p = Path('homeserver.yaml')
    subprocess.run(home + ['--server-name', 'localhost', '--config-path', p,
                           '--generate-config', '--report-stats=no'], check=True)
    d = yaml.safe_load(p.read_text())
    d.update(listeners=[dict(port=18090, type='http', tls=False,
                             bind_addresses=['127.0.0.1'], resources=[dict(names=['client'])])],
             trusted_key_servers=[], federation_domain_whitelist=[], report_stats=False,
             allow_public_rooms_over_federation=False, url_preview_enabled=False)
    p.write_text(yaml.safe_dump(d))
    proc = subprocess.Popen(home + ['-c', p])
    try:
        for _ in range(100):
            if proc.poll() is not None:
                raise RuntimeError('server failed')
            try:
                with urllib.request.urlopen(base + '/_matrix/client/versions', timeout=1):
                    break
            except OSError:
                time.sleep(.4)
        else:
            raise RuntimeError('startup timeout')
        creds = {}
        for user in ['alice', 'bob']:
            creds[user] = secrets.token_hex(24)
            status = subprocess.call([shutil.which('register_new_matrix_user'), '-c', p,
                                      '-u', user, '--no-admin', '-p', creds[user], base])
            if status:
                raise RuntimeError('registration failed')
        result = subprocess.run(['node', script], input=json.dumps(creds),
                                text=True, capture_output=True, timeout=100)
        for line in result.stdout.splitlines():
            if line.startswith('LAB '):
                print(line)
        result.check_returncode()
    finally:
        proc.terminate()
        proc.wait(timeout=30)
