import 'dart:io';

import 'package:codex_shift/features/settings/preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('shift-prefs');
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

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
