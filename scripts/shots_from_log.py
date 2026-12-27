"""Rebuild the screenshots the visual test printed into its log.

`flutter test` uninstalls the app when it exits, so the files it wrote on the
device are gone by the time the job could pull them, and adb cannot read
/sdcard/Android/data on API 30+ anyway. The test therefore prints each PNG as
base64 chunks; this puts them back together.

Usage: shots_from_log.py <log path> <output dir>
"""
import base64
import os
import sys

log_path, out_dir = sys.argv[1], sys.argv[2]
os.makedirs(out_dir, exist_ok=True)

parts = {}
done = set()
with open(log_path, errors='ignore') as handle:
    for line in handle:
        if 'SHOTDATA|' in line:
            body = line.split('SHOTDATA|', 1)[1].rstrip('\n')
            name, _, chunk = body.partition('|')
            if name and chunk:
                parts.setdefault(name, []).append(chunk)
        elif 'SHOTEND|' in line:
            body = line.split('SHOTEND|', 1)[1].strip()
            done.add(body)

written = 0
for name, chunks in parts.items():
    if name not in done:
        print(f'skipping incomplete shot {name}')
        continue
    try:
        data = base64.b64decode(''.join(chunks))
    except Exception as error:  # noqa: BLE001 - reported, never raised
        print(f'could not decode {name}: {error}')
        continue
    with open(os.path.join(out_dir, f'{name}.png'), 'wb') as handle:
        handle.write(data)
    written += 1

print(f'wrote {written} screenshot(s) to {out_dir}')
if written == 0:
    sys.exit(1)
