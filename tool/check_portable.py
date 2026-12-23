"""Run the actual single file from outside its folder, in isolation."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor

def check_icon(exe):
    """Compare every icon image embedded in the delivered PE with the source."""
    import ctypes as ct
    import struct

    kernel = ct.WinDLL('kernel32', use_last_error=True)
    ptr = ct.c_void_p
    for name in ('LoadLibraryExW', 'FindResourceW', 'LoadResource', 'LockResource'):
        getattr(kernel, name).restype = ptr
    module = ptr(kernel.LoadLibraryExW(str(exe.resolve()), None, 2))
    assert module.value, 'Cannot open launcher resources'

    def resource(kind, index):
        info = ptr(kernel.FindResourceW(module, index, kind))
        assert info.value, 'Missing launcher icon'
        size = kernel.SizeofResource(module, info)
        data = ptr(kernel.LoadResource(module, info))
        assert data.value and size
        return ct.string_at(kernel.LockResource(data), size)

    try:
        group = resource(14, 1)
        original = Path('assets/shift.ico').read_bytes()
        assert group[:6] == original[:6]
        count = struct.unpack_from('<H', original, 4)[0]
        assert count > 0
        for i in range(count):
            index = struct.unpack_from('<H', group, 6 + 14 * i + 12)[0]
            size, offset = struct.unpack_from('<II', original, 6 + 16 * i + 8)
            assert resource(3, index) == original[offset:offset + size]
    finally:
        kernel.FreeLibrary(module)


source = next(Path('dist').glob('CodexShift*'))
if os.name == 'nt':
    check_icon(source)
with tempfile.TemporaryDirectory() as temp:
    root = Path(temp).resolve()
    folder = root / '便携 测试'
    folder.mkdir()
    binary = folder / source.name
    shutil.copy2(source, binary)

    env = dict(os.environ, CODEX_HOME=str(root / 'fake-home'),
               CODEX_SHIFT_TEST_DIR=str(folder / 'codex-shift-data'),
               LIBGL_ALWAYS_SOFTWARE='1')
    command = [str(binary), '--check-launch']
    with subprocess.Popen([*command, '--check-activation'], cwd=root,
                          stdout=subprocess.PIPE, env=env) as first:
        with ThreadPoolExecutor(max_workers=1) as pool:
            ready = pool.submit(first.stdout.readline).result(timeout=60)
        assert ready.strip() == b'launcher-ready'
        second = subprocess.run(command, cwd=root, env=env,
                                capture_output=True, timeout=30)
        assert second.returncode == 0 and b'launcher-ready' not in second.stdout
        status = first.wait(timeout=60)
        if status != 23:
            raise RuntimeError(f'Activation failed ({status})')
        print('The existing hidden window became visible again.')

    # After a complete exit a new instance must accept a different path.
    custom = str(root / '指定 目录')
    env['CODEX_SHIFT_TEST_DIR'] = custom
    restarted = subprocess.run([*command, '--data-dir', custom], cwd=root,
                               env=env, timeout=90)
    assert restarted.returncode == 23
    assert list(folder.iterdir()) == [binary]
