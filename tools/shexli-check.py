#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Run shexli, the static analyzer extensions.gnome.org runs on uploads.

Usage: tools/shexli-check.py dist/<uuid>.shell-extension.zip   (or: make shexli)

shexli exits 0 whatever it finds; this fails on any finding not accepted below.
"""

import json
import subprocess
import sys
from pathlib import Path

# Rule id -> why the finding is expected for this extension.
ACCEPTED = {
    'EGO-A-005': 'copy-on-click clipboard use, declared in the metadata.json '
                 'description as the review guidelines require',
    # Drop once shexli accepts GNOME 51 as a stable release.
    'EGO-M-004': 'shexli 0.2.1 flags any shell-version above 50 as a future '
                 'release; GNOME 51 is stable',
}


def main():
    # shexli rejects relative paths.
    package = Path(sys.argv[1]).resolve()
    report = subprocess.run(['shexli', '--format', 'json', str(package)],
                            check=True, capture_output=True, text=True).stdout
    findings = json.loads(report)['findings']

    rejected = []
    for finding in findings:
        rule = finding['rule_id']
        if rule in ACCEPTED:
            print(f'shexli: accepted {rule}: {ACCEPTED[rule]}')
        else:
            rejected.append(finding)

    for finding in rejected:
        print(f"\n{finding['rule_id']} {finding['severity']}: {finding['message']}")
        for evidence in finding['evidence']:
            where = evidence['path'].removeprefix(f'{package}:')
            if evidence.get('line'):
                where += f":{evidence['line']}"
            snippet = (evidence.get('snippet') or '').strip().splitlines()
            print(f'  {where}' + (f': {snippet[0]}' if snippet else ''))
        print(f"  see {finding['source_url']}")

    if rejected:
        print(f'\nshexli: {len(rejected)} finding(s) to fix', file=sys.stderr)
        return 1
    print('shexli: OK')
    return 0


if __name__ == '__main__':
    sys.exit(main())
