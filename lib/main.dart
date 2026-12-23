import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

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
  if (expected != null &&
      Preferences.arguments(args).contains('--check-launch')) {
    runApp(ShiftApp(Workspace(), Preferences()));
    await WidgetsBinding.instance.endOfFrame;
    if (settings.directory?.path != expected) exit(24);
    if (Preferences.arguments(args).contains('--check-activation')) {
      await windowManager.ensureInitialized();
      await windowManager.hide();
      if (!await waitForVisibility(false)) exit(25);
      final signal = await stdin.first.timeout(
        const Duration(seconds: 45),
        onTimeout: () => exit(27),
      );
      if (!signal.contains(1)) exit(28);
      await showMainWindow();
      if (!await windowManager.isVisible()) exit(26);
    }
    exit(23);
  }
  await start(settings);
  if (Platform.environment.containsKey('CODEX_SHIFT_DIR')) {
    await windowManager.ensureInitialized();
    await WidgetsBinding.instance.endOfFrame;
    stdin.listen((bytes) async {
      if (!bytes.contains(1)) return;
      await showMainWindow();
    });
  }
}

Future<void> start(Preferences settings) async {
  final home = defaultHome(Platform.environment, windows: Platform.isWindows);
  try {
    await settings.prepare(home: home);
  } catch (_) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('数据目录不可用，请检查权限或通过 --data-dir 指定可写目录'),
                const SizedBox(height: 16),
                if (Platform.isMacOS && settings.pointer != null)
                  TextButton.icon(
                    onPressed: () async {
                      final granted = await getDirectoryPath(
                        initialDirectory: settings.permissionFolder.path,
                        confirmButtonText: '授权访问文件夹',
                      );
                      if (granted != null) await start(settings);
                    },
                    icon: const Icon(Icons.folder_shared_outlined),
                    label: const Text('授权访问程序或数据所在目录'),
                  ),
                FilledButton.icon(
                  onPressed: () async {
                    final path = await getDirectoryPath(
                      confirmButtonText: '使用此数据目录',
                    );
                    if (path != null) await start(Preferences(Directory(path)));
                  },
                  icon: const Icon(Icons.folder_open),
                  label: const Text('选择本次使用的数据目录'),
                ),
                TextButton(
                  onPressed: () => start(settings),
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return;
  }
  final manager = Manager(
    Vault(settings.directory!, SystemKeys()),
    suggestedHome: home,
  );
  await manager.initialize();
  await DesktopTray(manager, settings).start();
  runApp(ShiftApp(Workspace(), settings, manager: manager));
}
