"""Linux loopback comparison. Run with the path to the compiled Go server."""
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
import time
import urllib.request


def measure(command, folder):
    started = time.perf_counter()
    proc = subprocess.Popen(command, env=dict(os.environ, PORT='8123', DB=folder+'/bench.db'),
                            stderr=subprocess.DEVNULL)
    url = 'http://127.0.0.1:8123/'
    def post(path, **data):
        request = urllib.request.Request(url+path, json.dumps(data).encode(),
                                         {'Content-Type':'application/json'})
        with urllib.request.urlopen(request, timeout=3) as response:
            return json.load(response)[0]
    try:
        for _ in range(500):
            assert proc.poll() is None
            try:
                rows = post('history', who=0)[0]
                break
            except urllib.error.URLError:
                time.sleep(.002)
        else:
            raise TimeoutError()
        ready = (time.perf_counter()-started)*1000
        cursor = rows[-1][0]
        timings = []
        for i in range(105):
            payload = dict(who=i%2, body='同步測試', token=f'{i:032x}')
            start = time.perf_counter()
            ack = post('send', **payload)
            batch = post('sync', who=1-i%2, cursor=cursor)
            elapsed = (time.perf_counter()-start)*1000
            assert batch == [ack] and ack[0] == cursor+1
            assert post('send', **payload) == ack
            cursor = ack[0]
            if i>=5:
                timings.append(elapsed)
        assert post('history',who=1)[0][-1][0]==cursor
        peak = next(line for line in Path(f'/proc/{proc.pid}/status').read_text().splitlines()
                    if line.startswith('VmHWM:'))
        print(command[0],f'ready={ready:.1f}ms p50={statistics.median(timings):.2f}ms',
              f'p95={sorted(timings)[94]:.2f}ms',peak)
    finally:
        proc.terminate()
        proc.wait()


for command in ([sys.executable,'server.py'],[sys.argv[1]]):
    with tempfile.TemporaryDirectory() as folder:
        measure(command, folder)
