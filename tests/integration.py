"""Black-box worker tests. All games, saves and device roots are temporary."""
from contextlib import closing
import fcntl
import hashlib
import os
from pathlib import Path
import sqlite3
import struct
import subprocess
import tempfile
import unittest
import zlib

APP = Path(__file__).resolve().parents[1] / "build/Kairo.app/Contents/MacOS/Kairo"
TITLE = "0004000000abcdef"
ZERO = "0" * 32
DATA = Path("sdmc", "Nintendo 3DS", ZERO, ZERO, "title", TITLE[:8], TITLE[8:], "data")


def cartridge(title=TITLE):
    header = bytearray(512)
    header[256:260] = b"NCCH"
    header[280:288] = int(title, 16).to_bytes(8, "little")
    return bytes(header)


class Worker(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="Kairo-integration-")
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name).resolve()
        self.a = self.base / "Device A"
        self.b = self.base / "Device B"
        self.shared = self.base / "Shared"
        self.shared.mkdir()
        self.rom = self.base / "Test.3ds"
        self.rom.write_bytes(cartridge())
        self.game = hashlib.sha256(cartridge()).hexdigest()

    def worker(self, root, kind, game="", value=""):
        result = subprocess.run(
            [APP, "--worker", kind, game, str(value)],
            env=dict(os.environ, KAIRO_TEST_ROOT=str(root)),
            cwd=self.base, capture_output=True, text=True, timeout=30
        )
        self.assertEqual(result.returncode, 0, (kind, result.stdout, result.stderr))
        self.assertIn("clear\t1\n", result.stdout)
        self.assertIn("status\t", result.stdout)
        return result.stdout

    def rows(self, root, sql):
        db = (root / "library.sqlite").as_uri() + "?mode=ro"
        with closing(sqlite3.connect(db, uri=True)) as conn:
            return conn.execute(sql).fetchall()

    def test_library(self):
        self.assertNotIn("game\t", self.worker(self.a, "load"))
        self.assertIn(self.game, self.worker(self.a, "import", value=self.rom))
        title = "O'Brien · Höhle"
        self.worker(self.a, "rename", self.game, title)
        self.worker(self.a, "favorite", self.game)
        self.worker(self.a, "import", value=self.rom)
        self.worker(self.a, "rename", self.game, " ")
        self.worker(self.a, "rename", self.game, "invalid\tname")
        self.assertIn(f"game\t{self.game}\t{title}\t", self.worker(self.a, "load"))
        self.assertEqual(self.rows(self.a, "SELECT id,tid,title,favorite,seconds FROM games"),
                         [(self.game, TITLE, title, 1, 0)])
        self.worker(self.a, "favorite", self.game)
        self.assertEqual(self.rows(self.a, "SELECT favorite FROM games"), [(0,)])

    def test_export_preserves_original_and_history(self):
        self.worker(self.a, "import", value=self.rom)
        self.write_save(self.a, b"immutable")
        self.worker(self.a, "backup", self.game)
        version, = self.history(self.a)
        archive, = (self.a/"Versions"/self.game).glob("*.sav")
        before = archive.read_bytes()
        reply = self.worker(self.a, "export", self.game, version)
        self.assertIn("Sicherung exportiert", reply)
        self.assertIn("version\t", reply)
        copy, = (self.a/"Exports"/self.game).glob("*.sav")
        self.assertEqual(copy.read_bytes(), before)
        self.assertEqual(archive.read_bytes(), before)
        self.assertEqual(self.history(self.a), [version])

    def test_cover(self):
        def chunk(name, payload):
            return (struct.pack(">I", len(payload)) + name + payload
                    + struct.pack(">I", zlib.crc32(name + payload)))

        self.worker(self.a, "import", value=self.rom)
        art = self.base / "Fixture.png"
        image = (b"\x89PNG\r\n\x1a\n"
                 + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0))
                 + chunk(b"IDAT", zlib.compress(b"\0\x80\x40\x20"))
                 + chunk(b"IEND", b""))
        art.write_bytes(image)
        self.worker(self.a, "cover", self.game, art)
        ((cover,),) = self.rows(self.a, "SELECT cover FROM games")
        self.assertIn(self.a, Path(cover).parents)
        self.assertEqual(Path(cover).read_bytes(), image)
        art.write_bytes(b"invalid")
        self.worker(self.a, "cover", self.game, art)
        self.assertEqual(self.rows(self.a, "SELECT cover FROM games"), [(cover,)])
        self.assertEqual(Path(cover).read_bytes(), image)

    def test_invalid_inputs(self):
        self.worker(self.a, "import", value=self.base / "missing.3ds")
        self.worker(self.a, "import", value="relative.3ds")
        self.assertEqual(self.rows(self.a, "SELECT id FROM games"), [])
        sql = "SELECT k,v FROM prefs ORDER BY k"
        initial = self.rows(self.a, sql)
        self.worker(self.a, "emulator", value=self.rom)
        self.worker(self.a, "cloud", value=self.base / "missing")
        self.assertEqual(self.rows(self.a, sql), initial)

    def test_folder(self):
        folder = self.base / "Games"
        nested = folder / "Nested"
        nested.mkdir(parents=True)
        other = cartridge("0004000000abcd00")
        (nested / "Other.CCI").write_bytes(other)
        (folder / "Wrong.cia").write_bytes(cartridge("0004000000aaaa00"))
        (folder / "Invalid.3ds").write_bytes(b"truncated")
        (folder / "First.3ds").write_bytes(cartridge())
        (nested / "Duplicate.3DS").write_bytes(cartridge())
        for _ in range(2):
            self.worker(self.a, "folder", value=folder)
            self.assertCountEqual(self.rows(self.a, "SELECT id FROM games"),
                                  [(self.game,), (hashlib.sha256(other).hexdigest(),)])

    def data(self, root):
        return root / "Sessions" / self.game / DATA

    def write_save(self, root, payload):
        data = self.data(root)
        (data / "00000001").mkdir(parents=True, exist_ok=True)
        (data / "00000001.metadata").write_bytes(b"synthetic-format")
        (data / "00000001/slot.bin").write_bytes(payload)

    def verify_save(self, root, payload):
        data = self.data(root)
        self.assertEqual((data / "00000001/slot.bin").read_bytes(), payload)
        self.assertEqual((data / "00000001.metadata").read_bytes(), b"synthetic-format")

    def history(self, root):
        result = self.worker(root, "history", self.game)
        versions = [line.partition("\t")[2] for line in result.splitlines()
                    if line.startswith("version\t")]
        self.assertTrue(versions, result)
        return versions

    def test_damaged_slot_cannot_advance_history(self):
        self.worker(self.a, "import", value=self.rom)
        self.write_save(self.a, b"healthy")
        self.worker(self.a, "backup", self.game)
        version, = self.history(self.a)
        for payload in (b"", bytes(1024)):
            self.write_save(self.a, payload)
            (self.data(self.a) / "00000001/global").write_bytes(b"global")
            self.assertIn("Gestoppt", self.worker(self.a, "backup", self.game))
            self.assertEqual(self.history(self.a), [version])
        self.worker(self.a, "restore", self.game, version)
        self.verify_save(self.a, b"healthy")

    def test_local_recovery(self):
        self.worker(self.a, "import", value=self.rom)
        self.write_save(self.a, b"old")
        self.worker(self.a, "backup", self.game)
        first, = self.history(self.a)
        self.write_save(self.a, b"new")
        self.worker(self.a, "backup", self.game)
        versions = self.history(self.a)
        self.assertEqual(len(versions), 2)
        second, = set(versions) - {first}
        self.worker(self.a, "restore", self.game, "../invalid")
        self.verify_save(self.a, b"new")
        self.worker(self.a, "restore", self.game, first)
        self.verify_save(self.a, b"old")
        self.worker(self.a, "restore", self.game, second)
        self.verify_save(self.a, b"new")

    def test_corrupt_restore(self):
        self.worker(self.a, "import", value=self.rom)
        self.write_save(self.a, b"saved")
        self.worker(self.a, "backup", self.game)
        version, = self.history(self.a)
        archive, = (self.a / "Versions" / self.game).glob("*.sav")
        archive.write_bytes(b"damaged")
        self.write_save(self.a, b"working")
        result = self.worker(self.a, "restore", self.game, version)
        self.assertIn("Fehler", result)
        self.verify_save(self.a, b"working")
        self.assertEqual(archive.read_bytes(), b"damaged")

    def test_invalid_metadata(self):
        self.worker(self.a, "import", value=self.rom)
        self.write_save(self.a, b"original")
        self.worker(self.a, "backup", self.game)
        label, = self.history(self.a)
        broken = self.a / "Versions" / self.game / "bad.sav"
        broken.write_bytes(b"bad")
        self.write_save(self.a, b"changed")
        result = self.worker(self.a, "restore", self.game, label)
        self.assertIn("Versionsdaten", result)
        self.verify_save(self.a, b"changed")

    def test_offline_retry(self):
        self.worker(self.a, "import", value=self.rom)
        self.worker(self.a, "cloud", value=self.shared)
        # A regular file where a directory is expected makes publication fail.
        blocker = self.shared / "Games"
        blocker.write_bytes(b"do not replace")
        self.write_save(self.a, b"offline")
        result = self.worker(self.a, "backup", self.game)
        self.assertIn("vorgemerkt", result)
        self.assertEqual(blocker.read_bytes(), b"do not replace")
        local, = (self.a / "Versions" / self.game).glob("*.sav")
        blocker.unlink()
        # The second attempt can list the destination but cannot publish.
        remote_dir = self.shared / "Games" / self.game / "Saves"
        remote_dir.mkdir(parents=True)
        remote_dir.chmod(0o500)
        try:
            result = self.worker(self.a, "history", self.game)
            self.assertIn("vorgemerkt", result)
            self.assertFalse(any(remote_dir.iterdir()))
        finally:
            remote_dir.chmod(0o700)
        result = self.worker(self.a, "history", self.game)
        self.assertNotIn("Upload bestätigt", result)
        remote, = self.shared.rglob("*.sav")
        self.assertEqual(local.read_bytes(), remote.read_bytes())
        self.assertEqual(local.name, remote.name)

    def test_incomplete_history(self):
        self.worker(self.a, "import", value=self.rom)
        self.write_save(self.a, b"saved")
        self.worker(self.a, "backup", self.game)
        version, = self.history(self.a)
        saved, = (self.a / "Versions" / self.game).glob("*.sav")
        fields = saved.name.split("_")
        for parent in (fields[1], "f" * 24):
            fields[2] = parent
            moved = saved.rename(saved.with_name("_".join(fields)))
            self.write_save(self.a, b"unchanged")
            result = self.worker(self.a, "restore", self.game, version)
            self.assertIn("Unvollständige Versionshistorie", result)
            self.verify_save(self.a, b"unchanged")
            moved.rename(saved)

    def test_redirected_save_ancestor(self):
        self.worker(self.a, "import", value=self.rom)
        self.write_save(self.a, b"saved")
        self.worker(self.a, "backup", self.game)
        saved, = self.history(self.a)
        self.write_save(self.a, b"must stay unchanged")
        ancestor = self.data(self.a).parent
        redirected = self.base / "Redirected"
        ancestor.rename(redirected)
        ancestor.symlink_to(redirected, target_is_directory=True)
        self.worker(self.a, "restore", self.game, saved)
        self.assertEqual((redirected / "data/00000001/slot.bin").read_bytes(),
                         b"must stay unchanged")
        self.assertEqual(len(list((self.a / "Versions" / self.game).glob("*.sav"))), 1)

    def test_busy_session_blocks_restore(self):
        self.worker(self.a, "import", value=self.rom)
        self.write_save(self.a, b"initial")
        self.worker(self.a, "backup", self.game)
        version, = self.history(self.a)
        self.write_save(self.a, b"active")
        lock = self.a / "Sessions" / self.game / ".sora-session.lock"
        with lock.open("a") as stream:
            fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
            self.worker(self.a, "restore", self.game, version)
            self.verify_save(self.a, b"active")
        self.worker(self.a, "restore", self.game, version)
        self.verify_save(self.a, b"initial")

    def test_simulated_device_conflict(self):
        self.device_conflict(b"branch-A")

    def test_large_conflict(self):
        self.device_conflict(b"branch-A".ljust(10 * 1024 * 1024, b"x"))

    def device_conflict(self, branch):
        for root in (self.a, self.b):
            self.worker(root, "import", value=self.rom)
            self.worker(root, "cloud", value=self.shared)
        sql = "SELECT v FROM prefs WHERE k='device'"
        self.assertNotEqual(self.rows(self.a, sql), self.rows(self.b, sql))
        self.write_save(self.a, b"parent")
        self.worker(self.a, "backup", self.game)
        parent, = self.history(self.b)
        self.worker(self.b, "restore", self.game, parent)
        self.verify_save(self.b, b"parent")
        self.write_save(self.a, branch)
        self.write_save(self.b, b"branch-B")
        self.worker(self.a, "backup", self.game)
        before = {p: p.read_bytes() for p in self.shared.rglob("*") if p.is_file()}
        self.assertTrue(before)
        result = self.worker(self.b, "backup", self.game)
        result += self.worker(self.b, "history", self.game)
        self.assertIn("konflikt", result.lower(), result)
        self.verify_save(self.a, branch)
        self.verify_save(self.b, b"branch-B")
        for path, contents in before.items():
            self.assertEqual(path.read_bytes(), contents)
        self.assertGreaterEqual(len(self.history(self.b)), 3)
        self.assertFalse(any(self.shared.rglob("*.sqlite*")))
        # Explicitly keep A. Work with version labels as shown to the user.
        a_version, = [p for p, contents in before.items() if b"branch-A" in contents]
        prefix = a_version.name.split("_")[1][:8]
        selected, = [label for label in self.history(self.b) if prefix in label]
        result = self.worker(self.b, "restore", self.game, selected)
        self.assertIn("Wiederhergestellt", result)
        self.verify_save(self.b, branch)
        self.assertNotIn("konflikt", self.worker(self.a, "history", self.game).lower())
        self.assertTrue(any(b"branch-B" in p.read_bytes() for p in self.shared.rglob("*.sav")))


if __name__ == "__main__":
    unittest.main(verbosity=2)
