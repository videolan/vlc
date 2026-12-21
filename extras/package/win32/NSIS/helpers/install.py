#!/usr/bin/env python3
# Generate the NSIS File instructions from the package, before installation.

import sys
from pathlib import Path, PureWindowsPath


def quote(path):
    name = str(PureWindowsPath(path))
    if any(c in name for c in '"\r\n*?'):
        raise ValueError(f'Invalid Windows file name: {name}')
    return name.replace('$', '$$')


def install(pattern, output, optional):
    folder = Path(pattern)
    if folder.is_dir():
        files = (p for p in folder.rglob('*')
                 if not p.name.lower().endswith(('.pdb', '.dll.a')))
    else:
        files = Path('.').glob(pattern)

    parent = Path('.')
    found = False
    for path in sorted(files):
        if not path.is_file():
            continue
        if path.parent != parent:
            parent = path.parent
            print(f'SetOutPath "$INSTDIR\\{quote(parent)}"', file=output)
        print(f'!insertmacro InstallFile "{quote(path)}"', file=output)
        found = True
    if not found and not optional:
        raise SystemExit(f'No files matching {pattern}')
    if parent != Path('.'):
        print('SetOutPath "$INSTDIR"', file=output)


if __name__ == '__main__':
    with open(sys.argv[2], 'w', encoding='utf-8') as output:
        install(sys.argv[1], output, sys.argv[3] == 'optional')
