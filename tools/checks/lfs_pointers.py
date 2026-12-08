#!/usr/bin/env python3
"""Check tracked LFS blobs and runtime working-tree files."""
import argparse
import fnmatch
from pathlib import Path
import subprocess

POINTER = b'version https://git-lfs.github.com/spec/v1\n'

def git(*args, input=None):
    return subprocess.run(['git', *args], input=input, stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True).stdout

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--exclude', action='append', default=None, help='working-tree exclusion glob (repeatable)')
    args = parser.parse_args()
    excludes = args.exclude if args.exclude is not None else ['docs/art/**', 'assets/source/**']
    try:
        git('lfs', 'version')
        paths = git('ls-files', '-z').split(b'\0')[:-1]
        head_paths = set(git('ls-tree', '-r', '--name-only', '-z', 'HEAD').split(b'\0'))
        symlinks = {line.split(b'\t', 1)[1] for line in git('ls-files', '-s', '-z').split(b'\0') if line.startswith(b'120000 ')}
        attrs = git('check-attr', '-z', '--stdin', 'filter', input=b'\0'.join(paths) + b'\0').split(b'\0')
        filtered = {attrs[i]: attrs[i+2] == b'lfs' for i in range(0, len(attrs)-1, 3)}
        lfs_paths = set(git('lfs', 'ls-files', '-n').splitlines())
        bad = False
        for raw in paths:
            if raw in symlinks or raw not in head_paths:
                continue
            name = raw.decode('utf-8', 'surrogateescape')
            blob = git('show', f'HEAD:{name}')
            pointer = blob.startswith(POINTER) and len(blob) < 1024
            if filtered[raw] != pointer:
                print(f'{name}: HEAD blob and LFS filter disagree')
                bad = True
            if (raw in lfs_paths or (filtered[raw] and pointer)) and not any(fnmatch.fnmatchcase(name, pattern) for pattern in excludes):
                try:
                    path = Path(name)
                    with path.open('rb') as stream:
                        prefix = stream.read(1024)
                    if not prefix or (prefix.startswith(POINTER) and path.stat().st_size < 1024):
                        print(f'{name}: runtime LFS file is empty or a pointer')
                        bad = True
                except OSError as exc:
                    print(f'{name}: {exc}')
                    bad = True
        return int(bad)
    except (OSError, subprocess.CalledProcessError) as exc:
        print(f'git or git-lfs failed: {exc}')
        return 1

if __name__ == '__main__':
    raise SystemExit(main())
