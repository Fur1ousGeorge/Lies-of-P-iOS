#!/usr/bin/env python3
"""Lies of P two-way save snapshots for macOS. No background process is required.

--status previews the decision. --sync only propagates an unambiguous change.
For initial Duo progress use --adopt-cloud --expect-local DIGEST from --status.
This checks locally available iCloud Drive files, never remote upload completion.
"""
import argparse
import contextlib
import ctypes
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile
import time
import uuid

NAMES = ("Account_1.sav", "Account_2.sav", "SaveData-1_Character_1.sav",
         "SaveData-1_Character_2.sav")
LIMIT = 64 * 1024 * 1024
HEX = re.compile(r"[0-9a-f]{64}")
UUID = re.compile(r"[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}")
DATALESS = 0x40000000  # macOS SF_DATALESS
SWAP = 0x2            # Darwin renamex_np(RENAME_SWAP)


class Stop(Exception):
    pass


def check(ok, reason):
    if not ok:
        raise Stop(reason)


def exists(path):
    try:
        path.lstat()
        return True
    except FileNotFoundError:
        return False


def available(info, path):
    check(not getattr(info, "st_flags", 0) & DATALESS,
          f"Download {path} in Finder, then retry.")


def folder(path):
    info = path.lstat()
    available(info, path)
    check(stat.S_ISDIR(info.st_mode), f"Expected an ordinary directory at {path}.")
    return path


def read(path, limit=LIMIT):
    info = path.lstat()
    available(info, path)
    check(stat.S_ISREG(info.st_mode) and info.st_size <= limit,
          f"Unexpected file or size at {path}.")
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as f:
        data = f.read(limit + 1)
        after = os.fstat(f.fileno())
    check(len(data) == info.st_size and
          (info.st_ino, info.st_mtime_ns, info.st_size) ==
          (after.st_ino, after.st_mtime_ns, after.st_size), f"Unstable file {path}.")
    return data


def read_saves(path):
    result = {}
    for name in NAMES:
        data = read(path / name)
        check(len(data) >= 64 and data.startswith(b"GVAS"), f"Invalid Unreal save {path/name}.")
        result[name] = data
    return result


def sha(data):
    return hashlib.sha256(data).hexdigest()


def hashes(blobs):
    return {k: sha(v) for k, v in blobs.items()}


def encode(obj):
    return (json.dumps(obj, sort_keys=True, separators=(",", ":")) + "\n").encode()


def unique(pairs):
    obj = dict(pairs)
    check(len(obj) == len(pairs), "Duplicate JSON keys.")
    return obj


def record(path, cloud=False):
    obj = json.loads(read(path, 65536).decode("utf-8"), object_pairs_hook=unique)
    check(isinstance(obj, dict), f"Invalid JSON object {path}.")
    files = obj.get("files")
    check(isinstance(files, dict) and set(files) == set(NAMES)
          and all(isinstance(v, str) and HEX.fullmatch(v) for v in files.values()),
          f"Invalid file manifest at {path}.")
    sid = obj.get("id")
    check(isinstance(sid, str) and UUID.fullmatch(sid), f"Invalid ID at {path}.")
    if cloud:
        t, parent = obj.get("created"), obj.get("parent")
        check(type(obj.get("version")) is int and obj["version"] == 1
              and sid.lower() == path.parent.name.lower()
              and isinstance(parent, str) and (parent == "" or UUID.fullmatch(parent))
              and obj.get("origin") in ("Mac", "Duo")
              and type(t) in (int, float) and 0 < t < 1e15 and math.isfinite(t),
              f"Invalid snapshot metadata at {path}.")
    return obj


def children(path):
    return [p for p in folder(path).iterdir() if p.name != ".DS_Store"]


def history(root):
    if not exists(root):
        return []
    entries = children(root)
    check(not entries or (len(entries) == 1 and entries[0].name == "Snapshots"),
          "Unexpected sync folder contents. Check iCloud downloads and conflicts.")
    if not entries:
        return []
    nodes = {}
    for path in children(root / "Snapshots"):
        key = path.name.lower()
        check(UUID.fullmatch(path.name) and key not in nodes,
              f"Unexpected snapshot {path.name}. Check iCloud downloads or conflicts.")
        contents = children(path)
        check({f.name for f in contents} == set(NAMES) | {"manifest.json"}
              and all(stat.S_ISREG(f.lstat().st_mode) for f in contents),
              f"Incomplete or conflicted snapshot {path.name}. Wait for iCloud Drive.")
        nodes[key] = (path, record(path / "manifest.json", True))
    if not nodes:
        return []
    heads = set(nodes) - {m["parent"].lower() for _, m in nodes.values()}
    check(len(heads) == 1, "Cloud history has competing heads or a cycle. No automatic merge.")
    key, chain = heads.pop(), []
    while key:
        check(key in nodes, "Missing snapshot parent or cycle. Check iCloud Drive.")
        pair = nodes.pop(key)
        chain.append(pair)
        key = pair[1]["parent"].lower()
    check(not nodes, "Disconnected cloud history. No automatic merge.")
    return chain


def idle():
    # CFBundleExecutable is LiesofP. Fail closed if process enumeration fails.
    result = subprocess.run(["/usr/bin/pgrep", "-ix", "LiesofP|LiesofP-Mac-Shipping|Lies of P"],
                            stdout=subprocess.DEVNULL)
    check(result.returncode == 1, "Quit Lies of P first or check process access.")


def write_new(path, data):
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())


def replace_file(path, data):
    with tempfile.TemporaryDirectory(prefix=".write-", dir=path.parent) as tmp:
        new = Path(tmp) / path.name
        write_new(new, data)
        os.replace(new, path)


def exchange(a, b):
    rename = ctypes.CDLL(None, use_errno=True).renamex_np
    rename.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint)
    rename.restype = ctypes.c_int
    if rename(os.fsencode(a), os.fsencode(b), SWAP):
        err = ctypes.get_errno()
        raise OSError(err, f"Atomic directory exchange failed. {os.strerror(err)}")


def all_local(path):
    # Copy only regular files. Unknown nested layouts must be reviewed manually.
    return {p.name: read(p) for p in folder(path).iterdir()}


class Sync:
    def __init__(self, home):
        support = home / "Library/Application Support"
        self.saves = support / "Neowiz/LiesofP/Saved/SaveGames"
        self.drive = home / "Library/Mobile Documents/com~apple~CloudDocs"
        self.root = self.drive / "Lies of P Sync"
        self.private = support / "Lies of P Sync"
        self.state = self.private / "state.json"

    @contextlib.contextmanager
    def lock(self):
        self.private.mkdir(mode=0o700, exist_ok=True)
        folder(self.private)
        with os.fdopen(os.open(self.private / "sync.lock", os.O_RDWR | os.O_CREAT |
                               os.O_NOFOLLOW, 0o600), "r+") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise Stop("Another Mac sync is active.")
            yield

    def get_head(self, state):
        check(exists(self.drive), "iCloud Drive is unavailable. Sign in and wait for Finder.")
        folder(self.drive)
        chain = history(self.root)
        if state:
            base = next((m for _, m in chain if m["id"].lower() == state["id"].lower()), None)
            check(base and base["files"] == state["files"],
                  "Saved baseline absent or changed in iCloud Drive. Wait for sync.")
        if not chain:
            return None, None
        path, head = chain[0]
        data = read_saves(path)
        check(hashes(data) == head["files"], "Cloud snapshot checksum mismatch. Wait for sync.")
        return head, data

    def publish(self, local, head):
        self.root.mkdir(mode=0o700, exist_ok=True)
        snapshots = folder(self.root) / "Snapshots"
        snapshots.mkdir(mode=0o700, exist_ok=True)
        sid = str(uuid.uuid4())
        path = folder(snapshots) / sid
        path.mkdir(mode=0o700)
        manifest = dict(version=1, id=sid, parent=head["id"] if head else "",
                        origin="Mac", created=int(time.time()), files=hashes(local))
        for name, data in local.items():
            write_new(path / name, data)
        check(hashes(read_saves(path)) == manifest["files"], "Snapshot verification failed.")
        write_new(path / "manifest.json", encode(manifest))
        return manifest

    def install(self, account, incoming, current, unchanged):
        backups = self.private / "Backups"
        backups.mkdir(mode=0o700, exist_ok=True)
        backup = folder(backups) / (time.strftime("%Y%m%d-%H%M%S-") + str(uuid.uuid4()))
        before = all_local(account)
        check(all(before[k] == v for k, v in current.items()), "Mac save changed.")
        backup.mkdir(mode=0o700)
        for name, data in before.items():
            write_new(backup / name, incoming.get(name, data))
        check(all_local(backup) == {**before, **incoming}, "Import staging verification failed.")
        unchanged()
        check(before == all_local(account), "Mac save folder changed while staging.")
        idle()
        exchange(backup, account)
        print(f"Original Mac folder preserved at {backup}")
        check(all_local(backup) == before and all_local(account) == {**before, **incoming},
              "Concurrent local change. Check the backup before continuing.")

    def run(self, mode, expected=None):
        accounts = [p for p in folder(self.saves).iterdir() if re.fullmatch(r"[0-9]+", p.name)]
        check(len(accounts) == 1, "Expected exactly one numeric Mac save folder.")
        account = folder(accounts[0])
        local = read_saves(account)
        files = hashes(local)
        digest = sha(encode(files))
        print(f"Mac digest {digest}")
        if exists(self.private):
            folder(self.private)
        state = record(self.state) if exists(self.state) else None
        check(not state or state.get("account") == account.name,
              "Mac save account differs from the stored baseline.")
        head, incoming = self.get_head(state)
        print("iCloud Drive local head", head["id"] + " (" + head["origin"] + ")" if head else "empty")
        if mode == "adopt":
            check(not state and head and head["origin"] == "Duo",
                  "Initial adoption requires no Mac baseline and a verified Duo head.")
            check(digest == expected, "Mac digest mismatch. Preview again with --status.")
            action = "import"
        elif not head:
            action = "publish"
        elif files == head["files"]:
            action = "current" if state and state["id"].lower() == head["id"].lower() else "baseline"
        elif not state:
            check(head["origin"] == "Duo", "No common baseline. Keep both sets for manual review.")
            print(f"Initial Duo import would replace Mac progress after backup. "
                  f"To approve, use --adopt-cloud --expect-local {digest}")
            check(mode == "status", "No common baseline. Automatic sync refused.")
            return
        elif state["files"] == files:
            action = "import"
        elif state["id"].lower() == head["id"].lower():
            action = "publish"
        else:
            raise Stop("Both sides changed. Kept both copies for manual review.")
        print(("Planned" if mode == "status" else "Selected") + " action " + action)
        if mode == "status" or action == "current":
            return

        def unchanged():
            check(self.get_head(state)[0] == head, "Cloud head changed. Retry.")
            check(read_saves(account) == local, "Mac save changed. Retry.")
            idle()

        unchanged()
        if action == "publish":
            head = self.publish(local, head)
        elif action == "import":
            self.install(account, incoming, local, unchanged)
        check(self.get_head(state)[0] == head and hashes(read_saves(account)) == head["files"],
              "Files changed during sync. Baseline left unchanged.")
        replace_file(self.state, encode(dict(id=head["id"], files=head["files"], account=account.name)))
        print("Verified locally. Allow iCloud Drive to finish syncing before switching devices.")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    opts = p.add_mutually_exclusive_group()
    for flag, mode in (("status", "status"), ("sync", "sync"), ("adopt-cloud", "adopt")):
        opts.add_argument("--" + flag, dest="mode", action="store_const", const=mode)
    p.add_argument("--expect-local", metavar="SHA256")
    p.set_defaults(mode="status")
    args = p.parse_args()
    if args.mode == "adopt" and not HEX.fullmatch(args.expect_local or ""):
        p.error("--adopt-cloud requires --expect-local and the Mac digest from --status")
    if args.mode != "adopt" and args.expect_local is not None:
        p.error("--expect-local only applies to --adopt-cloud")
    target = Sync(Path.home())
    try:
        if args.mode == "status":
            target.run(args.mode)
        else:
            idle()
            os.umask(0o077)
            with target.lock():
                target.run(args.mode, args.expect_local)
    except (OSError, ValueError, Stop, RecursionError) as exc:
        print(f"Stopped. {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
