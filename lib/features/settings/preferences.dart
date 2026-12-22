import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;

import '../../platform/private_files.dart';

/// Non-sensitive UI preferences only. Profiles and session paths stay in memory.
class Preferences extends ChangeNotifier {
  Preferences([this.directory]);
  Directory? directory;
  File? pointer;
  String? _original;
  Directory get permissionFolder =>
      _original == null ? program : directory!.parent;
  bool moving = false;
  bool get canMove => !_readOnly && pointer != null && !moving;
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

  static List<String> arguments(List<String> args) {
    final raw = Platform.environment['CODEX_SHIFT_ARGS'];
    if (!Platform.isMacOS || raw == null) return args;
    return (jsonDecode(raw) as List).cast<String>();
  }

  static Directory get program => Directory(
    Platform.environment['CODEX_SHIFT_DIR'] ??
        File(Platform.resolvedExecutable).parent.path,
  );

  static Preferences fromArgs(List<String> input, {Directory? base}) {
    final args = arguments(input);
    final index = args.indexWhere(
      (arg) => arg == '--data-dir' || arg.startsWith('--data-dir='),
    );
    if (index < 0) {
      final dir = base ?? program;
      return Preferences(Directory(path.join(dir.path, 'codex-shift-data')))
        ..pointer = File(path.join(dir.path, 'codex-shift.local.json'));
    }
    final value = args[index] == '--data-dir'
        ? args.elementAtOrNull(index + 1)
        : args[index].substring('--data-dir='.length);
    if (value == null || value.trim().isEmpty || value.startsWith('--')) {
      return Preferences()..temporary = true;
    }
    return Preferences(Directory(value).absolute);
  }

  Future<void> prepare({Directory? home}) async {
    final file = pointer;
    if (file != null) {
      _original = await readSmall(file, limit: 16384);
      if (_original != null) {
        final data = jsonDecode(_original!);
        if (data['version'] != 1 || !path.isAbsolute(data['directory'])) {
          throw unsafe;
        }
        directory = Directory(data['directory']);
        if (!await directory!.exists()) throw unsafe;
      }
    }
    final root = directory;
    if (root == null) throw unsafe;
    await _checkPath();
    if (home != null) {
      final a = path.normalize(root.absolute.path);
      final b = path.normalize(home.absolute.path);
      if (path.equals(a, b) || path.isWithin(a, b) || path.isWithin(b, a)) {
        throw unsafe;
      }
    }
    if (!await root.exists()) {
      await root.create(recursive: true);
      await protect(root);
    }
    await canonical(root);
    final probe = await root.createTemp('.probe-');
    await probe.delete();
    await load();
  }

  Future<void> relocate(Directory target, Future<void> Function() copy) async {
    if (!canMove) throw unsafe;
    moving = true;
    notifyListeners();
    try {
      await pending;
      if (temporary || await readSmall(pointer!, limit: 16384) != _original) {
        throw changed;
      }
      final old = await readSmall(_file, limit: 4096);
      await copy();
      if (old != null) {
        final destination = File(path.join(target.path, 'preferences.json'));
        await replaceFile(destination, null, old, protectedParent: true);
      }
      if (await readSmall(_file, limit: 4096) != old) throw changed;
      final raw = jsonEncode({'version': 1, 'directory': target.path});
      await replaceFile(pointer!, _original, raw);
      _original = raw;
      directory = target;
    } finally {
      moving = false;
      notifyListeners();
    }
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
    if (moving) return;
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
