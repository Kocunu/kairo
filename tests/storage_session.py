"""Private temporary worker/device roots and a synthetic child implementing SORA's contract.

Run locally after scripts/build.sh. Add --icloud for one retained Kairo-Test UUID
folder in iCloud Drive. Never invoke the user's emulator or import personal data.
"""
import os
from pathlib import Path
import plistlib
import sqlite3
import subprocess
import sys
import time
import unittest
import uuid

import integration

LIVE = "--icloud" in sys.argv
if LIVE:
    sys.argv.remove("--icloud")

# This executable has no emulator code. It refuses to open a path outside the
# disposable test root. The marker is the same process handshake as in SORA.
CHILD = '''#!/usr/bin/env python3
from pathlib import Path
import hashlib, sys, os, time, fcntl
base = Path(os.environ["KAIRO_TEST_ROOT"]).resolve()
assert base.parent.name.startswith("Kairo-integration-")
_, arg1, file, arg2, directory = sys.argv
assert arg1=="--kairo-rom" and arg2=="--kairo-root"
rom = Path(file).resolve()
session = Path(directory).resolve()
assert rom.parent==base/"Cache/Games" and session.parent==base/"Sessions"
assert hashlib.sha256(rom.read_bytes()).hexdigest()==session.name
lock = (session/".sora-session.lock").open("a")
fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
print("KAIRO_STARTED", flush=True)
save = session / SAVE / "00000001/slot.bin"
assert save.read_bytes()==b"before"
if (base/"interrupt").exists():
    (base/"child-ready").touch()
    for _ in range(250):
        if (base/"continue").exists(): break
        time.sleep(0.02)
else:
    time.sleep(1.05)
save.write_bytes(b"after")
(base/"child-finished").touch()
if (base/"crash").exists():
    os._exit(17)
'''


def evict(share, game):
    """Only invoked on *this* test's own disposable, fully uploaded fixture."""
    source = r'''
    #import <Foundation/Foundation.h>
    #import "cloud.h"
    int main(int argc, char **argv) {
        @autoreleasepool {
            NSString *folder = [NSString stringWithUTF8String:argv[1]];
            NSString *name = folder.lastPathComponent;
            assert([name hasPrefix:@"Kairo-Test-"]);
            assert([[NSUUID alloc] initWithUUIDString:[name substringFromIndex:11]]);
            NSString *path = [folder stringByAppendingPathComponent:
                [NSString stringWithFormat:@"Games/%s/Game/cartridge.3ds",argv[2]]];
            assert([KSHA256(path) isEqual:[NSString stringWithUTF8String:argv[2]]]);
            for (int i=0;i<60 && ![KStatus(path) isEqual:@"Upload bestätigt"];i++)
                [NSThread sleepForTimeInterval:1];
            assert([KStatus(path) isEqual:@"Upload bestätigt"]);
            assert([NSFileManager.defaultManager evictUbiquitousItemAtURL:
                [NSURL fileURLWithPath:path] error:nil]);
            for (int i=0;i<20 && ![KStatus(path) isEqual:@"Nur in iCloud"];i++)
                [NSThread sleepForTimeInterval:0.5];
            NSLog(@"%@", KStatus(path));
            assert([KStatus(path) isEqual:@"Nur in iCloud"]);
        }
    }
    '''
    native = Path(__file__).resolve().parents[1] / "native"
    cmd = ["clang", "-fobjc-arc", "-framework", "Foundation", "-I", native,
           native / "cloud.m", "-x", "objective-c", "-", "-o", "evict"]
    subprocess.run(cmd, check=True, input=source, text=True)
    subprocess.run(["./evict", share, game], check=True)


class StorageSession(unittest.TestCase):
    def setUp(self):
        self.w = w = integration.Worker()
        self.addCleanup(w.doCleanups)
        w.setUp()
        self.contents = Path(str(w.base).replace("/private/var/", "/var/", 1)) / "Fixture.app/Contents"
        self.exe = self.contents / "MacOS/SessionFixture"
        self.exe.parent.mkdir(parents=True)
        self.exe.write_text(CHILD.replace(" / SAVE /", f" / {str(integration.DATA)!r} /"))
        self.exe.chmod(0o700)
        self.select(w.a, "0.5.2")
        w.worker(w.a, "import", value=w.rom)
        w.write_save(w.a, b"before")
        w.worker(w.a, "backup", w.game)

    def select(self, device, version):
        self.contents.joinpath("Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "com.kocunu.sora.kairo",
            "CFBundleShortVersionString": version,
            "CFBundleExecutable": self.exe.name,
            "CFBundlePackageType": "APPL",
        }))
        self.w.worker(device, "emulator", value=self.exe)
        actual, = self.w.rows(device, "SELECT v FROM prefs WHERE k='emulator'")
        self.assertEqual(actual, (str(self.exe),))

    def test_cloud_only_launch(self):
        w = self.w
        if LIVE:
            drive = Path.home() / "Library/Mobile Documents/com~apple~CloudDocs"
            w.shared = drive / f"Kairo-Test-{uuid.uuid4()}"
            w.shared.mkdir()
            print(w.shared.name, flush=True)
        w.worker(w.a, "cloud", value=w.shared)
        w.worker(w.a, "publishGame", w.game)
        w.worker(w.a, "backup", w.game)
        self.select(w.b, "0.5.3")
        w.worker(w.b, "cloud", value=w.shared)
        if LIVE:
            original = Path.cwd()
            try:
                os.chdir(w.base)
                evict(w.shared, w.game)
            finally:
                os.chdir(original)
        self.assertIn(w.game, w.worker(w.b, "discover"))
        self.assertFalse((w.b / f"Cache/Games/{w.game}.3ds").exists())
        self.assertFalse(w.data(w.b).exists())
        result = w.worker(w.b, "play", w.game)
        self.assertNotIn("Fehler", result, result)
        w.verify_save(w.b, b"after")
        self.assertGreaterEqual(w.rows(w.b, "SELECT seconds FROM games")[0][0], 1)
        labels = w.history(w.b)
        self.assertTrue(any("0.5.2" in label for label in labels))
        self.assertTrue(any("0.5.3" in label for label in labels))
        if LIVE:
            for _ in range(60):
                if any("0.5.3" in label and label.endswith("Upload bestätigt")
                       for label in w.history(w.b)):
                    break
                time.sleep(1)
            else:
                self.fail("Upload not acknowledged")
        self.assertEqual(len(w.history(w.a)), 2)
        w.worker(w.b, "restore", w.game, next(v for v in labels if "0.5.2" in v))
        w.verify_save(w.b, b"before")

    def test_emulator_crash(self):
        w = self.w
        (w.a / "crash").touch()
        self.assertIn("unerwartet", w.worker(w.a, "play", w.game))
        self.assertEqual(len(w.history(w.a)), 1)
        self.assertTrue(any((w.a / "Quarantine" / w.game).iterdir()))
        self.assertIn("unterbrochen", w.worker(w.a, "play", w.game))
        w.worker(w.a, "restore", w.game, w.history(w.a)[0])
        w.verify_save(w.a, b"before")

    def test_worker_interruption(self):
        w = self.w
        (w.a / "interrupt").touch()
        with subprocess.Popen([integration.APP, "--worker", "play", w.game, ""],
                              env=dict(os.environ, KAIRO_TEST_ROOT=str(w.a)),
                              cwd=w.base, stdout=subprocess.DEVNULL) as proc:
            try:
                for _ in range(250):
                    if (w.a / "child-ready").exists(): break
                    time.sleep(0.02)
                self.assertTrue((w.a / "child-ready").exists())
            finally:
                proc.kill()
                proc.wait(timeout=5)
                (w.a / "continue").touch()
        for _ in range(100):
            if (w.a / "child-finished").exists(): break
            time.sleep(0.02)
        self.assertTrue((w.a / "child-finished").exists())
        self.assertIn("unterbrochen", w.worker(w.a,"play",w.game))
        self.assertEqual(len(w.history(w.a)),1)
        w.verify_save(w.a, b"after")

    def test_journal_replay(self):
        w = self.w
        saved, = (w.a / "Versions" / w.game).glob("*.sav")
        with sqlite3.connect(w.a / "library.sqlite") as db:
            db.execute("DELETE FROM prefs WHERE k=?", (f"head-{w.game}",))
            db.execute("INSERT OR REPLACE INTO prefs VALUES (?,?)",
                       (f"pending-{w.game}", saved.name))
        w.history(w.a)
        self.assertEqual(w.rows(w.a,"SELECT v FROM prefs WHERE k LIKE 'head-%'"),
                         [(saved.name.split("_")[1],)])
        self.assertEqual(w.rows(w.a,"SELECT v FROM prefs WHERE k LIKE 'pending-%'"), [("",)])

    def test_journal_rejects_truncated_file(self):
        w = self.w
        saved, = (w.a / "Versions" / w.game).glob("*.sav")
        with sqlite3.connect(w.a / "library.sqlite") as db:
            db.execute("DELETE FROM prefs WHERE k=?", (f"head-{w.game}",))
            db.execute("INSERT OR REPLACE INTO prefs VALUES (?,?)",
                       (f"pending-{w.game}", saved.name))
        saved.write_bytes(saved.read_bytes()[:4])
        self.assertIn("Unvollständige Sicherung", w.worker(w.a, "play", w.game))
        self.assertEqual(w.rows(w.a,"SELECT v FROM prefs WHERE k LIKE 'head-%'"), [])
        self.assertEqual(w.rows(w.a,"SELECT v FROM prefs WHERE k LIKE 'pending-%'"),
                         [(saved.name,)])
        w.verify_save(w.a, b"before")
        self.assertFalse((w.a / "child-finished").exists())

    def test_restore_cannot_publish(self):
        w = self.w
        old, = w.history(w.a)
        w.write_save(w.a, b"changed")
        w.worker(w.a, "backup", w.game)
        target = w.a / "Versions" / w.game
        target.chmod(0o500)
        try:
            self.assertIn("unvollständig", w.worker(w.a, "restore", w.game, old))
        finally:
            target.chmod(0o700)
        w.verify_save(w.a, b"before")
        self.assertTrue(any(w.data(w.a).parent.glob("Kairo-Backup-*")))
        self.assertIn("unterbrochen", w.worker(w.a, "play", w.game))
        self.assertIn("Wiederhergestellt", w.worker(w.a, "restore", w.game, old))
        w.verify_save(w.a, b"before")

if __name__ == "__main__":
    unittest.main(verbosity=2)
