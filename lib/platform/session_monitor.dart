import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../features/usage/history.dart';
import '../features/usage/usage.dart';

typedef Cursor = ({int size, int offset, DateTime modified});
typedef ScanResult = ({
  Map<String, Cursor> cursors,
  Set<String> folders,
  UsageHistory history,
  bool changed,
});

/// Never send a Library, credential or session body to the scanning isolate.
Future<ScanResult> scanSessions(
  String root,
  Map<String, Cursor> previous,
  UsageHistory history,
  Map<String, Identity> accounts,
) => Isolate.run(() => _scan(root, previous, history, accounts));

ScanResult _scan(
  String root,
  Map<String, Cursor> previous,
  UsageHistory history,
  Map<String, Identity> accounts,
) {
  final folders = <String>{};
  final cursors = <String, Cursor>{};
  var changed = false;
  var retry = false;
  final reader = UsageReader(
    onSample: (sample, user, space) {
      if (sample.at.microsecondsSinceEpoch > history.verified &&
          !sample.at.isAfter(DateTime.now())) {
        retry = true;
      }
      if (history.accept(sample, accounts, user, space)) changed = true;
    },
  );
  final pending = [root];
  while (pending.isNotEmpty) {
    final path = pending.removeLast();
    try {
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.directory) {
        continue;
      }
      folders.add(path);
      for (final entry in Directory(path).listSync(followLinks: false)) {
        if (entry is Directory) pending.add(entry.path);
        if (entry is! File ||
            p.extension(entry.path).toLowerCase() != '.jsonl') {
          continue;
        }
        try {
          final stat = entry.statSync();
          final prior = previous[entry.path];
          if (prior != null &&
              prior.size == stat.size &&
              prior.modified == stat.modified) {
            cursors[entry.path] = prior;
            continue;
          }
          final start = prior != null && stat.size > prior.size
              ? prior.offset
              : 0;
          retry = false;
          final next = _read(entry, start, stat.size, reader);
          if (!retry) {
            cursors[entry.path] = (
              size: stat.size,
              offset: next,
              modified: stat.modified,
            );
          } else if (prior != null) {
            cursors[entry.path] = prior;
          }
        } on FileSystemException {
          continue;
        }
      }
    } on FileSystemException {
      continue;
    }
  }
  return (
    cursors: cursors,
    folders: folders,
    history: history,
    changed: changed,
  );
}

int _read(File file, int start, int end, UsageReader reader) {
  final handle = file.openSync();
  var offset = start;
  var position = start;
  final line = <int>[];
  const limit = 256 * 1024;
  try {
    handle.setPositionSync(start);
    while (position < end) {
      final bytes = handle.readSync(min(end - position, 65536));
      if (bytes.isEmpty) break;
      for (final byte in bytes) {
        position++;
        if (byte != 10) {
          if (line.length <= limit) line.add(byte);
          continue;
        }
        if (line.length <= limit) {
          reader.accept(utf8.decode(line, allowMalformed: true));
        }
        offset = position;
        line.clear();
      }
    }
  } finally {
    handle.closeSync();
  }
  return offset;
}

/// Linux inotify does not recurse. Subscribe to each discovered directory,
/// and let the regular home check reconcile newly created folders and overflows.
class SessionMonitor {
  SessionMonitor(this.onChange);
  final void Function() onChange;
  Map<String, Cursor> cursors = {};
  final _subscriptions = <String, StreamSubscription<FileSystemEvent>>{};
  Timer? _timer;
  void schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 750), onChange);
  }

  void update(ScanResult result) {
    cursors = result.cursors;
    for (final path in _subscriptions.keys.toList()) {
      if (!result.folders.contains(path)) {
        unawaited(_subscriptions.remove(path)?.cancel());
      }
    }
    for (final path in result.folders) {
      if (_subscriptions.containsKey(path) || _subscriptions.length >= 512) {
        continue;
      }
      try {
        _subscriptions[path] = Directory(path)
            .watch(
              events:
                  FileSystemEvent.create |
                  FileSystemEvent.delete |
                  FileSystemEvent.modify |
                  FileSystemEvent.move,
            )
            .listen(
              (event) {
                if (event.isDirectory ||
                    event.path.endsWith('.jsonl') ||
                    event is FileSystemMoveEvent) {
                  schedule();
                }
              },
              onError: (Object _) {},
              onDone: () => _subscriptions.remove(path),
            );
      } catch (_) {
        // Periodic reconciliation remains active.
      }
    }
  }

  void dispose() {
    _timer?.cancel();
    for (final sub in _subscriptions.values) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
  }
}
