import hashlib
from pathlib import Path
import tempfile
import unittest

from release import assemble, PLATFORMS


class ReleaseTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / 'pubspec.yaml').write_text('version: 1.2.3+4\n')
        for platform, name in PLATFORMS.items():
            folder = self.root / 'incoming' / f'codex-shift-1.2.3+4-{platform}'
            folder.mkdir(parents=True)
            data = platform.encode()
            (folder / name).write_bytes(data)
            digest = hashlib.sha256(data).hexdigest()
            (folder / 'SHA256SUMS').write_text(f'{digest}  {name}\n')

    def test_publish_exactly_three_files_and_manifest(self):
        assemble(self.root, 'v1.2.3')
        out = self.root / 'release'
        self.assertEqual(len(list(out.iterdir())), 4)
        lines = (out / 'SHA256SUMS').read_text().splitlines()
        self.assertEqual(len(lines), 3)
        for line in lines:
            digest, name = line.split('  ')
            self.assertEqual(digest, hashlib.sha256((out / name).read_bytes()).hexdigest())
        self.assertIn('已发布', (self.root / 'release-notes.md').read_text(encoding='utf-8'))

    def test_wrong_tag(self):
        with self.assertRaises(ValueError):
            assemble(self.root, 'v9.9.9')

    def test_tampered_executable(self):
        next((self.root / 'incoming').glob('*/CodexShift.exe')).write_bytes(b'bad')
        with self.assertRaises(ValueError):
            assemble(self.root, 'v1.2.3')

    def test_unexpected_files(self):
        next((self.root / 'incoming').iterdir()).joinpath('extra').touch()
        with self.assertRaises(ValueError):
            assemble(self.root, 'v1.2.3')
