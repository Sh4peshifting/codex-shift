import 'dart:convert';
import 'dart:io';

import 'package:codex_shift/features/accounts/manager.dart';
import 'package:codex_shift/features/vault/envelope.dart';
import 'package:codex_shift/features/vault/vault.dart';
import 'package:codex_shift/platform/codex_home.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  test('Watch usage across switches and restarts', () async {
    final root = await Directory.systemTemp.createTemp('shift-quota');
    final home = await Directory('${root.path}/client').create();
    final client = CodexHome(home, stopped: () async {});
    final manager = Manager(
      Vault(Directory('${root.path}/data'), MemoryKeys()),
      suggestedHome: home,
      makeHome: (_) => client,
    );
    addTearDown(() async {
      manager.dispose();
      await root.delete(recursive: true);
    });
    await client.auth.writeAsString(synthetic('a'));
    final sessions = await Directory(
      '${home.path}/sessions/2026/01',
    ).create(recursive: true);
    final file = File('${sessions.path}/thread.jsonl');
    final source = File('${root.path}/fixture');
    await source.writeAsString(synthetic('b'));
    await manager.initialize();
    expect(await manager.configure(StorageMode.system), isTrue);
    expect(manager.folder, isNotNull);
    expect(await manager.saveCurrent('A'), isTrue);
    expect(await manager.importFile(source.path, 'B'), isTrue);
    final a = manager.rows.first.id;
    final b = manager.rows.last.id;

    Future<void> append(String id, int percent) async {
      final line = jsonEncode({
        'timestamp': DateTime.now().toUtc().toIso8601String(),
        'type': 'event_msg',
        'payload': {
          'type': 'token_count',
          'rate_limits': {
            'primary': {'used_percent': percent},
          },
        },
      });
      await file.writeAsString('$line\n', mode: FileMode.append, flush: true);
      for (var i = 0; i < 150; i++) {
        final latest = manager.usage(id).firstOrNull;
        if (!manager.busy && latest?.percent == percent) {
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      fail('Quota did not update');
    }

    await append(a, 31);
    expect(await manager.activate(b), isTrue);
    await append(b, 72);
    expect(manager.usage(a).single.percent, 31);
    await manager.lock();
    expect(manager.usage(a), isEmpty);
    await file.delete();
    expect(await manager.unlock(), isTrue);
    expect(manager.usage(a).single.percent, 31);
    expect(manager.usage(b).single.percent, 72);
    expect(manager.rows.first.id, b);
  });
}
