#!/usr/bin/env python3
"""Check Godot output for errors and unexpected warnings."""
import argparse
import fnmatch
from pathlib import Path
import re

PATTERN = re.compile(r'SCRIPT ERROR|ERROR:|Parse Error|WARNING:|USER ERROR|USER WARNING|push_error|No multiplayer peer is assigned|Failed loading resource', re.I)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--logs', required=True, type=Path)
    parser.add_argument('--allowlist', type=Path, default=Path(__file__).with_name('godot_log_allowlist.txt'))
    parser.add_argument('--strict-allowlist', action='store_true')
    parser.add_argument('--allow-empty', action='store_true')
    args = parser.parse_args()
    bad = False
    entries = []
    try:
        for number, line in enumerate(args.allowlist.read_text().splitlines(), 1):
            if not line.strip() or line.lstrip().startswith('#'):
                continue
            parts = [p.strip() for p in line.split('|', 2)]
            if len(parts) != 3 or not all(parts):
                print(f'{args.allowlist}:{number}: invalid entry; glob, regex and reason required')
                bad = True
                continue
            try:
                entries.append((parts[0], re.compile(parts[1], re.I), number, False))
            except re.error as exc:
                print(f'{args.allowlist}:{number}: invalid regex: {exc}')
                bad = True
    except OSError as exc:
        print(f'{args.allowlist}: {exc}')
        bad = True
    logs = sorted(args.logs.glob('*.log')) if args.logs.is_dir() else []
    if not logs and not args.allow_empty:
        print(f'{args.logs}: no logs found')
        bad = True
    for log in logs:
        try:
            lines = log.read_text(errors='replace').splitlines()
        except OSError as exc:
            print(f'{log}: {exc}')
            bad = True
            continue
        for number, line in enumerate(lines, 1):
            if not PATTERN.search(line):
                continue
            matched = False
            for i, (glob, regex, entry_number, used) in enumerate(entries):
                if fnmatch.fnmatchcase(log.name, glob) and regex.search(line):
                    entries[i] = (glob, regex, entry_number, True)
                    matched = True
            if not matched:
                print(f'{log}:{number}: {line.strip()}')
                bad = True
    for _, _, number, used in entries:
        if not used:
            print(f'{args.allowlist}:{number}: unused allowlist entry')
            bad |= args.strict_allowlist
    return int(bad)

if __name__ == '__main__':
    raise SystemExit(main())
