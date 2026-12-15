"""Inspect actual Git objects, including forced adds and partially staged files."""
import argparse
import re
import subprocess
from pathlib import Path

def git(*args):
    return subprocess.check_output(['git', *args], cwd=Path(__file__).resolve().parents[1])

ALLOWED = set("""
README.md AUDIT.md hooks/pre-commit Scripts/audit.py
.gitattributes
.gitignore
App/Application.swift
App/ControllerArt.swift
App/Controls.swift
App/Engine.h
App/EngineWorker.swift
App/GameSession.swift
App/Gamepad.swift
App/MatchFrame.swift
App/NearbyLink.swift
App/NearbyRoom.swift
App/Probe.swift
App/TouchControllerView.swift
Build.xcconfig
ControlTests/ControlTests.swift
Network.plist
OpenBF-LICENSE.txt
Scripts/AppIcon.json
Scripts/Badge.svg
Scripts/Opus-Licenses.txt
Scripts/THIRD_PARTY_LICENSES.txt
Scripts/bootstrap.sh
Scripts/build-engine.sh
Scripts/engine.sh
Scripts/environment.sh
Scripts/pack-music.py
Scripts/prepare.sh
Setup.command
UITests/PlayTests.swift
ios.patch
project.yml
""".split())

RULES = {
    'private path': r'/(?:Users|home|private/var/folders)/[^/\s]+/',
    'signing or device setting': r'(?im)^\s*(?:DEVELOPMENT_TEAM|PROVISIONING_PROFILE(?:_SPECIFIER)?|DEVICE_UDID)\s*[:=]\s*\S',
    'device identifier': r'(?i)\b[0-9a-f]{8}-[0-9a-f]{16}\b',
    'credential': r'-----BEGIN [A-Z ]*PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_\w{30,}|AKIA[A-Z0-9]{16}',
    'embedded data': r'[A-Za-z0-9+/]{256,}|data[:]image/|GIT binary patch\n|^version https://git-lfs.github.com/spec/',
}
def inspect(name, oid):
    if int(git('cat-file', '-s', oid)) > 900000:
        return 'oversized file'
    data = git('cat-file', 'blob', oid)
    try:
        content = data.decode('utf8')
    except UnicodeError:
        return 'binary file'
    if b'\0' in data or data.startswith((b'PK\x03\x04', b'MZ', b'OggS', b'RIFF', b'ucfb')):
        return 'binary or game data'
    for reason, pattern in RULES.items():
        if re.search(pattern, content, re.M):
            return reason
    if name == 'ios.patch':
        paths = re.findall(r'^diff --git a/(\S+) b/(\S+)$', content, re.M)
        if len(paths) != 43 or any(a != b or not re.fullmatch(
                r'engine/(?:Cargo.lock|Cargo.toml|crates/[\w/]+\.(?:rs|toml|wgsl))', a)
                for a, b in paths):
            return 'review engine patch paths'

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--history', action='store_true', help='also check reachable commits on all refs')
    args = parser.parse_args()
    trees = [git('write-tree').strip().decode()]
    if args.history:
        trees.extend(git('rev-list', '--all').decode().splitlines())
    seen = set()
    failed = False
    for tree in trees:
        for entry in git('ls-tree', '-rz', tree).split(b'\0'):
            if not entry:
                continue
            meta, path = entry.split(b'\t', 1)
            mode, kind, oid = meta.decode().split()
            name = path.decode(errors='replace')
            if (mode, name, oid) in seen:
                continue
            seen.add((mode, name, oid))
            if name not in ALLOWED or kind != 'blob' or mode not in ('100644', '100755'):
                reason = 'unexpected path or file type'
            else:
                reason = inspect(name, oid)
            if reason:
                print(f'Blocked {name!r} ({tree[:10]}): {reason}')
                failed = True
    if failed:
        raise SystemExit(1)
    print(f'Checked {len(seen)} distinct file versions across {len(trees)} snapshots.')

if __name__ == '__main__':
    main()
