"""Create and re-extract a development archive on the target host."""
import hashlib
from pathlib import Path
import platform
import subprocess
import sys
import tempfile
import zipfile

host = platform.system()
source, binary = {
    'Windows': ('build/windows/x64/runner/Debug', 'goodgood_chat.exe'),
    'Linux': ('build/linux/x64/debug/bundle', 'goodgood_chat'),
    'Darwin': ('build/macos/Build/Products/Debug/goodgood_chat.app',
               'Contents/MacOS/goodgood_chat'),
}[host]
root = Path(source).resolve()
output = Path(sys.argv[1]).resolve()
output.mkdir(parents=True, exist_ok=True)
if root in output.parents or output == root:
    raise ValueError('use a separate output directory')
revision = subprocess.check_output(['git', 'rev-parse', '--short', 'HEAD'], text=True).strip()
archive = output / f'goodgood-{revision}-{host}-debug-unreleased.zip'
if not (root / binary).is_file():
    raise FileNotFoundError(binary)
for file in root.rglob('*'):
    if not file.resolve().is_relative_to(root) or file.suffix.lower() in {
        '.pem', '.key', '.db', '.sqlite', '.env', '.p12', '.mobileprovision'
    } or file.name == '.env':
        raise ValueError('unexpected file in bundle')

def digest(path):
    with path.open('rb') as stream:
        sha = hashlib.sha256()
        for block in iter(lambda: stream.read(1048576), b''):
            sha.update(block)
        return sha.hexdigest()

def manifest(folder):
    return {p.relative_to(folder): digest(p) for p in folder.rglob('*') if p.is_file()}

with tempfile.TemporaryDirectory() as temp:
    restored = Path(temp)
    if host == 'Darwin':
        subprocess.run(['ditto', '-c', '-k', '--keepParent', root, archive], check=True)
        subprocess.run(['ditto', '-x', '-k', archive, restored], check=True)
        restored /= root.name
    elif host == 'Linux':
        archive = archive.with_suffix('.tar.gz')
        subprocess.run(['tar','-czf',archive,'-C',root,'.'],check=True)
        subprocess.run(['tar','-xzf',archive,'-C',restored],check=True)
        if not (restored / binary).stat().st_mode & 0o111:
            raise ValueError('executable bit lost')
    else:
        with zipfile.ZipFile(archive, 'w', zipfile.ZIP_DEFLATED) as z:
            for file in root.rglob('*'):
                if file.is_file():
                    z.write(file, file.relative_to(root))
        with zipfile.ZipFile(archive) as z:
            z.extractall(restored)
    if manifest(root) != manifest(restored):
        raise ValueError('package verification failed')
line = f'{digest(archive)}  {archive.name}'
archive.with_name(archive.name+'.sha256').write_text(line+'\n', encoding='ascii')
print('Verified development archive', archive.stat().st_size, 'bytes', line)
