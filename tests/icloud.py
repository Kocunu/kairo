"""Opt-in live iCloud test with synthetic data. Leaves uniquely named cloud evidence."""
from integration import Worker
from pathlib import Path
import time
import uuid

drive = Path.home() / "Library/Mobile Documents/com~apple~CloudDocs"
if not drive.is_dir():
    raise SystemExit("iCloud Drive unavailable")
test = Worker()
test.setUp()
try:
    share = drive / f"Kairo-Test-{uuid.uuid4()}"
    share.mkdir()
    print(share.name, flush=True)
    for device in [test.a, test.b]:
        test.worker(device, "import", value=test.rom)
        test.worker(device, "cloud", value=share)
    test.write_save(test.a, b"one")
    test.worker(test.a, "backup", test.game)
    first, = test.history(test.a)
    test.write_save(test.a, b"two")
    test.worker(test.a, "backup", test.game)
    for _ in range(45):
        result = test.worker(test.a, "history", test.game)
        status = next(line for line in result.splitlines() if line.startswith("status"))
        print(status, flush=True)
        if "Upload bestätigt" in status:
            break
        time.sleep(1)
    else:
        raise AssertionError("Upload not confirmed")
    test.assertEqual(len(test.history(test.b)), 2)
    test.worker(test.b, "restore", test.game, first)
    test.verify_save(test.b, b"one")
    print("Provider upload and local replica restore passed")
finally:
    test.doCleanups()
