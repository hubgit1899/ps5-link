#!/usr/bin/env python3
"""Run the real conflict-check function against actual plist fixtures, without networking."""
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile

source = (Path(sys.argv[1]) if len(sys.argv) > 1 else
          Path(__file__).resolve().parents[1] / 'Sources/SharingService/helper.sh')
match = re.search(r'^builtin_sharing\(\) \{\n.*?^\}', source.read_text(), re.M | re.S)
assert match, 'Sharing-state function not found'
cases = [('boolean off', False, '0'), ('integer off', 0, '0'),
         ('boolean on', True, '1'), ('integer on', 1, '1'),
         ('unknown value', 'unexpected', '1'), ('missing key', None, '0')]
with tempfile.TemporaryDirectory(prefix='ps5link-plist-') as tmp:
    fixture = Path(tmp) / 'sharing.plist'
    function = match.group().replace('/Library/Preferences/SystemConfiguration/com.apple.nat.plist', str(fixture))
    for name, value, expected in cases:
        fixture.write_bytes(plistlib.dumps({'NAT': {} if value is None else {'Enabled': value}}))
        result = subprocess.run(['/bin/bash', '-c', function + '\nbuiltin_sharing\n'], capture_output=True, text=True)
        assert result.returncode == 0 and result.stdout.strip() == expected, (name, result.stdout, result.stderr)
        print('PASS:', name)
    fixture.unlink()
    result = subprocess.run(['/bin/bash', '-c', function + '\nbuiltin_sharing\n'], capture_output=True, text=True)
    assert result.returncode == 0 and result.stdout.strip() == '0', result
    print('PASS: missing preferences file')
