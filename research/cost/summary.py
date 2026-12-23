"""Run from research/cost. Durations ms, memory and disk MiB."""

import json, math, statistics
from pathlib import Path

rows = [
    json.loads(line) for line in Path("measurements.jsonl").read_text().splitlines()
]
for mode in ["baseline", "hybrid"]:
    runs = [r for r in rows if r["mode"] == mode]
    assert runs and all(len(r["samples"]) == 12 for r in runs)
    if mode == "hybrid":
        assert all(r["verified"] and r["held"] and r["events"] == 14 for r in runs)

    def report(name, f, scale=1):
        values = [f(r) / scale for r in runs]
        print(
            name,
            *(
                round(x, 3)
                for x in (statistics.median(values), min(values), max(values))
            )
        )

    print(mode, len(runs), "median/min/max")
    for k in ["ready", "goStart", "batchMs"] + (
        ["synStart"] if mode == "hybrid" else []
    ):
        report(k, lambda r: r[k])
    for key in ["RSS", "CPUms", "DB"]:
        report(
            "server" + key,
            lambda r: r["go" + key] + r.get("syn" + key, 0),
            1 if key == "CPUms" else 2**20,
        )
    report("clientRSS", lambda r: r["clientRSS"] + r.get("helper", 0), 2**20)
    times = sorted(x for r in runs for x in r["samples"])
    print(
        "pooled ms p50/p95",
        round(statistics.median(times), 3),
        round(times[math.ceil(0.95 * len(times)) - 1], 3),
    )
