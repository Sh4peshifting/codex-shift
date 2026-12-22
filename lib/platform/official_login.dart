import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../features/accounts/login.dart';
import 'private_files.dart';

const cancelled = Problem('已取消授权');
const loginFailed = Problem('官方授权未完成，请确认所选程序是 Codex CLI，稍后重试');

typedef LaunchLogin =
    Future<Process> Function(
      String executable,
      List<String> args,
      String directory,
      Map<String, String> env,
    );

class OfficialLogin {
  OfficialLogin({this.launch = _start});
  final LaunchLogin launch;

  static Future<Process> _start(
    String executable,
    List<String> args,
    String directory,
    Map<String, String> env,
  ) => Process.start(
    executable,
    args,
    workingDirectory: directory,
    environment: env,
    includeParentEnvironment: false,
  );

  final _cancelled = Completer<void>();

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  Future<Login> run(Directory vault, String executable) async {
    if (!p.isAbsolute(executable) ||
        ![
          'codex',
          'codex.exe',
        ].contains(p.basename(executable).toLowerCase()) ||
        !await File(executable).exists()) {
      throw loginFailed;
    }
    final folder = await privateTemp(vault.absolute);
    Process? child;
    bool exited = false;
    try {
      if (_cancelled.isCompleted) {
        throw cancelled;
      }
      final env = Map<String, String>.of(Platform.environment)
        ..removeWhere(
          (key, _) =>
              key.toUpperCase().startsWith('CODEX_') ||
              key.toUpperCase().startsWith('OPENAI_'),
        )
        ..['CODEX_HOME'] = folder.path;
      child = await launch(
        executable,
        ['-c', 'cli_auth_credentials_store="file"', 'login'],
        folder.path,
        env,
      );
      unawaited(child.stdout.drain<void>());
      unawaited(child.stderr.drain<void>());
      await child.stdin.close();
      final status =
          await Future.any<int>([
            child.exitCode,
            _cancelled.future.then<int>((_) => throw cancelled),
          ]).timeout(
            const Duration(minutes: 5),
            onTimeout: () => throw const Problem('授权超时，请重试'),
          );
      exited = true;
      if (status != 0) {
        throw loginFailed;
      }
      final raw = await readSmall(File(p.join(folder.path, 'auth.json')));
      if (raw == null) {
        throw loginFailed;
      }
      return Login.parse(raw);
    } finally {
      if (child != null && !exited) {
        child.kill();
        try {
          await child.exitCode.timeout(const Duration(seconds: 5));
        } on TimeoutException {
          child.kill(ProcessSignal.sigkill);
          await child.exitCode.timeout(const Duration(seconds: 5));
        }
      }
      await folder.delete(recursive: true);
    }
  }
}
