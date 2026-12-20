#!/usr/bin/env python3
"""Copy missing Lies of P assets to the configured UDID, dry run unless --apply.

python3 transfer.py
python3 transfer.py --apply --match '*.metallib' --match 'Movies/Splash/*'
python3 transfer.py --apply --match 'Paks/pakchunk0*'
python3 transfer.py --apply
python3 transfer.py --verify

Rerunning skips files already present at their expected size. An interrupted
file restarts from its beginning. No remote deletion, no writes to Saved.
Sizes cannot detect corruption or different files of the same length.
"""
import argparse
import fcntl
from fnmatch import fnmatchcase
import json
import os
import verify
from pathlib import Path
import subprocess
import sys
import tempfile
import time

SRC = verify.ASSETS
LOG = verify.ROOT / 'logs'
BATCH = 512 * 1024**2


def preflight():
    verify.check_outputs()
    verify.bundle_id()
    verify.device_id()
    return verify.check_content(verify.game_source())


def device(*args, timeout):
    domain = ['--device', verify.device_id(), '--domain-type', 'appDataContainer',
              '--domain-identifier', verify.bundle_id()]
    p = subprocess.run(['xcrun', 'devicectl', 'device', *args, *domain, '-t', str(timeout),
                        '--quiet', '--json-output', '-'], capture_output=True, text=True,
                       timeout=timeout + 30)
    if p.returncode:
        raise RuntimeError((p.stderr or p.stdout or f'devicectl returned {p.returncode}')[-750:])
    data = json.loads(p.stdout)
    if data['info']['outcome'] != 'success':
        raise RuntimeError(str(data.get('error', 'devicectl failed'))[:750])
    return data.get('result', {})


def remote(expected):
    result = device('info', 'files', '--subdirectory', 'Documents', '--recurse', timeout=30)
    if result['domainIdentifier'] != verify.bundle_id() or result['domain'] != 'appDataContainer':
        raise ValueError('Unexpected container')
    files = {}
    for item in result['files']:
        path = item['relativePath']
        if path != 'Content' and not path.startswith('Content/'):
            continue
        r = item['resources']
        if r['isSymbolicLink']:
            raise ValueError(f'Unexpected destination symlink {path}')
        name = path.removeprefix('Content/')
        if r['isDirectory']:
            if name in expected:
                raise ValueError(f'Directory instead of file {path}')
            continue
        if path == 'Content' or any(k.startswith(name + '/') for k in expected):
            raise ValueError(f'File instead of directory {path}')
        if name not in expected:
            raise ValueError(f'Unexpected remote file in Content: {name}. Check your version before proceeding.')
        files[name] = item['metadata']['size']
    return files


def plan(sizes, existing):
    pending = [k for k, size in sizes.items() if existing.get(k) != size]
    def priority(k):
        if k.endswith('.metallib'): return 0
        if k.startswith('Movies/Splash/'): return 1
        if k.startswith(('Paks/pakchunk0_s5-', 'Paks/pakchunk1_s4-', 'Paks/pakchunk2_s8-')): return 2
        if k.startswith('Paks/'): return 3
        return 4
    pending.sort(key=lambda k: (priority(k), k))
    size = sum(sizes[k] for k in pending)
    print(f'{len(sizes)-len(pending)}/{len(sizes)} selected files match. {len(pending)} pending, {size:,} bytes.')
    return pending


def send(batch):
    # The destination is always the same directory. Only missing/short files
    # go into the temporary APFS clone, never the other assets or the saves.
    with tempfile.TemporaryDirectory(prefix='content-', dir=LOG) as tmp:
        tree = Path(tmp) / 'Content'
        for key in batch:
            dst = tree / key
            dst.parent.mkdir(parents=True, exist_ok=True)
            subprocess.run(['/bin/cp', '-c', SRC / key, dst], check=True)
            dst.touch()
        device('copy', 'to', '--source', str(tree), '--destination', 'Documents/Content',
               '--remove-existing-content', 'false', timeout=1800)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--apply', action='store_true', help='Transfer and verify. Default is a read-only plan.')
    mode.add_argument('--verify', action='store_true', help='Read only. Exit 2 if selected files are incomplete.')
    mode.add_argument('--dry-run', action='store_true', help='Only inspect and report the plan (default).')
    parser.add_argument('--match', action='append', help='Relative filename glob. Repeat to select more groups.')
    args = parser.parse_args()
    all_sizes = preflight()
    sizes = all_sizes
    if args.match:
        for pattern in args.match:
            if not any(fnmatchcase(k, pattern) for k in all_sizes):
                raise ValueError(f'No match for {pattern!r}')
        sizes = {k: n for k, n in all_sizes.items() if any(fnmatchcase(k, p) for p in args.match)}
    if args.apply:
        LOG.mkdir(exist_ok=True)
        lock = os.open(LOG / 'content-transfer.lock', os.O_WRONLY | os.O_CREAT | os.O_NOFOLLOW, 0o600)
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    errors = 0
    while True:
        try:
            existing = remote(all_sizes)
            pending = plan(sizes, existing)
            if not pending:
                return 0
            if not args.apply:
                for k in pending:
                    print(f'  {k}: {existing.get(k, 0):,} / {sizes[k]:,} bytes')
                return 2 if args.verify else 0
            batch, total = [], 0
            for k in pending:
                if batch and total + sizes[k] > BATCH:
                    break
                batch.append(k)
                total += sizes[k]
            print(f'Copying {batch[0]} and {len(batch)-1} more, {total:,} bytes', flush=True)
            start = time.monotonic()
            send(batch)
            check = remote(all_sizes)
            failed = [k for k in batch if check.get(k) != sizes[k]]
            if failed:
                raise RuntimeError(f'Size check failed on {failed[:3]}')
            print(f'Batch verified by size at {total/1e6/(time.monotonic()-start):.1f} MB/s', flush=True)
            errors = 0
        except (RuntimeError, subprocess.TimeoutExpired) as exc:
            errors += 1
            if not args.apply or errors > 3:
                raise
            print(f'{exc}\nRetry {errors}/3 after rescanning the device.', file=sys.stderr)
            time.sleep(3 * errors)


if __name__ == '__main__':
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit('Interrupted. Rerun to resume at the incomplete file.')
    except (OSError, RuntimeError, ValueError, KeyError, subprocess.SubprocessError) as exc:
        sys.exit(f'Transfer stopped. {exc}')
