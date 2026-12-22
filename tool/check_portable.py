"""Run the actual single file from outside its folder, in isolation."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor

source = next(Path('dist').glob('CodexShift*'))
with tempfile.TemporaryDirectory() as temp:
    root = Path(temp).resolve()
    folder = root / '便携 测试'
    folder.mkdir()
    binary = folder / source.name
    shutil.copy2(source, binary)

    def check(custom):
        expected = root / '指定 目录' if custom else folder / 'codex-shift-data'
        args = ['--data-dir', str(expected)] if custom else []
        env = dict(os.environ, CODEX_HOME=str(root / 'fake-home'),
                   CODEX_SHIFT_TEST_DIR=str(expected), LIBGL_ALWAYS_SOFTWARE='1')
        result = subprocess.run([str(binary), '--check-launch', *args], cwd=root,
                                env=env, timeout=90)
        if result.returncode != 23:
            raise RuntimeError(f'First frame check failed ({result.returncode})')

    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(check, [False, True]))
    assert list(folder.iterdir()) == [binary]
