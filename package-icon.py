"""Package the rendered PNG sizes as standard PNG-backed ICNS entries."""
import struct
import sys
from pathlib import Path
source, target = map(Path, sys.argv[1:])
entries = [('icp4', '16x16'), ('icp5', '32x32'), ('icp6', '32x32@2x'),
           ('ic07', '128x128'), ('ic08', '256x256'), ('ic09', '512x512'),
           ('ic10', '512x512@2x'), ('ic11', '16x16@2x'),
           ('ic12', '32x32@2x'), ('ic13', '128x128@2x'), ('ic14', '256x256@2x')]
payload = b''
for tag, size in entries:
    png = (source / ('icon_' + size + '.png')).read_bytes()
    assert png.startswith(b'\x89PNG\r\n\x1a\n')
    payload += tag.encode('ascii') + struct.pack('>I', len(png) + 8) + png
target.write_bytes(b'icns' + struct.pack('>I', len(payload) + 8) + payload)
