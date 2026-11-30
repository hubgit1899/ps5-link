#!/usr/bin/env python3
"""Package a verified local build and public source without platform metadata."""
import hashlib
import plistlib
from pathlib import Path
import subprocess
import zipfile

repo = Path(__file__).resolve().parents[1]
app = repo / 'build' / 'PS5 Link.app'
if not app.is_dir():
    raise SystemExit('Run bash scripts/build.sh before packaging.')
subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True)
version = plistlib.loads((app / 'Contents/Info.plist').read_bytes())['CFBundleShortVersionString']
output = repo / 'dist'
output.mkdir(exist_ok=True)
archive = output / f'PS5-Link-{version}-Apple-Silicon.zip'
root = 'PS5 Link — Apple Silicon/'
root_files = ('.gitattributes', '.gitignore', 'CHANGELOG.md', 'CONTRIBUTING.md',
              'LICENSE', 'README.md', 'SECURITY.md')
source = [repo / name for name in root_files]
source_folders = {
    'Sources': {'.swift', '.sh'},
    'Tests': {'.swift', '.sh', '.py'},
    'scripts': {'.swift', '.sh', '.py'},
    'docs': {'.md'},
    '.github/workflows': {'.yml', '.yaml'},
}
for folder, extensions in source_folders.items():
    source.extend(sorted(p for p in (repo / folder).rglob('*')
                         if p.is_file() and p.suffix in extensions))
with zipfile.ZipFile(archive, 'w', zipfile.ZIP_DEFLATED) as z:
    for p in sorted(app.rglob('*')):
        if p.is_file():
            z.write(p, root + 'PS5 Link.app/' + p.relative_to(app).as_posix())
    for p in source:
        z.write(p, root + 'Source/' + p.relative_to(repo).as_posix())
    z.write(repo / 'LICENSE', root + 'LICENSE')
with zipfile.ZipFile(archive) as z:
    assert z.testzip() is None
    executable = z.getinfo(root + 'PS5 Link.app/Contents/MacOS/PS5Link')
    assert (executable.external_attr >> 16) & 0o111
checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
(output / (archive.name + '.sha256')).write_text(f'{checksum}  {archive.name}\n')
print(f'Packaged {archive.name} ({archive.stat().st_size:,} bytes)')
