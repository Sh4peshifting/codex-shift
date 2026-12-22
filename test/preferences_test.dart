import 'dart:io';

import 'package:codex_shift/features/accounts/manager.dart';
import 'package:codex_shift/features/settings/preferences.dart';
import 'package:codex_shift/features/vault/envelope.dart';
import 'package:codex_shift/features/vault/vault.dart';
import 'package:codex_shift/platform/private_files.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('shift-prefs');
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

  test('Missing pointer target never opens an empty vault', () async {
    final prefs = Preferences.fromArgs([], base: root);
    await prefs.pointer!.writeAsString('{"version":2}');
    await expectLater(prefs.prepare(), throwsA(unsafe));
    final override = Preferences.fromArgs([
      '--data-dir=${root.path}',
    ], base: root);
    await override.prepare();
    expect(override.directory!.path, root.absolute.path);
  });

  for (final mode in StorageMode.values) {
    test(
      'Move and reopen ${mode.name} without removing the original',
      () async {
        final prefs = Preferences.fromArgs([], base: root);
        await prefs.prepare();
        final original = prefs.directory!;
        prefs.update(mode: ThemeMode.dark);
        final keys = MemoryKeys();
        final manager = Manager(Vault(original, keys));
        addTearDown(manager.dispose);
        const password = 'fixture-password';
        expect(
          await manager.configure(mode, password: password, confirmed: true),
          isTrue,
        );
        final auth = await File(
          '${root.path}/fake',
        ).writeAsString(synthetic('a'));
        expect(await manager.importFile(auth.path, 'A'), isTrue);
        final parent = await Directory('${root.path}/new folder').create();
        if (mode == StorageMode.password) {
          expect(
            await manager.relocate(prefs, parent, password: 'wrong'),
            isFalse,
          );
          expect(await prefs.pointer!.exists(), isFalse);
        }
        expect(
          await manager.relocate(prefs, parent, password: password),
          isTrue,
        );
        manager.lock();
        final resumed = Preferences.fromArgs([], base: root);
        await resumed.prepare();
        expect(resumed.theme, ThemeMode.dark);
        expect(resumed.directory!.path, prefs.directory!.path);
        expect(resumed.directory!.path, isNot(original.path));
        for (final folder in [original, resumed.directory!]) {
          final copy = Vault(folder, keys);
          expect(await copy.inspect(), mode);
          final state = await copy.exclusive(() => copy.unlock(password, mode));
          expect(state['accounts'], hasLength(1));
        }
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }

  test('Settings survive restart and rapid changes are ordered', () async {
    final prefs = Preferences.fromArgs(['--data-dir', root.path]);
    await prefs.load();
    expect(prefs.keepInTray, isTrue);
    prefs.update(mode: ThemeMode.dark);
    prefs.update(tray: false);
    await prefs.pending;
    final restored = Preferences(root);
    await restored.load();
    expect(restored.theme, ThemeMode.dark);
    expect(restored.keepInTray, isFalse);
    expect(root.listSync(), hasLength(1));
  });

  test('Unknown settings versions are never overwritten', () async {
    final file = File('${root.path}/preferences.json');
    const original = '{"version":99}';
    await file.writeAsString(original);
    final prefs = Preferences(root);
    await prefs.load();
    prefs.update(tray: false);
    await prefs.pending;
    expect(prefs.temporary, isTrue);
    expect(await file.readAsString(), original);
  });
}
