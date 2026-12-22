import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;

/// Non-sensitive UI preferences only. Profiles and session paths stay in memory.
class Preferences extends ChangeNotifier {
  Preferences([this.directory]);
  final Directory? directory;
  ThemeMode theme = ThemeMode.system;
  bool keepInTray = true;
  bool temporary = false;
  bool trayAvailable = false;
  void disableTray() {
    trayAvailable = false;
    notifyListeners();
  }

  bool _readOnly = false;
  Future<void> _writes = Future.value();
  Future<void> get pending => _writes;

  static Preferences fromArgs(List<String> args) {
    var base = File(Platform.resolvedExecutable).parent;
    if (Platform.isMacOS) {
      base = Directory(
        path.join(
          Platform.environment['HOME']!,
          'Library',
          'Application Support',
          'Codex Shift',
        ),
      );
    }
    final index = args.indexOf('--data-dir');
    if (index >= 0 &&
        (index + 1 >= args.length || args[index + 1].trim().isEmpty)) {
      return Preferences()..temporary = true;
    }
    return Preferences(
      Directory(
        index >= 0 ? args[index + 1] : path.join(base.path, 'codex-shift-data'),
      ),
    );
  }

  File get _file => File(path.join(directory!.path, 'preferences.json'));

  Future<void> load() async {
    if (directory == null) return;
    try {
      await _checkPath();
      if (!await _file.exists()) return;
      if (await _file.length() > 4096) throw const FormatException();
      final json = jsonDecode(await _file.readAsString());
      if (json is! Map || json['version'] != 1 || json['keepInTray'] is! bool) {
        throw const FormatException();
      }
      theme = ThemeMode.values.byName(json['theme']);
      keepInTray = json['keepInTray'];
    } catch (_) {
      temporary = true;
      _readOnly = true;
    }
  }

  Future<void> _checkPath() async {
    for (final entry in [directory!.path, _file.path]) {
      if (await FileSystemEntity.isLink(entry)) {
        throw const FileSystemException();
      }
    }
  }

  void update({ThemeMode? mode, bool? tray}) {
    theme = mode ?? theme;
    keepInTray = tray ?? keepInTray;
    notifyListeners();
    if (directory == null || _readOnly) return;
    final data = jsonEncode({
      'version': 1,
      'theme': theme.name,
      'keepInTray': keepInTray,
    });
    _writes = _writes.then((_) async {
      try {
        await _checkPath();
        await directory!.create(recursive: true);
        final temp = await directory!.createTemp('.prefs-');
        try {
          final draft = File(path.join(temp.path, 'preferences.json'));
          await draft.writeAsString(data, flush: true);
          await draft.rename(_file.path);
        } finally {
          await temp.delete(recursive: true);
        }
        temporary = false;
      } catch (_) {
        temporary = true;
      }
      notifyListeners();
    });
  }
}
