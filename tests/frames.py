"""Measure real Kairo submissions or WindowServer launch/RSS in disposable roots.

By default, scroll a synthetic collection. --idle --library is opt-in. It
copies a local SQLite snapshot and cached artwork, never games or saves.
"""
import argparse
import math
import os
from pathlib import Path
import re
import shutil
import sqlite3
import statistics
import struct
import subprocess as sp
import tempfile
import time
import xml.etree.ElementTree as ET
import zlib

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "build/Kairo.app/Contents/MacOS/Kairo"


def png(i):
    """Deterministic 600x900 RGB test pattern. No game assets."""
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))
    a = bytes((40 + (17*i) % 161, 52 + (29*i) % 177, 115 + i % 112))
    b = bytes(component // 2 for component in a)
    block = (b"\x00" + a*300 + b*300) * 450
    block += (b"\x00" + b*300 + a*300) * 450
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 600, 900, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(block, 1)) + chunk(b"IEND", b""))


def setup(folder, args, env):
    path = folder / "library.sqlite"
    if args.library:
        src = args.library.expanduser().resolve()
        source = sqlite3.connect((src/"library.sqlite").as_uri()+"?mode=ro", uri=True)
        with sqlite3.connect(path) as db:
            source.backup(db)
            db.execute("DELETE FROM prefs")
            db.execute("UPDATE games SET path=?||id||'.3ds'", (str(folder) + "/",))
            count, = db.execute("SELECT COUNT(*) FROM games").fetchone()
        db.close()
        source.close()
        if (src/"Catalog").is_dir():
            shutil.copytree(src/"Catalog",folder/"Catalog",symlinks=True)
        return count
    sp.run([args.app, "--worker", "load", "", ""], env=env, check=True,
           stdout=sp.DEVNULL, timeout=30)
    covers = []
    for i in range(min(args.games, 128)):
        p = folder/f"test-{i}.png"
        p.write_bytes(png(i))
        covers.append(str(p))
    with sqlite3.connect(path) as db:
        db.executemany("INSERT INTO games(id,title,path,cover,tid) VALUES(?,?,?,?,?)",
                       ((f"{i:064x}", f"Fixture {i}", str(folder/f"{i}.3ds"),
                         covers[i % len(covers)], f"{i:016x}") for i in range(args.games)))
    db.close()
    return args.games


def report(samples, label="Submitted"):
    if len(samples) != 240:
        raise ValueError(f"Expected 240 timestamps, got {len(samples)}. Verify instrumentation.")
    intervals = [(b-a)/1e6 for a, b in zip(samples, samples[1:])]
    if min(intervals) <= 0:
        raise ValueError("Non-monotonic timestamps")
    ordered = sorted(intervals)
    def pct(q):
        return ordered[math.ceil(q*len(ordered))-1]
    print(f"{label} {len(samples)} frames • {1000/statistics.mean(intervals):.2f} FPS mean "
          f"• median {statistics.median(intervals):.3f} ms • P95 {pct(.95):.3f} ms "
          f"• P99 {pct(.99):.3f} ms • maximum {max(intervals):.3f} ms")
    for hz in (60, 120):
        slots = [dt * hz / 1000 for dt in intervals]
        late = sum(n > 1 for n in slots)
        missed = sum(max(0, math.floor(n+.5)-1) for n in slots)
        print(f"{hz} Hz target: {late}/{len(slots)} over budget, "
              f"{missed} estimated skipped slots. Display drops not measured.")


def trace_report(toc, tables):
    """Match displayed surface IDs and hitches to the launched PID only."""
    index = ET.parse(toc)
    target = index.find('.//process[@type="launched"][@name="Kairo"]')
    if target is None:
        raise ValueError("No launched Kairo target")
    name = f"Kairo ({target.attrib['pid']})"
    pattern = re.compile(re.escape(name) + r":Frame (\d+):")
    schemas = [t.get("schema") for t in index.iter("table")]
    data = ET.parse(tables)
    ids = {x.get("id"): x for x in data.iter() if x.get("id")}
    displayed, hitches = {}, []
    for node in data.findall("node"):
        i = int(re.search(r"table\[(\d+)\]", node.attrib["xpath"])[1])
        for row in node.findall("row"):
            fields = [ids[x.attrib["ref"]] if "ref" in x.attrib else x for x in row]
            start = int(fields[0].text)
            if schemas[i-1] == "displayed-surfaces-interval":
                for x in fields:
                    if x.tag == "narrative":
                        for frame in pattern.findall(x.get("fmt", "")):
                            displayed.setdefault(int(frame), start)
            elif schemas[i-1] == "hitches" and fields[2].get("fmt") == name:
                hitches.append((start, int(fields[1].text) / 1e6))
    if len(displayed) < 2:
        raise ValueError("No usable displayed-surface events in this Instruments version")
    missing = max(displayed) - min(displayed) + 1 - len(displayed)
    print(f"Displayed • {len(displayed)} distinct Kairo frames "
          f"{min(displayed)}–{max(displayed)} • {missing} internal ID gaps")
    print(f"Whole run • {len(hitches)} hitches • {sum(ms for _, ms in hitches):.2f} ms total")
    tail = sorted(displayed.values())[-240:]
    if len(tail) == 240 and not missing:
        print(f"Hitches in last 240 displays • {sum(tail[0] <= t <= tail[-1] for t, _ in hitches)}")
        report(tail, label="Displayed")


def trace(folder, app, env):
    # Instruments traces contain machine data. Keep them in the temporary root.
    document, toc, tables = [folder/p for p in ("scroll.trace", "toc.xml", "events.xml")]
    cmd = ["xcrun", "xctrace", "record", "--template", "Animation Hitches",
           "--output", document, "--time-limit", "15s"]
    for k,v in env.items():
        if k.startswith("KAIRO_"):
            cmd.extend(["--env", f"{k}={v}"])
    sp.run(cmd+["--launch", "--", app], check=True, timeout=180)
    export = ["xcrun", "xctrace", "export", "--input", document]
    sp.run(export+["--toc", "--output", toc], check=True, timeout=90)
    xpath = '/trace-toc/run[@number="1"]/data/table[@schema="displayed-surfaces-interval" or @schema="hitches"]'
    sp.run(export+["--xpath", xpath, "--output", tables], check=True, timeout=90)
    trace_report(toc, tables)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app",type=Path,default=APP)
    parser.add_argument("--games",type=int,choices=(100,1000,10000),default=100)
    parser.add_argument("--library",type=Path,help="Use a snapshot of this directory for idle tests only")
    parser.add_argument("--idle",action="store_true",help="Measure visible window, RSS and idle CPU")
    parser.add_argument("--trace", action="store_true", help="Use Xcode Animation Hitches (GUI session)")
    parser.add_argument("--viewport",default="1280x800")
    args = parser.parse_args()
    args.app = args.app.resolve(strict=True)
    if args.trace and args.idle:
        parser.error("--trace requires scrolling")
    if args.library and not args.idle:
        parser.error("--library is only valid for --idle")
    with tempfile.TemporaryDirectory(prefix="Kairo-Test-") as tmp:
        folder = Path(tmp).resolve()
        env = {k:v for k,v in os.environ.items() if not k.startswith("KAIRO_")}
        env.update(KAIRO_TEST_ROOT=str(folder), KAIRO_VIEWPORT=args.viewport)
        count = setup(folder, args, env)
        print(f"{count} games • {'snapshot' if args.library else 'synthetic'} • {args.viewport} requested",flush=True)
        if args.idle:
            probe = folder/"probe"
            sp.run(["clang","-Wall","-Wextra","-Werror","-fobjc-arc","-framework","AppKit",
                    ROOT/"tests/startup.m","-o",probe],check=True)
            env["KAIRO_BENCH_FIXTURE"] = str(folder)
            sp.run([probe,args.app],check=True,env=env,timeout=90)
            return
        path = folder/"times.txt"
        env.update(KAIRO_FRAMES=str(path), KAIRO_ROUTE="library")
        if args.trace:
            trace(folder, args.app, env)
            report([int(t) for t in path.read_text().splitlines()])
            return
        # Use wait4 on this PID so prior setup workers do not inflate peak RSS.
        with sp.Popen([args.app], env=env) as process:
            start = time.monotonic()
            while True:
                pid, status, usage = os.wait4(process.pid, os.WNOHANG)
                if pid:
                    process.returncode = os.waitstatus_to_exitcode(status)
                    if process.returncode:
                        raise sp.CalledProcessError(process.returncode, process.args)
                    break
                if time.monotonic() - start > 90:
                    process.kill()
                    raise sp.TimeoutExpired(process.args, 90)
                time.sleep(.025)
        seconds = time.monotonic() - start
        print(f"Whole run • peak RSS {usage.ru_maxrss / 1048576:.2f} MiB • "
              f"CPU {(usage.ru_utime+usage.ru_stime)*100/seconds:.2f}%")
        report([int(t) for t in path.read_text().splitlines()])


if __name__ == "__main__":
    main()
