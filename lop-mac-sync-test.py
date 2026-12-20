#!/usr/bin/env python3
"""Use only a synthetic home within logs. Never run against live data."""
import contextlib
import importlib.util
import io
import os
from pathlib import Path
import tempfile
import subprocess
import unittest
from unittest import mock
import uuid

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("sync", HERE / "lop-mac-sync.py")
s = importlib.util.module_from_spec(spec)
spec.loader.exec_module(s)


def saves(marker):
    return {k: b"GVAS" + marker + k.encode() + bytes(64) for k in s.NAMES}


class SyncTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(dir=HERE)
        self.addCleanup(tmp.cleanup)
        self.x = s.Sync(Path(tmp.name))
        self.a = self.x.saves / "123456"
        self.a.mkdir(parents=True)
        self.x.drive.mkdir(parents=True)
        self.orig = {**saves(b"A"), "OptionSlot.sav": b"Opt", "steam_autocloud.vdf": b"Steam"}
        for k,v in self.orig.items():
            (self.a/k).write_bytes(v)
        self.digest = s.sha(s.encode(s.hashes(s.read_saves(self.a))))
        self.game = mock.patch.object(s, "idle")
        self.idle = self.game.start()
        self.addCleanup(self.game.stop)
        self.stdout = contextlib.redirect_stdout(io.StringIO())
        self.stdout.__enter__()
        self.addCleanup(self.stdout.__exit__, None, None, None)

    def duo(self, marker=b"B", parent=""):
        sid = str(uuid.uuid4()).upper()
        path = self.x.root / "Snapshots" / sid
        path.mkdir(parents=True)
        for k,v in saves(marker).items():
            (path/k).write_bytes(v)
        data = dict(version=1, id=sid, parent=parent, created=1700000000,
                    origin="Duo", files=s.hashes(saves(marker)))
        (path/"manifest.json").write_bytes(s.encode(data))
        return path

    def do(self, mode="sync", digest=None):
        with self.x.lock():
            self.x.run(mode,digest)

    def test_preview(self):
        self.duo()
        self.x.run("status")
        self.assertFalse(self.x.private.exists())
        self.assertEqual(s.all_local(self.a), self.orig)

    def test_roundtrip(self):
        first = self.duo()
        self.assertRaises(s.Stop, self.do)
        self.assertRaises(s.Stop, self.do, "adopt", "a"*64)
        self.assertEqual(s.all_local(self.a), self.orig)
        self.do("adopt", self.digest)
        self.assertEqual(s.all_local(self.a), {**self.orig, **saves(b"B")})
        self.assertEqual(s.all_local(next((self.x.private/"Backups").iterdir())), self.orig)
        self.assertRaises(s.Stop, self.do, "adopt", self.digest)
        self.do()
        self.assertEqual(len(s.history(self.x.root)),1)
        for k,v in saves(b"C").items():
            (self.a/k).write_bytes(v)
        self.do()
        path,head = s.history(self.x.root)[0]
        self.assertEqual(s.read_saves(path),saves(b"C"))
        self.assertEqual(head["parent"], first.name)
        self.assertEqual(set(p.name for p in path.iterdir()),set(s.NAMES)|{"manifest.json"})
        self.duo(b"D",path.name)
        self.do()
        self.assertEqual(s.all_local(self.a), {**self.orig, **saves(b"D")})
        self.assertEqual(len(list((self.x.private/"Backups").iterdir())),2)

    def test_conflict(self):
        first=self.duo(b"A")
        self.do()
        last=self.x.state.read_bytes()
        self.duo(b"B",first.name)
        (self.a/s.NAMES[0]).write_bytes(b"GVASchanged" + bytes(64))
        self.assertRaises(s.Stop,self.do)
        self.assertEqual(last,self.x.state.read_bytes())
        self.assertEqual((self.a/s.NAMES[0]).read_bytes(),b"GVASchanged" + bytes(64))

    def test_offline(self):
        self.x.drive.rmdir()
        self.assertRaises(s.Stop,self.do)
        self.assertFalse(self.x.drive.exists())

    def test_missing_baseline(self):
        self.do()
        self.x.root.rename(self.x.drive/"Gone")
        self.assertRaises(s.Stop,self.do)
        self.assertFalse(self.x.root.exists())

    def test_missing_parent(self):
        self.duo(parent=str(uuid.uuid4()))
        self.assertRaises(s.Stop,self.do,"adopt",self.digest)

    def test_placeholder(self):
        path=self.duo()
        (path/s.NAMES[0]).rename(path/".Account_1.sav.icloud")
        self.assertRaises(s.Stop,self.do,"adopt",self.digest)

    def test_missing_manifest(self):
        path=self.duo()
        (path/"manifest.json").unlink()
        self.assertRaises(s.Stop,self.do,"adopt",self.digest)

    def test_hash(self):
        path=self.duo()
        (path/s.NAMES[0]).write_bytes(b"GVASbad" + bytes(64))
        self.assertRaises(s.Stop,self.do,"adopt",self.digest)

    def test_branch(self):
        parent=self.duo(b"A")
        self.duo(b"B",parent.name)
        self.duo(b"C",parent.name)
        self.assertRaises(s.Stop,self.do,"adopt",self.digest)

    def test_opening_during_import(self):
        self.duo()
        self.idle.side_effect=[None,None,s.Stop("game opened")]
        self.assertRaises(s.Stop,self.do,"adopt",self.digest)
        self.assertEqual(s.all_local(self.a),self.orig)
        self.assertFalse(self.x.state.exists())

    def test_lock(self):
        with self.x.lock():
            self.assertRaises(s.Stop,self.do)

    def test_symlink(self):
        path=self.duo()
        (path/s.NAMES[0]).unlink()
        (path/s.NAMES[0]).symlink_to(self.a/s.NAMES[0])
        self.assertRaises(s.Stop,self.do,"adopt",self.digest)

    def test_short_save(self):
        (self.a/s.NAMES[0]).write_bytes(b"GVASpartial")
        self.assertRaises(s.Stop,self.do)
        self.assertFalse(self.x.root.exists())

    def test_initial_upload(self):
        self.do()
        path,m=s.history(self.x.root)[0]
        self.assertEqual(m["parent"], "")
        self.assertEqual(m["origin"], "Mac")
        self.assertEqual(s.read_saves(path), saves(b"A"))
        self.assertEqual(s.all_local(self.a), self.orig)

    def test_multiple_accounts(self):
        (self.x.saves/"001").mkdir()
        self.assertRaises(s.Stop,self.do)


    def test_duo_interoperability(self):
        root = self.a.parents[6]
        self.assertEqual(root.parent, HERE)
        source = root/"core.m"
        source.write_text("""
#define LOP_CLOUD_TEST 1
#import "AppKit_Cloud.m"
int main(int argc, const char **argv) {
 @autoreleasepool {
    NSURL *save=[NSURL fileURLWithPath:@(argv[1])];
    NSURL *local=[NSURL fileURLWithPath:@(argv[2])];
    NSURL *cloud=[NSURL fileURLWithPath:@(argv[3])];
    NSString *result=LOPSyncCore(save,local,cloud,NO);
    if ([result hasPrefix:@"Mac progress ready."]) {
        NSURL *next=child(local,@"incoming");
        NSDictionary *m=readJSON(child(next,@"manifest.json"));
        NSDictionary *state=readJSON(child(local,@"state.json"));
        if (!validManifest(m) || !validManifest(state) ||
            ![scanSaves(save) isEqual:state[@"files"]] ||
            ![scanSaves(next) isEqual:m[@"files"]] ||
            !LOPApply(save,local,next,m,state[@"files"])) return 2;
    }
 }
 return 0;
}
""")
        exe, duo, local = root/"duo", root/"saves", root/"duoState"
        duo.mkdir()
        local.mkdir()
        env = dict(os.environ, HOME=str(root), TMPDIR=str(root),
                   CLANG_MODULE_CACHE_PATH=str(root/"cache"))
        subprocess.run(["/usr/bin/clang", "-fobjc-arc", "-fblocks", "-framework", "Foundation",
                        "-I", HERE/"src/shim/overrides", source, "-o", exe],
                       env=env, check=True)
        def on_duo():
            subprocess.run([exe,duo,local,self.x.root],env=env,check=True)
        for name,data in saves(b"B").items():
            (duo/name).write_bytes(data)
        on_duo()
        self.do("adopt",self.digest)
        self.assertEqual(s.read_saves(self.a),saves(b"B"))
        for name,data in saves(b"C").items():
            (self.a/name).write_bytes(data)
        self.do()
        on_duo()
        self.assertEqual(s.read_saves(duo),saves(b"C"))
        for name,data in saves(b"D").items():
            (duo/name).write_bytes(data)
        on_duo()
        self.do()
        self.assertEqual(s.read_saves(self.a),saves(b"D"))
        self.assertEqual(len(s.history(self.x.root)),3)

if __name__ == "__main__":
    unittest.main()
