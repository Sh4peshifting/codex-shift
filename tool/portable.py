"""Assemble one native launcher using only the Flutter release tree."""
import hashlib
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import zipfile

platform = sys.platform
windows = platform == 'win32'
mac = platform == 'darwin'
bundle = Path({
    'linux': 'build/linux/x64/release/bundle',
    'win32': 'build/windows/x64/runner/Release',
    'darwin': 'build/macos/Build/Products/Release/Codex Shift.app',
}[platform])
assert bundle.is_dir()
stage = Path('build/portable')
stage.mkdir(exist_ok=True)
payload = stage / 'payload.zip'
(stage / 'go.mod').write_text('module codexshift/launcher\n\ngo 1.25\n')
for name in ('launcher.go', 'instance_windows.go', 'instance_unix.go'):
    shutil.copyfile(Path('tool') / name, stage / name)
dist = Path('dist')
dist.mkdir(exist_ok=True)
output = dist / ('CodexShift.exe' if windows else 'CodexShift')

with zipfile.ZipFile(payload, 'w', zipfile.ZIP_DEFLATED) as archive:
    for source in sorted(bundle.rglob('*')):
        name = source.relative_to(bundle.parent if mac else bundle).as_posix()
        if source.is_symlink():
            assert mac and source.resolve(strict=True).is_relative_to(bundle.resolve())
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = (stat.S_IFLNK | 0o777) << 16
            archive.writestr(info, os.readlink(source))
        elif source.is_file() and source.suffix.lower() != '.pdb':
            archive.write(source, name)
    if windows:
        vs = Path(os.environ['ProgramFiles']) / 'Microsoft Visual Studio/2022'
        runtime = sorted(vs.glob('*/VC/Redist/MSVC/*/x64/Microsoft.VC143.CRT'))[-1]
        for dll in runtime.glob('*.dll'):
            if dll.name not in archive.namelist():
                archive.write(dll, dll.name)

digest = hashlib.sha256(payload.read_bytes()).hexdigest()
flags = f'-s -w -X main.digest={digest}'
if windows:
    flags += ' -H=windowsgui'
    # The Go linker includes .syso files only when building the package.
    shutil.copyfile('assets/shift.ico', stage / 'shift.ico')
    (stage / 'icon.rc').write_text('1 ICON "shift.ico"\n')
    if shutil.which('windres'):
        subprocess.run(['windres', '-F', 'pe-x86-64', '-i', 'icon.rc',
                        '-O', 'coff', '-o', 'icon_windows_amd64.syso'],
                       cwd=stage, check=True)
    else:
        llvm = Path(os.environ['ProgramFiles']) / 'LLVM/bin'
        subprocess.run([llvm / 'llvm-rc.exe', '/fo', 'icon.res', 'icon.rc'],
                       cwd=stage, check=True)
        subprocess.run([llvm / 'llvm-cvtres.exe', '/machine:x64',
                        '/out:icon_windows_amd64.syso', 'icon.res'],
                       cwd=stage, check=True)
for arch in (['amd64', 'arm64'] if mac else ['amd64']):
    target = stage / arch if mac else output
    subprocess.run(['go', 'build', '-trimpath', '-ldflags', flags, '-o',
                    str(target.resolve()), '.'], cwd=stage, check=True,
                   env=dict(os.environ, GOARCH=arch, CGO_ENABLED='0'))
if mac:
    subprocess.run(['lipo', '-create', stage / 'amd64', stage / 'arm64',
                    '-output', output], check=True)
    subprocess.run(['codesign', '--force', '--sign', '-', output], check=True)
    for binary in [output, bundle / 'Contents/MacOS/Codex Shift']:
        subprocess.run(['lipo', binary, '-verify_arch', 'x86_64', 'arm64'], check=True)

checksum = hashlib.sha256(output.read_bytes()).hexdigest()
(dist / 'SHA256SUMS').write_bytes(f'{checksum}  {output.name}\n'.encode())
