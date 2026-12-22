import 'package:flutter/material.dart';

import 'app/shift_app.dart';
import 'features/accounts/workspace.dart';
import 'features/settings/preferences.dart';
import 'features/tray/desktop_tray.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = Preferences.fromArgs(args);
  await settings.load();
  final accounts = Workspace();
  await DesktopTray(accounts, settings).start();
  runApp(ShiftApp(accounts, settings));
}
