"""Opt-in ENOSPC regression, using a bounded fresh HFS+ image on macOS only."""
from pathlib import Path
import errno
import os
import subprocess
import integration

def command(*args):
    subprocess.run(["hdiutil", *args], check=True)

def main():
    w=integration.Worker()
    w.setUp()
    try:
        w.worker(w.a,"import",value=w.rom)
        w.write_save(w.a,b"before")
        w.worker(w.a,"backup",w.game)
        archive, = (w.a/"Versions"/w.game).glob("*.sav")
        before=archive.read_bytes()
        modified=b"new" * (1<<20)
        w.write_save(w.a, modified)
        mount=w.a/"Versions/Pending"
        if mount.exists(): mount.rename(w.base/"InitialPending")
        mount.mkdir(exist_ok=True)
        assert not any(mount.iterdir())
        image=w.base/"Kairo-Test.dmg"
        command("create","-size","24m","-fs","HFS+","-volname","Kairo-Test",image)
        command("attach","-nobrowse","-mountpoint",mount,image)
        try:
            # Never fill a host volume or write more than the small image.
            if mount.stat().st_dev==w.base.stat().st_dev: raise RuntimeError("Not mounted")
            fs=os.statvfs(mount)
            if fs.f_blocks*fs.f_frsize>24*1024*1024: raise RuntimeError("Unexpected volume")
            quota=mount/"fixture"
            failed=False
            try:
                with quota.open("xb",buffering=0) as f:
                    for _ in range(25):
                        f.write(b"x" * (1<<20))
                    os.fsync(f.fileno())
            except OSError as err:
                if err.errno!=errno.ENOSPC: raise
                failed=True
            assert failed
            result=w.worker(w.a,"backup",w.game)
            assert "Sicherung" in result and "Lokal gespeichert\n" not in result.split("emulator")[0], result
            w.verify_save(w.a, modified)
            assert before==archive.read_bytes()
            assert len(list(archive.parent.glob("*.sav")))==1
            print("ENOSPC preserved working bytes and immutable history")
        finally:
            command("detach",mount)
        w.worker(w.a,"backup",w.game)
        assert len(w.history(w.a))==2
        print("Recovered on retry")
    finally:
        w.doCleanups()

if __name__=="__main__":
    main()
