#!/usr/bin/env python3
"""Run the repository's scripted verification checks."""
import argparse
from pathlib import Path
import subprocess
import sys

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--logs')
    parser.add_argument('--base', default='origin/main')
    args = parser.parse_args()
    checks = ['asset_boundary', 'lfs_pointers', 'asset_provenance']
    if args.logs:
        checks.append('godot_logs')
    failed = False
    for name in checks:
        command = [sys.executable, str(Path(__file__).with_name(name + '.py'))]
        if name == 'asset_provenance':
            command += ['--base', args.base]
        if name == 'godot_logs':
            command += ['--logs', args.logs, '--strict-allowlist']
        result = subprocess.run(command, capture_output=True, text=True)
        print(f'{name}: {"FAIL" if result.returncode else "PASS"}')
        if result.returncode:
            print((result.stdout + result.stderr).strip())
            failed = True
    print('Checks: ' + ('FAIL' if failed else 'PASS'))
    return int(failed)

if __name__ == '__main__':
    raise SystemExit(main())
