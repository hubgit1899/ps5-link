#!/usr/bin/env python3
"""Package a verified local build and public source without platform metadata."""
import hashlib
import plistlib
from pathlib import Path
import subprocess
import zipfile

repo = Path(__file__).resolve().parent
app = repo / 'build' / 'PS5 Link.app'
if not app.is_dir():
    raise SystemExit('Run bash build.sh before packaging.')
subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True)
version = plistlib.loads((app / 'Contents/Info.plist').read_bytes())['CFBundleShortVersionString']
output = repo / 'dist'
output.mkdir(exist_ok=True)
archive = output / f'PS5-Link-{version}-Apple-Silicon.zip'
root = 'PS5 Link — Apple Silicon/'
source = sorted(p for p in repo.iterdir() if p.is_file() and
                (p.suffix in {'.swift', '.sh', '.py', '.md', '.html'} or
                 p.name in {'LICENSE', '.gitignore', '.gitattributes'}))
for folder in ('docs', '.github'):
    source += sorted(p for p in (repo / folder).rglob('*') if p.is_file())
with zipfile.ZipFile(archive, 'w', zipfile.ZIP_DEFLATED) as z:
    for p in sorted(app.rglob('*')):
        if p.is_file():
            z.write(p, root + 'PS5 Link.app/' + p.relative_to(app).as_posix())
    for p in source:
        z.write(p, root + 'Source/' + p.relative_to(repo).as_posix())
    for name in ('LICENSE', 'Setup Guide.html'):
        z.write(repo / name, root + name)
with zipfile.ZipFile(archive) as z:
    assert z.testzip() is None
    executable = z.getinfo(root + 'PS5 Link.app/Contents/MacOS/PS5Link')
    assert (executable.external_attr >> 16) & 0o111
checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
(output / (archive.name + '.sha256')).write_text(f'{checksum}  {archive.name}\n')
print(f'Packaged {archive.name} ({archive.stat().st_size:,} bytes)')
