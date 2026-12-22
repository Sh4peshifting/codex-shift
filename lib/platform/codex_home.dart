import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:toml/toml.dart';

import 'private_files.dart';

const noFileMode = Problem('请检查文件凭证模式与组织策略');
const running = Problem('请先关闭 Codex、相关 CLI、扩展及后台服务，再重试');

Directory? defaultHome(Map<String, String> env, {required bool windows}) {
  final override = env['CODEX_HOME'];
  if (override != null && override.trim().isNotEmpty) {
    return p.isAbsolute(override) ? Directory(override) : null;
  }
  final profile = env[windows ? 'USERPROFILE' : 'HOME'];
  if (profile == null || !p.isAbsolute(profile)) return null;
  return Directory(p.join(profile, '.codex'));
}

bool blocksSwitch(String process, {required bool windows}) {
  final name = process.toLowerCase();
  if (const {'codex_shift.exe', 'codex_shift', 'codex shift'}.contains(name)) {
    return false;
  }
  if (windows &&
      const {
        'codex-windows-sandbox-service.exe',
        'codex-windows-sandbox-setup.exe',
        'codex-windows-managed-deny-probe.exe',
        'codex-command-runner.exe',
      }.contains(name)) {
    return false;
  }
  if (!windows && name == 'codex-linux-sandbox') return false;
  return RegExp(
    r'^codex($|[.\s_-])|^openai[.]codex|^app-server($|[.])',
  ).hasMatch(name);
}

Future<void> ensureStopped() async {
  final win = Platform.isWindows;
  final result = await Process.run(
    win ? p.join(system32, 'tasklist.exe') : '/bin/ps',
    win ? ['/FO', 'CSV', '/NH'] : ['-A', '-o', 'comm='],
    stdoutEncoding: systemEncoding,
  );
  if (result.exitCode != 0 || result.stdout.toString().trim().isEmpty) {
    throw running;
  }
  final names = const LineSplitter().convert(result.stdout as String);
  for (final row in names) {
    final process = win
        ? row.split('","').first.replaceAll('"', '')
        : p.basename(row.trim());
    if (blocksSwitch(process, windows: win)) {
      throw running;
    }
  }
}

class CodexHome {
  CodexHome(this.dir, {this.stopped = ensureStopped});
  final Directory dir;
  final Future<void> Function() stopped;
  File get auth => File(p.join(dir.path, 'auth.json'));

  Future<void> verify(Directory data) async {
    final home = await canonical(dir);
    final vault = await canonical(data);
    if (p.equals(vault, home) ||
        p.isWithin(home, vault) ||
        p.isWithin(vault, home)) {
      throw unsafe;
    }
    final config = await readSmall(File(p.join(home, 'config.toml')));
    try {
      final map = config == null ? {} : TomlDocument.parse(config).toMap();
      bool restricted(Map settings) =>
          (settings['cli_auth_credentials_store'] ?? 'file') != 'file' ||
          settings['forced_chatgpt_workspace_id'] != null ||
          settings['forced_login_method'] != null ||
          settings['chatgpt_base_url'] != null;
      final profiles = map['profiles'] as Map?;
      if (restricted(map) ||
          (profiles != null &&
              profiles.values.any((v) => restricted(v as Map)))) {
        throw noFileMode;
      }
      for (final filename in ['managed_config.toml', 'requirements.toml']) {
        if (await File(p.join(home, filename)).exists()) {
          throw noFileMode;
        }
      }
    } catch (_) {
      throw noFileMode;
    }
    await requireRegular(auth, absent: true);
  }

  Future<String?> stable() async {
    final first = await readSmall(auth);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (await readSmall(auth) != first) {
      throw changed;
    }
    return first;
  }

  Future<void> install(Directory data, String? before, String? after) async {
    await verify(data);
    await stopped();
    await replaceFile(auth, before, after);
  }
}
