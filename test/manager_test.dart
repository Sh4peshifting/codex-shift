import 'dart:io';

import 'package:codex_shift/features/accounts/manager.dart';
import 'package:codex_shift/features/vault/envelope.dart';
import 'package:codex_shift/features/vault/vault.dart';
import 'package:codex_shift/platform/codex_home.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  test(
    'Explicit import, identity checks, sync and locked restart',
    () async {
      final root = await Directory.systemTemp.createTemp('shift-accounts');
      final data = Directory('${root.path}/private');
      final home = await Directory('${root.path}/client').create();
      final client = CodexHome(home, stopped: () async {});
      final vault = Vault(data, MemoryKeys());
      final m = Manager(vault, makeHome: (_) => client);
      addTearDown(() async {
        m.dispose();
        await root.delete(recursive: true);
      });
      await File(
        '${home.path}/config.toml',
      ).writeAsString('cli_auth_credentials_store="file"');
      await client.auth.writeAsString(synthetic('a'));
      final source = await File(
        '${root.path}/input',
      ).writeAsString(synthetic('b'));
      await m.initialize();
      expect(m.opened, isFalse);
      expect(await m.configure(StorageMode.system), isTrue);
      expect(await m.bind(home.path), isTrue);
      expect(await m.saveCurrent('A'), isTrue);
      final first = m.rows.single;
      expect(first.active, isTrue);
      expect(await m.importFile(source.path, 'B'), isTrue);
      final second = m.rows.last;
      expect(await m.importFile(source.path, 'duplicate'), isFalse);
      expect(await m.importFile(source.path, 'A', expected: first.id), isFalse);
      expect(await m.remove(first.id), isFalse);
      expect(await m.rename(second.id, 'Studio'), isTrue);
      await client.auth.writeAsString(synthetic('a', generation: 3));
      for (var i = 0; i < 60 && m.rows.first.source != 'Codex 同步'; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(m.rows.first.source, 'Codex 同步');
      final refresh = m.sync(quiet: true);
      await m.lock();
      await refresh;
      expect(m.opened, isFalse);
      expect(m.rows, isEmpty);
      expect(await m.unlock(), isTrue);
      expect(await m.activate(second.id), isTrue);
      expect(m.rows.first.name, 'Studio');
      expect(await m.activate(first.id), isTrue);
      expect(
        await client.auth.readAsString() == synthetic('a', generation: 3),
        isTrue,
      );
      expect(await m.remove(second.id), isTrue);
      expect(await source.readAsString() == synthetic('b'), isTrue);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
