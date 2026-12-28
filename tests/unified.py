"""Public offline end-to-end fixtures. No queries to real providers or bundles."""
import os
from pathlib import Path
import plistlib
import shutil
import sqlite3
import subprocess
import tempfile
import unittest
import native_profile
import integration

class Unified(unittest.TestCase):
    def setUp(self):
        # Cocoa can shorten /private/var/folders to /var/folders. Keep the
        # fixture under the canonical build root, like the native smoke tests.
        build=Path(__file__).resolve().parents[1]/"build"
        tmp=tempfile.TemporaryDirectory(prefix="Kairo-Test-unified-",dir=build)
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name).resolve()
        self.tid="0100000000000001"
        self.data=self.root/"Library/Application Support/REN Test"/self.tid/"save"
        self.app=self.root/"Applications/Fixture.app/Contents"
        self.binary=self.app/"MacOS/nxnative"
        for folder in ("MacOS","Resources/dm"):
            (self.app/folder).mkdir(parents=True)
        for name in ("nxnative","dmhost"):
            shutil.copy2(build/"test-nx",self.app/"MacOS"/name)
        (self.app/"Info.plist").write_bytes(plistlib.dumps({
            "CFBundleName":"REN – Test","CFBundleIdentifier":"org.example.synthetic",
            "CFBundleExecutable":"nxnative","CFBundlePackageType":"APPL",
            "CFBundleShortVersionString":"1.0","DMTitleID":self.tid,
            "DMModuleFiles":["test.bin"],"RENVersion":"0.1"}))
        for name in ("dm/test.bin","romfs.img"):
            (self.app/"Resources"/name).write_text("Fixture")
        self.data.mkdir(parents=True)
        self.slot=self.data/"game.dat"
        self.slot.write_bytes(b"progress")
        rows=[line.split("\t") for line in self.invoke("nxScan").splitlines() if line.startswith("nx\t")]
        self.assertEqual(len(rows),1,"Expected exactly one synthetic NXNative installation")
        self.key=rows[0][1]
        self.assertEqual(len(self.key),64)

    def invoke(self,op,key="",value=""):
        env={k:v for k,v in os.environ.items() if not k.startswith("KAIRO_")}
        env["KAIRO_TEST_ROOT"]=str(self.root)
        return subprocess.check_output([integration.APP,"--worker",op,key,value],env=env,text=True,timeout=45)

    def rows(self,stmt):
        db=sqlite3.connect(self.root/"library.sqlite")
        try:return db.execute(stmt).fetchall()
        finally:db.close()

    def test_preview_import_relaunch_and_history(self):
        self.assertFalse(self.rows("SELECT id FROM games"))
        self.assertIn("Importiert",self.invoke("nxImport",self.key))
        self.invoke("rename",self.key,"Local title")
        self.invoke("nxImport",self.key)
        self.assertEqual(self.rows("SELECT title FROM games"),[("Local title",)])
        self.assertIn("Sitzung beendet",self.invoke("play",self.key))
        self.assertEqual(self.rows("SELECT seconds FROM play_sessions"),[(23,)])
        old=self.invoke("vaultView",self.key).split("snapshot\t")[1].split("\t")[0]
        self.slot.write_bytes(b"changed")
        self.invoke("vault-backup",self.key)
        self.invoke("vault-restore",self.key,old)
        self.assertEqual(self.slot.read_bytes(),b"progress")
        self.assertIn("Sitzung beendet",self.invoke("play",self.key))
        self.assertEqual(self.rows("SELECT seconds FROM games"),[(46,)])
        self.assertFalse(self.rows("SELECT k FROM prefs WHERE k LIKE 'allow-%'"))

    def test_cancelled_launch_blocks_until_review(self):
        self.invoke("nxImport",self.key)
        (self.root/"cancel").touch()
        self.assertIn("nicht bestätigt",self.invoke("play",self.key))
        self.assertIn("unterbrochen",self.invoke("play",self.key))
        self.assertFalse(self.rows("SELECT * FROM play_sessions"))
        (self.root/"cancel").unlink()
        self.invoke("vault-backup",self.key)
        self.assertIn("Sitzung beendet",self.invoke("play",self.key))

    def test_replaced_application_never_runs(self):
        self.invoke("nxImport",self.key)
        self.binary.unlink()
        self.assertNotIn("Sitzung beendet",self.invoke("play",self.key))
        self.assertFalse(self.rows("SELECT * FROM play_sessions"))

class NativeScope(unittest.TestCase):
    def setUp(self):
        self.fixture=native_profile.Profile()
        self.addCleanup(self.fixture.doCleanups)
        self.fixture.setUp()

    def test_library_preview_and_accept(self):
        f=self.fixture
        folder=f.w.base/"Library exchange"
        folder.mkdir()
        f.run_worker("vaultFolder","",folder)
        f.run_worker("rename",value="Pilot")
        f.run_worker("sharePush",value="title")
        f.run_worker("rename",value="Local")
        preview=f.run_worker("sharePreview",value="title")
        self.assertIn("preview\ttitle\t",preview)
        self.assertIn("\tLocal\t",preview)
        f.run_worker("rename",value="Changed")
        self.assertIn("Vorschau erneuern",f.run_worker("shareAccept",value="title"))
        f.run_worker("sharePreview",value="title")
        self.assertIn("\tPilot\t",f.run_worker("shareAccept",value="title"))

    def test_opt_in_and_pause(self):
        f=self.fixture
        folder=f.w.base/"Shared vault"
        folder.mkdir()
        f.run_worker("vaultFolder","",folder)
        old=f.run_worker("vault-backup").split("snapshot\t")[1].split("\t")[0]
        self.assertFalse(list(folder.iterdir()))
        f.run_worker("vault-allow",value="1")
        f.run_worker("vault-sync")
        self.assertTrue(list(folder.rglob("*.json")))
        inventory=set(folder.rglob("*"))
        f.run_worker("pause","","1")
        f.slot.write_bytes(b"external edit")
        self.assertIn("Lokale Änderungen",f.run_worker("load",""))
        self.assertEqual(inventory,set(folder.rglob("*")))
        f.run_worker("vault-backup")
        self.assertEqual(inventory,set(folder.rglob("*")))
        f.slot.write_bytes(bytes(1024))
        self.assertIn("Leere",f.run_worker("vault-backup"))
        f.run_worker("vault-restore",value=old)
        self.assertEqual(f.slot.read_bytes(),b"original")
        f.run_worker("pause","","")
        f.run_worker("vault-sync")
        self.assertNotEqual(inventory,set(folder.rglob("*")))

if __name__=="__main__":
    unittest.main(verbosity=2)
