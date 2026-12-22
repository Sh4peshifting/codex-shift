import 'dart:io';

import 'package:codex_shift/features/accounts/login.dart';
import 'package:codex_shift/features/switching/transaction.dart';
import 'package:codex_shift/features/vault/envelope.dart';
import 'package:codex_shift/features/vault/vault.dart';
import 'package:codex_shift/platform/codex_home.dart';
import 'package:codex_shift/platform/private_files.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  late Directory root, home;
  late Vault vault;
  late CodexHome client;
  late File history, config;
  late Library book;
  late String a, b;
  bool blocked = false;
  const settings = 'cli_auth_credentials_store = "file"';

  setUp(() async {
    root = await Directory.systemTemp.createTemp('shift-switch');
    home = await Directory('${root.path}/home').create();
    vault = Vault(Directory('${root.path}/data'), MemoryKeys());
    config = await File('${home.path}/config.toml').writeAsString(settings);
    history = await File(
      '${home.path}/history.jsonl',
    ).writeAsString('untouched');
    blocked = false;
    client = CodexHome(
      home,
      stopped: () async {
        if (blocked) throw running;
      },
    );
    await client.auth.writeAsString(synthetic('a'));
    book = Library([], home.path, null);
    a = book.add(Login.parse(synthetic('a')), 'A', 'test').id;
    b = book.add(Login.parse(synthetic('b')), 'B', 'test').id;
    await vault.exclusive(() async {
      await vault.configure(StorageMode.system);
      await vault.save(book.encode());
    });
  });
  tearDown(() async {
    expect(await history.readAsString(), 'untouched');
    expect(await config.readAsString(), settings);
    await root.delete(recursive: true);
  });

  Future<void> execute(
    Future<void> Function(Transaction tx) test, {
    Future<void> Function()? checkpoint,
  }) => vault.exclusive(
    () => inHome(vault.root, client, () async {
      book = Library.decode(await vault.read());
      await test(Transaction(vault, client, book, checkpoint: checkpoint));
    }),
  );

  test(
    'Accept default file storage but reject overrides and invalid TOML',
    () async {
      await config.delete();
      await client.verify(vault.root);
      await config.writeAsString('model = "fixture"');
      await client.verify(vault.root);
      for (final value in [
        '[profiles.work]\ncli_auth_credentials_store="keyring"',
        'broken = [',
      ]) {
        await config.writeAsString(value);
        await expectLater(client.verify(vault.root), throwsA(noFileMode));
      }
      await config.writeAsString(settings);
    },
  );

  test('Use explicit home before user profile', () {
    for (final windows in [true, false]) {
      final env = {windows ? 'USERPROFILE' : 'HOME': root.path};
      expect(defaultHome(env, windows: windows)!.parent.path, root.path);
      env['CODEX_HOME'] = home.path;
      expect(defaultHome(env, windows: windows)!.path, home.path);
    }
  });

  test('Distinguish persistent sandbox helpers from possible writers', () {
    expect(
      blocksSwitch('Codex-Windows-Sandbox-Service.exe', windows: true),
      isFalse,
    );
    expect(blocksSwitch('codex-linux-sandbox', windows: false), isFalse);
    expect(blocksSwitch('sandbox-exec', windows: false), isFalse);
    for (final writer in [
      'Codex.exe',
      'Codex Helper',
      'codex',
      'app-server',
      'codex-unknown',
    ]) {
      expect(blocksSwitch(writer, windows: true), isTrue);
    }
  });

  test(
    'Refresh then switch A to B and back, preserving latest version',
    () async {
      final latest = synthetic('a', generation: 2);
      await client.auth.writeAsString(latest);
      await execute((tx) => tx.activate(b));
      expect(await client.auth.readAsString() == synthetic('b'), isTrue);
      await execute((tx) => tx.undo());
      expect(await client.auth.readAsString() == latest, isTrue);
      expect(
        () => Transaction.synchronize(book, Login.parse(synthetic('a'))),
        throwsA(stale),
      );
    },
  );

  test(
    'Reject running writers, overlapping operations, and non-file backends',
    () async {
      blocked = true;
      await expectLater(execute((tx) => tx.activate(b)), throwsA(running));
      await vault.exclusive(() async {
        await expectLater(
          vault.exclusive(() async {}),
          throwsA(isA<Problem>()),
        );
      });
      await config.writeAsString('cli_auth_credentials_store = "auto"');
      await expectLater(client.verify(vault.root), throwsA(noFileMode));
      await config.writeAsString(settings);
      expect(await client.auth.readAsString() == synthetic('a'), isTrue);
    },
  );

  test('Failed commit restores previous login and clears journal', () async {
    await expectLater(
      execute(
        (tx) => tx.activate(b),
        checkpoint: () async => throw const Problem('injected'),
      ),
      throwsA(isA<Problem>()),
    );
    expect(await client.auth.readAsString() == synthetic('a'), isTrue);
    expect((await vault.read())['journal'], isNull);
  });

  test('Third party change survives recovery and later restart', () async {
    await expectLater(
      execute(
        (tx) => tx.activate(b),
        checkpoint: () async {
          await client.auth.writeAsString(synthetic('c'));
        },
      ),
      throwsA(externalWrite),
    );
    expect(await client.auth.readAsString() == synthetic('c'), isTrue);
    vault.lock();
    await vault.exclusive(() async {
      await vault.unlock();
    });
    await expectLater(execute((tx) => tx.recover()), throwsA(externalWrite));
    await client.auth.writeAsString(synthetic('b'));
    await execute((tx) => tx.recover());
    await execute((tx) => tx.recover());
    expect(await client.auth.readAsString() == synthetic('a'), isTrue);
  });

  test(
    'Desktop login can be cancelled, cannot rebind, and can restore original',
    () async {
      await execute((tx) => tx.startDesktop());
      expect(await client.auth.exists(), isFalse);
      await execute((tx) => tx.recover());
      await execute((tx) => tx.startDesktop());
      await client.auth.writeAsString(synthetic('c'));
      await expectLater(
        execute((tx) => tx.finishDesktop('A', a, keep: true)),
        throwsA(mismatch),
      );
      await execute((tx) => tx.finishDesktop('C', null, keep: false));
      expect(await client.auth.readAsString() == synthetic('a'), isTrue);
      expect(book.rows, hasLength(3));
      await client.auth.delete();
      await execute((tx) => tx.startDesktop());
      await execute((tx) => tx.recover());
      expect(await client.auth.exists(), isFalse);
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );
}
