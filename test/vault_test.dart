import 'dart:convert';
import 'dart:io';

import 'package:codex_shift/features/accounts/login.dart';
import 'package:codex_shift/features/vault/envelope.dart';
import 'package:codex_shift/features/vault/vault.dart';
import 'package:codex_shift/platform/private_files.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  const password = 'temporary-test-pass';
  late Directory root;
  late Vault vault;
  late MemoryKeys keys;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('shift-safe');
    keys = MemoryKeys();
    vault = Vault(root, keys);
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });

  test(
    'All six migrations preserve original files and require explicit plaintext consent',
    () async {
      await vault.exclusive(() async {
        await expectLater(
          vault.configure(StorageMode.plain),
          throwsA(isA<Problem>()),
        );
        expect(await vault.inspect(), isNull);
        await vault.configure(StorageMode.system);
        final book = Library.decode(await vault.read());
        book.add(Login.parse(synthetic('fixture-a')), 'A', 'test');
        await vault.save(book.encode());
        for (final mode in [
          StorageMode.password,
          StorageMode.plain,
          StorageMode.system,
          StorageMode.plain,
          StorageMode.password,
          StorageMode.system,
        ]) {
          final prior = vault.mode;
          await vault.configure(mode, password: password, confirmed: true);
          expect(await vault.previous(), prior);
          vault.lock();
          final reopened = await vault.unlock(password);
          expect(jsonEncode(reopened) == jsonEncode(book.encode()), isTrue);
          final raw = await File(
            '${vault.folder.path}/vault.json',
          ).readAsString();
          expect(raw.contains('synthetic-1'), mode == StorageMode.plain);
          expect(raw.contains(password), isFalse);
          await vault.discardPrevious();
        }
      });
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'Wrong password and missing system key never replace the protected library',
    () async {
      await vault.exclusive(() async {
        await vault.configure(StorageMode.password, password: password);
        vault.lock();
        await expectLater(vault.unlock('wrong'), throwsA(locked));
        await vault.unlock(password);
        await vault.configure(StorageMode.system);
        final snapshot = await vault.read();
        keys.entries.clear();
        await expectLater(vault.save(snapshot), throwsA(locked));
        expect(vault.mode, isNull);
        await expectLater(vault.unlock(), throwsA(locked));
        await expectLater(
          vault.configure(StorageMode.plain, confirmed: true),
          throwsA(locked),
        );
        expect(await vault.inspect(), StorageMode.system);
      });
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('Unknown header and damaged ciphertext are rejected', () async {
    final envelope = await Envelope.create(keys, StorageMode.system);
    final frame = jsonDecode(await envelope.encode({'a': 1})) as Json;
    frame['encrypted'] = 'corrupt';
    await expectLater(envelope.decode(frame), throwsA(locked));
    frame['header']['mode'] = 'plain';
    expect(() => Envelope.inspect(frame), throwsA(invalid));
    frame['header'].remove('mode');
    expect(() => Envelope.inspect(frame), throwsA(invalid));
  });

  test('Same person may use two workspaces, replacement must match both', () {
    final book = Library([], null, null);
    final a = Login.parse(synthetic('a', expiry: 1));
    expect(a.needsCheck, isTrue);
    final row = book.add(a, 'A', 'test');
    final b = Login.parse(synthetic('a', space: 'other'));
    expect(() => book.add(a, 'A2', 'test'), throwsA(isA<Problem>()));
    book.add(b, 'B', 'test');
    expect(() => row.replace(b, 'test'), throwsA(mismatch));
    for (final raw in [
      '{}',
      '{',
      '{"tokens":null}',
      synthetic('a').replaceAll('fixture-space', 'mismatch'),
    ]) {
      expect(() => Login.parse(raw), throwsA(badLogin));
    }
  });
}
