"""Shared by the verify-*-reading.py checks: decide which swiftslides binary to test."""
from datetime import datetime
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]


def resolve_cli(given):
    """Without --cli, build the current source so a stale binary cannot pass. With --cli, use it as is."""
    if given is None:
        build = subprocess.run(['swift', 'build', '-c', 'release', '--package-path', str(ROOT)], stdout=sys.stderr)
        if build.returncode != 0:
            print('swift build -c release failed; nothing was checked', file=sys.stderr)
            sys.exit(1)
        return ROOT / '.build/release/swiftslides'
    cli = given.resolve()
    if not cli.is_file():
        print(f'--cli not found: {cli}', file=sys.stderr)
        sys.exit(1)
    modified = datetime.fromtimestamp(cli.stat().st_mtime).astimezone().isoformat(timespec='seconds')
    print(f'Using the given CLI without building: {cli} (modified {modified})', file=sys.stderr)
    return cli
