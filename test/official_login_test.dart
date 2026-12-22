import 'dart:async';
import 'dart:io';

import 'package:codex_shift/platform/official_login.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

class FakeChild implements Process {
  final status = Completer<int>();
  @override
  Future<int> get exitCode => status.future;
  @override
  Stream<List<int>> get stdout => const Stream.empty();
  @override
  Stream<List<int>> get stderr => const Stream.empty();
  @override
  final IOSink stdin = IOSink(StreamController<List<int>>.broadcast().sink);
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    status.complete(1);
    return true;
  }

  @override
  int get pid => 1;
}

void main() {
  test(
    'Official login receives a child-only private home and cleans up on success and cancellation',
    () async {
      final root = await Directory.systemTemp.createTemp('shift-cli');
      addTearDown(() => root.delete(recursive: true));
      final binary = await File('${root.path}/codex').create();
      final parentHome = Platform.environment['CODEX_HOME'];
      for (final abort in [false, true]) {
        final child = FakeChild();
        final started = Completer<void>();
        late Directory temp;
        final auth = OfficialLogin(
          launch: (program, args, dir, env) async {
            expect(program == binary.path, isTrue);
            expect(args.last, 'login');
            expect(env['CODEX_HOME'] == dir, isTrue);
            expect(env.containsKey('OPENAI_API_KEY'), isFalse);
            temp = Directory(dir);
            expect(temp.parent.path == root.path, isTrue);
            if (!abort) {
              await File('$dir/auth.json').writeAsString(synthetic('test'));
              child.status.complete(0);
            }
            started.complete();
            return child;
          },
        );
        final result = auth.run(root, binary.path);
        if (abort) {
          final assertion = expectLater(result, throwsA(cancelled));
          await started.future;
          auth.cancel();
          await assertion;
        } else {
          expect((await result).identity.$1, 'test');
        }
        expect(await temp.exists(), isFalse);
        expect(Platform.environment['CODEX_HOME'] == parentHome, isTrue);
      }
    },
  );
}
