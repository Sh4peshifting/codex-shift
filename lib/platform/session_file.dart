import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:file_selector/file_selector.dart';
import '../features/usage/usage.dart';

/// Read only the file the user picked. The filename never leaves this adapter.
class SessionFile {
  SessionFile(this._file);
  final File _file;

  static Future<SessionFile?> choose() async {
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: 'Codex session', extensions: ['jsonl']),
      ],
    );
    return file == null ? null : SessionFile(File(file.path));
  }

  Future<List<Usage>> read() async {
    if (await FileSystemEntity.type(_file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const FileSystemException();
    }
    final file = await _file.open();
    try {
      final end = await file.length();
      final offset = max(0, end - 4 * 1024 * 1024);
      await file.setPosition(offset);
      final data = await file.read(end - offset);
      final reader = UsageReader();
      // An incomplete tail may be a concurrent write. Retry it on refresh.
      var start = offset == 0 ? 0 : -1;
      for (var i = 0; i < data.length; i++) {
        if (data[i] != 10) continue;
        if (start >= 0 && i - start <= 256 * 1024) {
          reader.accept(
            utf8.decode(data.sublist(start, i), allowMalformed: true),
          );
        }
        start = i + 1;
      }
      return reader.snapshots;
    } finally {
      await file.close();
    }
  }
}
