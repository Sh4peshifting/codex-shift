"""Validate this run's files and assign unambiguous public download names."""
import hashlib
from pathlib import Path
import re
import shutil
import sys

PLATFORMS = {
    'windows-x64': 'CodexShift.exe',
    'macos-universal': 'CodexShift',
    'linux-x64': 'CodexShift',
}


def assemble(root, tag):
    spec = (root / 'pubspec.yaml').read_text(encoding='utf-8')
    version = re.search(r'^version: (\d+\.\d+\.\d+)\+(\d+)$', spec, re.M)
    if not version or tag != 'v' + version[1]:
        raise ValueError('Release tag does not match pubspec.yaml')
    build = version[1] + '+' + version[2]
    out = root / 'release'
    out.mkdir()
    sums = []
    for platform, name in PLATFORMS.items():
        folder = root / 'incoming' / f'codex-shift-{build}-{platform}'
        if folder.is_symlink() or {f.name for f in folder.iterdir()} != {name, 'SHA256SUMS'}:
            raise ValueError('Unexpected artifact contents')
        source = folder / name
        manifest = folder / 'SHA256SUMS'
        if any(p.is_symlink() or not p.is_file() for p in (source, manifest)):
            raise ValueError('Expected regular files')
        digest = hashlib.sha256(source.read_bytes()).hexdigest()
        expected = f'{digest}  {name}\n'
        if not source.stat().st_size or manifest.read_text(encoding='ascii') != expected:
            raise ValueError(f'Invalid {platform} checksum')
        target = out / f'CodexShift-{tag}-{platform}{source.suffix}'
        shutil.copyfile(source, target)
        target.chmod(0o755)
        sums.append(f'{digest}  {target.name}\n')
    (out / 'SHA256SUMS').write_text(''.join(sums), encoding='ascii')
    notes = root / 'docs' / 'releases' / f'{tag}.md'
    if notes.is_file():
        body = notes.read_text(encoding='utf-8').strip()
    else:
        body = (f'Codex Shift {tag} 已发布。请下载对应平台的单文件，并使用 SHA256SUMS 校验。\n\n'
                '升级前请从托盘退出旧版，保留原有数据目录和目录指针。'
                'macOS 和 Linux 下载后可能需要授予可执行权限。')
    if not body:
        raise ValueError('Empty release notes')
    (root / 'release-notes.md').write_text(body + '\n', encoding='utf-8')


if __name__ == '__main__':
    assemble(Path.cwd(), sys.argv[1])
