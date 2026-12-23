import 'dart:io';

import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../accounts/manager.dart';
import '../settings/preferences.dart';

// Native show/hide requests can return before the window manager acts.
Future<bool> waitForVisibility(bool visible) async {
  for (var i = 0; i < 100; i++) {
    if (await windowManager.isVisible() == visible) return true;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return false;
}

Future<void> showMainWindow() async {
  if (await windowManager.isMinimized()) await windowManager.restore();
  await windowManager.show();
  await waitForVisibility(true);
  await windowManager.focus();
}

class DesktopTray with TrayListener, WindowListener {
  DesktopTray(this.accounts, this.settings);
  final Manager accounts;
  final Preferences settings;
  bool _exiting = false;
  Future<void> _updates = Future.value();

  Future<void> start() async {
    try {
      await windowManager.ensureInitialized();
      if (Platform.isLinux) {
        final check = await Process.run('gdbus', [
          'call',
          '--session',
          '--dest',
          'org.freedesktop.DBus',
          '--object-path',
          '/org/freedesktop/DBus',
          '--method',
          'org.freedesktop.DBus.NameHasOwner',
          'org.kde.StatusNotifierWatcher',
        ]).timeout(const Duration(seconds: 2));
        if (check.exitCode != 0 || !check.stdout.toString().contains('true')) {
          return;
        }
      }
      await trayManager.setIcon(
        Platform.isWindows ? 'assets/shift.ico' : 'assets/shift.png',
      );
      await _menu();
      trayManager.addListener(this);
      windowManager.addListener(this);
      await windowManager.setPreventClose(true);
      settings.trayAvailable = true;
      accounts.addListener(_refresh);
    } catch (_) {
      await _disable();
    }
  }

  Future<void> _menu() => trayManager.setContextMenu(
    Menu(
      items: [
        MenuItem(key: 'open', label: '打开 Codex Shift'),
        if (accounts.rows.isNotEmpty) MenuItem.separator(),
        for (final p in accounts.rows)
          MenuItem(
            key: 'profile-${p.id}',
            label: '${p.active ? '✓ ' : ''}${p.name}',
            disabled: p.active || accounts.busy || accounts.recovering,
          ),
        MenuItem.separator(),
        MenuItem(key: 'exit', label: '退出'),
      ],
    ),
  );

  void _refresh() {
    _updates = _updates.then((_) async {
      if (_exiting || !settings.trayAvailable) return;
      try {
        await _menu();
      } catch (_) {
        await _disable();
        await _open();
      }
    });
  }

  Future<void> _disable() async {
    accounts.removeListener(_refresh);
    trayManager.removeListener(this);
    windowManager.removeListener(this);
    settings.disableTray();
    try {
      await windowManager.setPreventClose(false);
    } catch (_) {}
    try {
      await trayManager.destroy();
    } catch (_) {}
  }

  Future<void> _open() => showMainWindow();

  Future<void> _quit() async {
    if (_exiting) return;
    if (accounts.busy) {
      await _open();
      return;
    }
    _exiting = true;
    await accounts.lock();
    await settings.pending;
    await _updates;
    await _disable();
    await windowManager.destroy();
  }

  @override
  void onWindowClose() async {
    if (settings.keepInTray && settings.trayAvailable) {
      await windowManager.hide();
    } else {
      await _quit();
    }
  }

  @override
  void onTrayIconMouseDown() => _open();
  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    final key = menuItem.key ?? '';
    if (key == 'open') _open();
    if (key == 'exit') _quit();
    if (key.startsWith('profile-')) {
      await _open();
      final item = accounts.rows
          .where((row) => row.id == key.substring(8))
          .firstOrNull;
      if (item != null) await accounts.requestSwitch?.call(item);
    }
  }
}
