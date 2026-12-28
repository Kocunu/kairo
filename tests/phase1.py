"""Offline black-box tests for library migration and opt-in desktop profiles."""
from contextlib import closing
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shlex
import shutil
import sqlite3
import struct
import subprocess
import tempfile
import unittest
import zlib

from integration import APP, TITLE, cartridge

BINARY = Path(os.environ.get("KAIRO_TEST_BINARY", APP)).resolve()
OLD_SCHEMA = """
CREATE TABLE games(id TEXT PRIMARY KEY,title TEXT NOT NULL,path TEXT NOT NULL,
cover TEXT NOT NULL,last TEXT NOT NULL DEFAULT '',seconds INTEGER NOT NULL DEFAULT 0,
favorite INTEGER NOT NULL DEFAULT 0,tid TEXT NOT NULL);
CREATE TABLE prefs(k TEXT PRIMARY KEY,v TEXT NOT NULL);
"""


def png(red):
    def chunk(name, body):
        return (struct.pack(">I", len(body)) + name + body
                + struct.pack(">I", zlib.crc32(name + body)))

    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes([0, red, 64, 32])))
            + chunk(b"IEND", b""))


class AlphaMigration(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="Kairo-Test-phase1-")
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name).resolve()
        self.root = self.base / "Local Device"
        self.root.mkdir()
        self.db = self.root / "library.sqlite"
        self.cloud = self.base / "Simulated Provider"
        self.cloud.mkdir()
        self.rom = self.base / "Fixture.3ds"
        self.rom.write_bytes(cartridge())  # intentionally no retail product code
        self.game = hashlib.sha256(self.rom.read_bytes()).hexdigest()
        self.trace = self.base / "profile-invocation"
        self.runner = self.base / "Test runner"
        self.runner.write_text(
            '#!/bin/sh\n'
            f'printf "%s\\n" "$@" > {shlex.quote(str(self.trace))}\n'
            'if [ -n "$KAIRO_TEST_ROOT$KAIRO_PROGRESS" ]; then exit 13; fi\n'
        )
        self.runner.chmod(0o700)

    def invoke(self, op, game="", value=""):
        env = dict(os.environ, KAIRO_TEST_ROOT=str(self.root))
        env.pop("KAIRO_PROGRESS", None)
        result = subprocess.run(
            [BINARY, "--worker", op, game, str(value)], env=env, cwd=self.base,
            text=True, capture_output=True, timeout=15
        )
        self.assertEqual(result.returncode, 0, (op, result.stderr, result.stdout))
        self.assertIn("status\t", result.stdout)
        return [line.split("\t") for line in result.stdout.splitlines()]

    def rows(self, query, args=()):
        with closing(sqlite3.connect(self.db.as_uri() + "?mode=ro", uri=True)) as db:
            return db.execute(query, args).fetchall()

    def game_row(self, game):
        rows = [r for r in self.invoke("load") if r[:2] == ["game", game]]
        self.assertEqual(len(rows), 1)
        return rows[0]

    def test_existing_database_migrates_idempotently(self):
        manual = self.root / "Artwork" / "phase-zero.image"
        manual.parent.mkdir()
        manual.write_bytes(png(144))
        original = (self.game, "Old title", str(self.rom), str(manual), "2025-01-02 03:04:05", 777, 1, TITLE)
        old_prefs = [("device", "fixed-test-id"), ("cloud", str(self.cloud)),
                     ("head-" + self.game, "previous-version"), ("review-" + self.game, "1")]
        with closing(sqlite3.connect(self.db)) as db:
            db.executescript(OLD_SCHEMA)
            db.execute("INSERT INTO games VALUES(?,?,?,?,?,?,?,?)", original)
            db.executemany("INSERT INTO prefs VALUES(?,?)", old_prefs)
            db.commit()
        for _ in range(2):
            visible = self.game_row(self.game)
            self.assertEqual(visible[2], "Old title")
            self.assertEqual(visible[4], str(manual))
            self.assertEqual(manual.read_bytes(), png(144))
            self.assertEqual(self.rows("SELECT * FROM games"), [original])
            self.assertEqual(self.rows("SELECT id,hero,logo FROM presentation"), [(self.game, "", "")])
            self.assertTrue(set(old_prefs).issubset(set(self.rows("SELECT k,v FROM prefs"))))
            self.assertEqual(self.rows("PRAGMA integrity_check"), [("ok",)])
            self.assertFalse(any(self.cloud.iterdir()))
            self.assertFalse(self.trace.exists())

    def test_matching_hash_cannot_redirect_across_systems(self):
        self.invoke("import", value=self.rom)
        other = self.rom.with_suffix(".gba")
        other.write_bytes(self.rom.read_bytes())
        self.invoke("import", value=other)
        self.assertEqual(self.rows("SELECT path,tid FROM games"), [(str(self.rom), TITLE)])
        self.assertFalse(self.trace.exists())

    def test_manual_metadata_and_art_survive_enrichment(self):
        self.invoke("import", value=self.rom)
        self.invoke("rename", self.game, "Gewählt · 'Handarbeit'")
        self.invoke("favorite", self.game)
        expected = {}
        for i, action in enumerate(("cover", "manualHero", "manualLogo"), start=1):
            image = self.base / (action + ".png")
            image.write_bytes(png(i))
            self.invoke(action, self.game, image)
            expected[action] = image.read_bytes()
            image.unlink()  # the provider must retain its independent managed copy
        cache = self.root / "Catalog" / TITLE
        cache.mkdir(parents=True, exist_ok=True)
        name = "b" * 32
        (cache / name).write_bytes(png(255))
        record = {"title": "Provider suggestion", "covers": [name], "heroes": [name],
                  "logos": [name], "year": "2026", "source": "isolated test"}
        (cache / "index.json").write_text(json.dumps(record))
        invalid = self.base / "Damaged.png"
        invalid.write_bytes(b"not an image")
        self.invoke("manualHero", self.game, invalid)
        self.invoke("rename", self.game, "invalid\ntitle")
        self.invoke("enrich")
        self.invoke("import", value=self.rom)
        variants = [r[1] for r in self.invoke("artwork", self.game) if r[0] == "variant"]
        self.assertCountEqual(variants, ["covers", "heroes", "logos"])
        loaded = self.game_row(self.game)
        self.assertEqual(loaded[2], "Gewählt · 'Handarbeit'")
        self.assertEqual(loaded[9], "1")
        for field, action in [(4, "cover"), (11, "manualHero"), (12, "manualLogo")]:
            path = Path(loaded[field])
            self.assertEqual(path.parent, self.root / "Artwork")
            self.assertEqual(path.read_bytes(), expected[action])
        self.assertEqual((cache / name).read_bytes(), png(255))
        for action in ("pickCover", "pickHero", "pickLogo"):
            self.invoke(action, self.game, cache / name)
        loaded = self.game_row(self.game)
        for field in [4, 11, 12]:
            self.assertEqual(Path(loaded[field]).read_bytes(), png(255))

    def test_variant_selection_survives_reload(self):
        self.invoke("import", value=self.rom)
        cache = self.root / "Catalog" / TITLE
        cache.mkdir(parents=True, exist_ok=True)
        record = {"title": "Offline metadata", "heroes": ["d" * 32], "screens": ["e" * 32]}
        for i, kind in enumerate(("heroes", "screens")):
            (cache / record[kind][0]).write_bytes(png(i))
        (cache / "index.json").write_text(json.dumps(record))
        for kind in ("heroes", "screens"):
            self.invoke("pickHero", self.game, cache / record[kind][0])
            rows = self.invoke("artwork", self.game)
            self.assertEqual([r[1] for r in rows if r[0] == "variant" and r[4] == "1"], [kind])
            rows = self.invoke("load")
            self.assertEqual(rows[0], ["clear", "1"])
            self.assertFalse(any(r[0] == "variant" for r in rows))

    def test_cloud_manifest_cannot_choose_a_program_or_change_profile(self):
        self.invoke("cloud", value=self.cloud)
        manifests = self.cloud / "Manifests"
        manifests.mkdir()
        record = {"schema": 1, "sha256": self.game, "title": "Shared game", "ext": "3ds",
                  "tid": "0004000000000001", "profile": "remote", "executable": str(self.runner),
                  "args": ["{rom}"], "path": str(self.runner)}
        manifest = manifests / (self.game + ".json")
        manifest.write_text(json.dumps(record))
        for i, changes in enumerate(({"ext": "app"}, {"tid": "app"}, {"title": "bad\nrow"})):
            key = str(i) * 64
            (manifests / (key + ".json")).write_text(json.dumps(dict(record, sha256=key, **changes)))
        self.invoke("discover")
        target = self.cloud / "Games" / self.game / "Game" / "cartridge.3ds"
        self.assertEqual(self.rows("SELECT id,path FROM games"), [(self.game, str(target))])
        self.assertFalse(self.rows("SELECT k FROM prefs WHERE k LIKE 'custom-%' OR k LIKE 'profile-%'"))
        self.assertFalse(self.trace.exists())
        self.invoke("newProfile", self.game, f"{self.runner}|{{rom}}")
        profile = self.game_row(self.game)[13]
        self.assertTrue(profile)
        self.invoke("discover")
        self.assertEqual(self.game_row(self.game)[13], profile)
        target.parent.mkdir(parents=True)
        target.write_bytes(cartridge())
        # Correct digest, wrong title ID in manifest. Never invoke the selected process.
        result = self.invoke("play", self.game)
        self.assertIn(["status", "Titel-ID stimmt nicht überein"], result)
        self.assertFalse(self.trace.exists())
        self.assertEqual(self.game_row(self.game)[6], "")

    def test_custom_3ds_obeys_quota_and_uses_offline_pin(self):
        data = cartridge() + bytes(1 << 20)
        self.rom.write_bytes(data)
        key = hashlib.sha256(data).hexdigest()
        self.invoke("import", value=self.rom)
        self.invoke("newProfile", key, f"{self.runner}|{{rom}}")
        self.invoke("limit", value="1")
        self.invoke("play", key)
        self.assertFalse(self.trace.exists())
        self.invoke("limit", value="0")
        self.invoke("pin", key)
        pinned = self.root / "Pinned" / (key + ".3ds")
        self.assertEqual(pinned.read_bytes(), data)
        self.rom.unlink()
        (self.root / "Cache" / "Games" / (key + ".3ds")).unlink()
        self.invoke("play", key)
        copy = Path(self.trace.read_text().strip())
        self.assertEqual(copy.read_bytes(), data)
        self.assertEqual(pinned.read_bytes(), data)
        self.assertNotEqual(copy, pinned)

    def test_profiles_are_scoped_and_execute_only_on_play(self):
        self.invoke("cloud", value=self.cloud)
        self.invoke("import", value=self.rom)
        self.invoke("newProfile", self.game, str(self.runner) + "|--missing-ROM")
        self.assertEqual(self.rows("SELECT k FROM prefs WHERE k LIKE 'custom-%'"), [])
        keys = []
        for option in ("first argument", "second argument"):
            spec = f"{self.runner}|{option}|{{rom}}|{{root}}"
            self.invoke("newProfile", self.game, spec)
            key, = self.rows("SELECT v FROM prefs WHERE k=?", ("profile-" + self.game,))
            keys.append(key[0])
        self.assertNotEqual(keys[0], keys[1])
        self.invoke("chooseProfile", self.game, keys[0])
        self.assertEqual(self.game_row(self.game)[13], keys[0])
        gba = self.base / "Another system.gba"
        gba.write_bytes(b"synthetic cartridge")
        other = hashlib.sha256(gba.read_bytes()).hexdigest()
        self.invoke("import", value=gba)
        self.invoke("chooseProfile", other, keys[0])
        self.assertEqual(self.game_row(other)[13], "")
        self.assertFalse(self.trace.exists())
        self.assertFalse(any(self.cloud.iterdir()))
        sora = self.root / "Sessions" / self.game / "Game.3ds"
        self.assertFalse(sora.exists())
        sora.parent.mkdir(exist_ok=True, parents=True)
        sora.write_bytes(b"owned by separate SORA profile")
        self.invoke("play", self.game)
        self.assertEqual(sora.read_bytes(), b"owned by separate SORA profile")
        arguments = self.trace.read_text().splitlines()
        session = Path(arguments[-1])
        self.assertEqual(session, self.root / "Sessions" / self.game / "Profiles" / keys[0])
        self.assertEqual(arguments, ["first argument", str(session / "Game.3ds"), str(session)])
        self.assertEqual((session / "Game.3ds").read_bytes(), cartridge())
        self.assertEqual(self.rom.read_bytes(), cartridge())
        self.assertFalse(any(self.cloud.iterdir()))
        self.assertNotEqual(self.game_row(self.game)[6], "")
        self.invoke("chooseProfile", self.game, "")
        self.assertEqual(self.game_row(self.game)[13], "")

    def test_standalone_import_does_not_run_or_publish(self):
        bundle = self.base / "Example.app"
        executable = bundle / "Contents" / "MacOS" / "Example"
        executable.parent.mkdir(parents=True)
        (bundle / "Contents" / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleExecutable": "Example", "CFBundleIdentifier": "test.kairo.example",
            "CFBundlePackageType": "APPL"
        }))
        executable.write_bytes(self.runner.read_bytes())
        executable.chmod(0o700)
        key = hashlib.sha256(executable.read_bytes()).hexdigest()
        self.invoke("cloud", value=self.cloud)
        self.invoke("standalone", value=bundle)
        self.assertEqual(self.game_row(key)[3], "macOS")
        self.assertFalse(self.trace.exists())
        clone = self.base / "Similar.app"
        shutil.copytree(bundle, clone)
        self.invoke("standalone", value=clone)
        self.assertEqual(self.rows("SELECT path FROM games"), [(str(bundle),)])
        unsafe = self.base / "Invalid|name.app"
        shutil.copytree(bundle, unsafe)
        unsafe_exe = unsafe / "Contents" / "MacOS" / "Example"
        unsafe_exe.write_bytes(self.runner.read_bytes() + b"# different app\n")
        self.invoke("standalone", value=unsafe)
        self.assertEqual(self.rows("SELECT path FROM games"), [(str(bundle),)])
        executable.write_text(executable.read_text() + "\n# changed since import\n")
        self.invoke("play", key)
        self.assertFalse(self.trace.exists())
        self.assertFalse(any(self.cloud.iterdir()))
        self.assertEqual(self.game_row(key)[6], "")


if __name__ == "__main__":
    unittest.main(verbosity=2)
