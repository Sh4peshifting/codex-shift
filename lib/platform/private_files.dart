import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

class Problem implements Exception {
  const Problem(this.message);
  final String message;
  @override
  String toString() => message;
}

String randomId() => base64Url.encode(randomBytes(18));

List<int> randomBytes(int count) {
  final random = Random.secure();
  return List.generate(count, (_) => random.nextInt(256));
}

const unsafe = Problem('路径、文件类型或访问权限不安全，已停止操作');
const changed = Problem('文件已被其他进程修改，请重新打开并核对');

Future<void> requireRegular(File file, {bool absent = false}) async {
  final type = await FileSystemEntity.type(file.path, followLinks: false);
  if (type != FileSystemEntityType.file &&
      !(absent && type == FileSystemEntityType.notFound)) {
    throw unsafe;
  }
}

Future<String?> readSmall(File file, {int limit = 1024 * 1024}) async {
  await requireRegular(file, absent: true);
  if (!await file.exists()) {
    return null;
  }
  final handle = await file.open();
  try {
    if (await handle.length() > limit) {
      throw unsafe;
    }
    final bytes = await handle.read(limit + 1);
    if (bytes.length > limit) {
      throw unsafe;
    }
    return utf8.decode(bytes);
  } finally {
    await handle.close();
  }
}

Future<String> canonical(Directory folder) async {
  final name = p.normalize(folder.absolute.path);
  if (await FileSystemEntity.isLink(name)) {
    throw unsafe;
  }
  var resolved = await folder.resolveSymbolicLinks();
  if (Platform.isWindows) {
    // Dart may expand a short TEMP name or return a Win32 extended path.
    if (resolved.startsWith(r'\\?\')) resolved = resolved.substring(4);
    if (!RegExp(r'^[A-Za-z]:\\').hasMatch(resolved)) {
      throw unsafe;
    }
    for (
      var part = folder.absolute;
      part.path != part.parent.path;
      part = part.parent
    ) {
      if (await FileSystemEntity.isLink(part.path)) {
        throw unsafe;
      }
    }
  }
  return resolved;
}

String get system32 => p.join(Platform.environment['SystemRoot']!, 'System32');

Future<void> protect(Directory dir) async {
  final absolute = await canonical(dir);
  if (Platform.isWindows) {
    // The path is data, never PowerShell source. Protect only Shift-owned directories.
    final result = await Process.run(
      p.join(system32, 'WindowsPowerShell', 'v1.0', 'powershell.exe'),
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'''
$ErrorActionPreference='Stop'
$d=Get-Item -LiteralPath $env:SHIFT_FOLDER -Force
if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { exit 1 }
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User
$acl=$d.GetAccessControl()
if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $sid.Value) { exit 1 }
$new=[Security.AccessControl.DirectorySecurity]::new()
$new.SetAccessRuleProtection($true,$false)
$new.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
$d.SetAccessControl($new)
''',
      ],
      environment: {'SHIFT_FOLDER': absolute},
    );
    if (result.exitCode != 0) {
      throw unsafe;
    }
  } else {
    final owner = await Process.run(
      '/usr/bin/stat',
      Platform.isMacOS ? ['-f', '%u', absolute] : ['-c', '%u', absolute],
    );
    final me = await Process.run('/usr/bin/id', ['-u']);
    if (owner.exitCode != 0 || me.exitCode != 0 || owner.stdout != me.stdout) {
      throw unsafe;
    }
    if ((await Process.run('/bin/chmod', ['700', absolute])).exitCode != 0) {
      throw unsafe;
    }
  }
}

Future<Directory> privateTemp(Directory parent) async {
  final dir = await parent.createTemp('.shift-');
  await protect(dir);
  return dir;
}

/// Compare immediately before rename, and verify the committed contents.
/// Staging beside the target keeps the rename on one volume.
Future<void> replaceFile(
  File target,
  String? expected,
  String? value, {
  bool protectedParent = false,
}) async {
  final stage = protectedParent
      ? await target.parent.createTemp('.stage-')
      : await privateTemp(target.parent);
  final file = File(p.join(stage.path, 'new'));
  try {
    if (value != null) {
      await file.create(exclusive: true);
      if (!Platform.isWindows &&
          (await Process.run('/bin/chmod', ['600', file.path])).exitCode != 0) {
        throw unsafe;
      }
      await file.writeAsString(value, flush: true);
      if (await file.readAsString() != value) {
        throw changed;
      }
    }
    if (await readSmall(target, limit: 32 << 20) != expected) {
      throw changed;
    }
    if (value == null) {
      if (expected != null) await target.delete();
    } else {
      await file.rename(target.path);
    }
    if (await readSmall(target, limit: 32 << 20) != value) {
      throw changed;
    }
  } finally {
    if (await file.exists()) await file.delete();
    await stage.delete();
  }
}

Future<T> withFileLock<T>(Directory dir, Future<T> Function() run) async {
  final lock = File(p.join(dir.path, '.codex-shift.lock'));
  await requireRegular(lock, absent: true);
  final handle = await lock.open(mode: FileMode.append);
  try {
    try {
      await handle.lock(FileLock.exclusive);
    } on FileSystemException {
      throw const Problem('其他程序正在操作同一目录，请稍后重试');
    }
    return await run();
  } finally {
    await handle.close();
  }
}
