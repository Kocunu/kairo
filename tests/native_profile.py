"""Offline profile isolation and launch regressions. All data and apps are fixtures."""
import os
from pathlib import Path
import plistlib
import unittest
from unittest.mock import patch

import integration

# The child verifies that a backup already existed at the moment of launch.
CHILD = '''#!/usr/bin/env python3
from pathlib import Path
import fcntl, hashlib, os, plistlib, sys
root = Path(os.environ["KAIRO_TEST_ROOT"]).resolve()
assert root.parent.name.startswith("Kairo-integration-")
_, first, rom, second, base = sys.argv
assert first == "--kairo-rom" and second == "--kairo-root"
base = Path(base).resolve()
rom = Path(rom).resolve()
assert root.parent in rom.parents
game = hashlib.sha256(rom.read_bytes()).hexdigest()
native = Path(sys.argv[0]).name == "Live"
assert base == (root/"SORA" if native else root/"Sessions"/game)
lock = (base/".sora-session.lock").open("a")
fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
save = base / DATA / "00000001/slot.bin"
(root/"shader").write_text(os.environ.get("KAIRO_FRESH_SHADERS", "unset"))
if native:
    assert os.environ["KAIRO_NATIVE_PROFILE"] == "1"
    assert "KAIRO_TEXTURES" not in os.environ
    assert Path(os.environ["CFFIXED_USER_HOME"]).resolve() == root
    prefs = Path(os.environ["KAIRO_SORA_PREFS"]).resolve()
    assert prefs == root/"SORA.plist"
    key = plistlib.loads(prefs.read_bytes())["fuji.controls.keyboard.button_a"]
    before = save.read_bytes()
    assert any(before in x.read_bytes() for x in (root/"NativeBackups"/game).glob("*/data.sav"))
    (root/"received").write_text(str(key))
    if (root/"no-engine").exists():
        sys.exit(0)
else:
    assert "KAIRO_NATIVE_PROFILE" not in os.environ and "KAIRO_SORA_PREFS" not in os.environ
    assert save.read_bytes() == b"isolated"
print("KAIRO_STARTED", flush=True)
save.write_bytes(b"native-" + str(key).encode() if native else b"separate")
'''


class Profile(unittest.TestCase):
    def setUp(self):
        self.w = w = integration.Worker()
        self.addCleanup(w.doCleanups)
        w.setUp()
        self.sora = w.a/"SORA"
        self.slot = self.sora/integration.DATA/"00000001/slot.bin"
        self.slot.parent.mkdir(parents=True)
        self.slot.write_bytes(b"original")
        self.prefs = w.a/"SORA.plist"
        self.change(38, False)
        self.bundle("SORA", "com.kocunu.sora")
        self.adapter = self.bundle("Live", "com.kocunu.sora.kairo.native")
        isolated = self.bundle("Separate", "com.kocunu.sora.kairo")
        env = {k:v for k,v in os.environ.items() if not k.startswith("KAIRO_")}
        env["KAIRO_SORA_ADAPTER"] = str(self.adapter)
        scope = patch.dict(os.environ, env, clear=True)
        scope.start()
        self.addCleanup(scope.stop)
        self.run_worker("emulator", "", isolated)
        self.run_worker("import", "", w.rom)
        self.run_worker("cloud", "", w.shared)

    def bundle(self, name, identifier, version="16", protocol=1):
        # NSBundle standardizes the system temporary path before checking it.
        folder = Path(str(self.w.a).replace("/private/var/", "/var/", 1))/f"{name}.app/Contents"
        exe = folder/"MacOS"/name
        exe.parent.mkdir(parents=True, exist_ok=True)
        exe.write_text(CHILD.replace(" / DATA /", f" / {str(integration.DATA)!r} /"))
        exe.chmod(0o700)
        (folder/"Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": identifier, "CFBundleShortVersionString": "0.5.2",
            "CFBundleVersion": version, "CFBundleExecutable": name,
            "CFBundlePackageType": "APPL", "KairoProfileProtocol": protocol,
        }))
        return exe

    def change(self, key, textures):
        self.prefs.write_bytes(plistlib.dumps({
            "fuji.controls.keyboard.button_a": key,
            "fuji.pergame." + integration.TITLE.upper(): {"useCustomTextures": textures},
        }))

    def run_worker(self, op, game=None, value=""):
        w = self.w
        return w.worker(w.a, op, w.game if game is None else game, value)

    def mode(self):
        return next(line.split("\t")[15] for line in self.run_worker("load").splitlines()
                    if line.startswith("game\t"))

    def test_native_reads_changes_and_retains_backups(self):
        w = self.w
        self.assertEqual(self.mode(), "native")
        for key in (38, 42):
            self.change(key, key == 42)
            previous = self.prefs.read_bytes()
            result = self.run_worker("play")
            self.assertIn("SORA beendet", result)
            self.assertEqual((w.a/"received").read_text(), str(key))
            self.assertEqual(self.prefs.read_bytes(), previous)
            self.assertEqual(self.slot.read_bytes(), f"native-{key}".encode())
        backups = list((w.a/"NativeBackups"/w.game).glob("*/data.sav"))
        for payload in (b"original", b"native-38", b"native-42"):
            self.assertTrue(any(payload in path.read_bytes() for path in backups))
        self.assertFalse(any(w.shared.rglob("*.sav")))
        self.assertFalse((w.a/"Sessions"/w.game/integration.DATA).exists())
        self.run_worker("restore", value="nonexistent")
        self.assertEqual(self.slot.read_bytes(), b"native-42")

    def test_fresh_shaders_apply_only_once(self):
        flag = self.w.a/"shader"
        with patch.dict(os.environ, {"KAIRO_FRESH_SHADERS": "1"}):
            self.assertIn("SORA beendet", self.run_worker("playFresh"))
            self.assertEqual(flag.read_text(), "1")
            self.assertIn("SORA beendet", self.run_worker("play"))
            self.assertEqual(flag.read_text(), "unset")

    def test_global_and_per_game_choice(self):
        w = self.w
        self.run_worker("origin", "", "isolated")
        self.assertEqual(self.mode(), "isolated")
        self.run_worker("chooseProfile", value="native")
        self.assertEqual(self.mode(), "native")
        self.run_worker("origin", "", "native")
        self.run_worker("chooseProfile", value="isolated")
        self.assertEqual(self.mode(), "isolated")
        w.write_save(w.a, b"isolated")
        self.run_worker("play")
        w.verify_save(w.a, b"separate")
        self.assertEqual(self.slot.read_bytes(), b"original")
        self.assertFalse((w.a/"received").exists())

    def test_missing_handshake_blocks_automatic_retry(self):
        flag = self.w.a/"no-engine"
        flag.touch()
        self.assertIn("nicht bestätigt", self.run_worker("play"))
        flag.unlink()
        self.assertIn("unterbrochen", self.run_worker("play"))
        self.assertEqual(self.slot.read_bytes(), b"original")

    def test_invalid_installation_or_adapter_cannot_launch(self):
        self.bundle("SORA", "com.kocunu.sora", version="17")
        self.assertIn("Version", self.run_worker("play"))
        self.bundle("SORA", "com.kocunu.sora")
        self.bundle("Live", "com.kocunu.sora.kairo.native", protocol=0)
        self.assertIn("Startadapter", self.run_worker("play"))
        self.assertFalse((self.w.a/"received").exists())
        self.assertEqual(self.slot.read_bytes(), b"original")


if __name__ == "__main__":
    unittest.main(verbosity=2)
