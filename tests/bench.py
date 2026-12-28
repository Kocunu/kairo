"""Opt-in local microbenchmarks using private temporary roots and synthetic records."""
import argparse
import os
from pathlib import Path
import shutil
import sqlite3
from statistics import median
import subprocess as sp
from tempfile import TemporaryDirectory
import time

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / 'build/Kairo.app/Contents/MacOS/Kairo'
SIZES = (100, 1000, 10000)


def worker(folder, expected):
    env = {k:v for k,v in os.environ.items() if not k.startswith('KAIRO_')}
    env['KAIRO_TEST_ROOT'] = str(folder)
    started = time.monotonic_ns()
    rows = sp.check_output([APP, '--worker', 'load', '', ''], env=env, timeout=60)
    duration = (time.monotonic_ns()-started)/1e6
    count = sum(line.startswith(b'game\t') for line in rows.splitlines())
    if count != expected:
        raise ValueError(f'worker returned {count} games instead of {expected}')
    return duration


def library(folder, present=False):
    worker(folder, 0)
    with sqlite3.connect(folder/'library.sqlite') as db:
        last = 0
        for n in SIZES:
            db.executemany('INSERT INTO games(id,title,path,cover,tid) VALUES(?,?,?,?,?)',
                           ((f'{i:064x}', f'Sample {i}', str(folder/f'{i}.3ds'), '', f'{i:016x}')
                            for i in range(last, n)))
            db.commit()
            if present:
                for i in range(last, n):
                    (folder/f'{i}.3ds').touch()
            worker(folder, n)
            times = [worker(folder, n) for _ in range(5)]
            print(f'worker {n} median {median(times):.2f} ms, range {min(times):.2f}-{max(times):.2f}')
            last = n


def local(folder):
    print('Synthetic empty local files • with storage inspection')
    library(folder, present=True)


def search(folder):
    for name in ('package.blood', 'package.lock'):
        shutil.copy(ROOT/name, folder)
    shutil.copytree(ROOT/'native', folder/'native')
    src = folder/'src'
    src.mkdir()
    for name in ('model.blood','management.blood','views.blood','ui.blood'):
        shutil.copy(ROOT/'src'/name, src)
    with (src/'ui.blood').open('a') as f:
        f.write((ROOT/'tests/search.blood').read_text())
    sp.run([ROOT/'.tools/blood/bin/blood', 'build', '--release', 'kairo.main', '-o', 'search'], cwd=folder, check=True)
    for result in sp.check_output([folder/'search'], cwd=folder, timeout=60).splitlines():
        count, ns, matches = map(int, result.split())
        print(f'search {count} mean {ns/50e6:.3f} ms ({matches} matches)')


def native(folder):
    sp.run(['clang','-O3','-fobjc-arc','-framework','AppKit','-framework','ImageIO','-framework','Security',
            *sorted((ROOT/'native').glob('*.m')), ROOT/'tests/perf.m','-o',folder/'perf'],check=True)
    runs = sp.check_output([folder/'perf'], timeout=60).splitlines()[1:]
    for name, samples in zip(('scan','sync','thumbnails'), zip(*(map(float,row.split()) for row in runs))):
        print(f'{name} median {median(samples):.3f} ms')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--only', choices=('library','local','search','native'))
    parser.add_argument('--app', type=Path, help='Worker executable for --only local or --only library')
    args = parser.parse_args()
    if args.app:
        if args.only not in ('local', 'library'):
            parser.error('--app requires --only local or --only library')
        APP = args.app.resolve(strict=True)
    for case in ((local,) if args.only=='local' else (library, search, native)):
        if not args.only or args.only == case.__name__:
            with TemporaryDirectory(prefix='Kairo-Test-') as tmp:
                case(Path(tmp))
