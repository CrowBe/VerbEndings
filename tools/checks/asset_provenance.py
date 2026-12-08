#!/usr/bin/env python3
"""Check provenance coverage and the shrink-only exceptions baseline."""
import argparse
from pathlib import Path
import re
import subprocess

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base', default='origin/main')
    args = parser.parse_args()
    resolved = subprocess.run(['git', 'rev-parse', '--verify', '--quiet', args.base + '^{commit}'], capture_output=True, text=True)
    if resolved.returncode:
        print(f'Cannot resolve base ref {args.base!r}; fetch the base branch and try again.')
        return 1
    tracked = subprocess.check_output(['git', 'ls-files', '-z']).decode().split('\0')
    docs = {Path(p): Path(p).read_text(errors='replace') for p in tracked if p.startswith('docs/art/') and p.endswith('/PROVENANCE.md') and Path(p).is_file()}
    all_text = '\n'.join(docs.values())
    assets = set()
    ignored = {'.import', '.gdignore', '.gitkeep', '.py', '.md', '.json'}
    for name in tracked:
        p = Path(name)
        if not name or p.suffix.lower() in ignored or p.name in {'.gdignore', '.gitkeep'}:
            continue
        if name.startswith(('assets/exports/', 'assets/animation/', 'assets/source/')) or name + '.import' in tracked:
            assets.add(name)
    uncovered = set()
    for name in assets:
        p = Path(name)
        text_covered = name in all_text or re.search(r'(?<![\w])' + re.escape(p.stem) + r'(?![\w])', all_text)
        mirror = None
        for prefix in ('assets/source/', 'assets/exports/'):
            if name.startswith(prefix):
                mirror = Path(name[len(prefix):]).parent
        directory_covered = False
        if mirror is not None:
            for parent in (mirror, *mirror.parents):
                if Path('docs/art') / parent / 'PROVENANCE.md' in docs:
                    directory_covered = True
                    break
        if not text_covered and not directory_covered:
            uncovered.add(name)
    baseline_file = Path(__file__).with_name('provenance_baseline.txt')
    try:
        baseline = {line.split('#', 1)[0].strip() for line in baseline_file.read_text().splitlines() if line.split('#', 1)[0].strip()}
    except OSError as exc:
        print(f'{baseline_file}: {exc}')
        return 1
    base_path = 'tools/checks/provenance_baseline.txt'
    tree = subprocess.run(['git', 'ls-tree', '--name-only', resolved.stdout.strip(), '--', base_path], capture_output=True, text=True)
    if tree.returncode:
        print('Cannot inspect provenance baseline in base ref.')
        return 1
    added = set()
    if tree.stdout.strip():
        base = subprocess.run(['git', 'show', resolved.stdout.strip() + ':' + base_path], capture_output=True, text=True)
        if base.returncode:
            print('Cannot read provenance baseline from base ref.')
            return 1
        base_baseline = {line.split('#', 1)[0].strip() for line in base.stdout.splitlines() if line.split('#', 1)[0].strip()}
        added = baseline - base_baseline
    for name in sorted(added):
        print(f'{name}: added provenance baseline entry')
    for name in sorted(uncovered - baseline):
        print(f'{name}: missing provenance')
    for name in sorted(baseline - uncovered):
        print(f'{name}: stale provenance baseline entry')
    return int(uncovered != baseline or bool(added))

if __name__ == '__main__':
    raise SystemExit(main())
