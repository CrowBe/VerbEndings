#!/usr/bin/env python3
"""Reject source-art references from runtime resources."""
import argparse
from pathlib import Path
import re
import subprocess

def main():
    argparse.ArgumentParser(description=__doc__).parse_args()
    files = subprocess.check_output(['git', 'ls-files', '--cached', '--others', '--exclude-standard', '-z']).decode().split('\0')
    bad = False
    for name in files:
        path = Path(name)
        if not name or name.startswith(('docs/', 'wiki/', 'tools/', 'tests/fixtures/', 'assets/source/')) or path.suffix not in {'.tscn', '.tres', '.gd', '.cfg', '.import', '.gdshader', '.godot'} or not path.is_file():
            continue
        for n, line in enumerate(path.read_text(errors='replace').splitlines(), 1):
            if name == 'export_presets.cfg' and re.match(r'\s*exclude_filter\s*=', line):
                continue
            source = re.search(r'(?:res://)?assets/source(?:/|\b)', line)
            imported_art = path.suffix == '.import' and re.match(r'\s*(?:source_file|dest_files)\s*=', line) and re.search(r'(?:res://)?docs/art/', line)
            if source or imported_art:
                print(f'{name}:{n}: runtime reference to source art')
                bad = True
    return int(bad)

if __name__ == '__main__':
    raise SystemExit(main())
