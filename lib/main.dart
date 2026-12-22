import 'dart:io';

import 'package:flutter/material.dart';

import 'app/shift_app.dart';
import 'features/accounts/manager.dart';
import 'features/accounts/workspace.dart';
import 'features/settings/preferences.dart';
import 'features/tray/desktop_tray.dart';
import 'features/vault/vault.dart';
import 'platform/codex_home.dart';
import 'platform/key_store.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = Preferences.fromArgs(args);
  final expected = Platform.environment['CODEX_SHIFT_TEST_DIR'];
  if (expected != null && Preferences.arguments(args).contains('--check-launch')) {
    runApp(ShiftApp(Workspace(), Preferences()));
    await WidgetsBinding.instance.endOfFrame;
    exit(settings.directory?.path == expected ? 23 : 24);
  }
  await settings.load();
  final root = settings.directory;
  if (root == null) {
    runApp(
      const MaterialApp(
        home: Scaffold(body: Center(child: Text('请为 --data-dir 指定有效目录'))),
      ),
    );
    return;
  }
  final manager = Manager(
    Vault(root, SystemKeys()),
    suggestedHome: defaultHome(Platform.environment, windows: Platform.isWindows),
  );
  await manager.initialize();
  await DesktopTray(manager, settings).start();
  runApp(ShiftApp(Workspace(), settings, manager: manager));
}
