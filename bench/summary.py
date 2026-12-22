"""Group measurements by platform, device, client, build mode and metric."""
import csv
import math
import sys
from collections import defaultdict

FIELDS = 'platform device client mode metric run value'.split()


def summarize(stream):
    groups = defaultdict(dict)
    for row in csv.DictReader(stream):
        key = tuple(row[k] for k in FIELDS[:5])
        num = int(row['run'])
        value = float(row['value'])
        if not all(key) or num < 1 or num in groups[key] or not math.isfinite(value) or value < 0:
            raise ValueError(f'Invalid or duplicate measurement {key} run {num}')
        groups[key][num] = value
    if not groups:
        raise ValueError('No measurements')
    for key, values in sorted(groups.items()):
        x = sorted(values.values())
        n = len(x)
        yield (*key, n, x[math.ceil(.5*n)-1], x[math.ceil(.95*n)-1])


if __name__ == '__main__':
    writer = csv.writer(sys.stdout)
    writer.writerow(FIELDS[:5]+['n','p50','p95'])
    with open(sys.argv[1], encoding='utf8') as stream:
        writer.writerows(summarize(stream))
