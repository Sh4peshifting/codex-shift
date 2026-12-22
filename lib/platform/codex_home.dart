import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:toml/toml.dart';

import 'private_files.dart';

const noFileMode = Problem('请确认官方客户端明确使用 file 模式，未受组织策略限制');
const running = Problem('请先关闭 Codex、相关 CLI、扩展及后台服务，再重试');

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
    final name = process.toLowerCase();
    if (name == 'codex_shift.exe' ||
        name == 'codex_shift' ||
        name == 'codex shift') {
      continue;
    }
    if (RegExp(
      r'^codex($|[.\s_-])|^openai[.]codex|^app-server($|[.])',
    ).hasMatch(name)) {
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
    if (config == null) {
      throw noFileMode;
    }
    try {
      final map = TomlDocument.parse(config).toMap();
      if (map['cli_auth_credentials_store'] != 'file' ||
          map['forced_chatgpt_workspace_id'] != null ||
          map['forced_login_method'] != null ||
          map['chatgpt_base_url'] != null ||
          map['profile'] != null) {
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
