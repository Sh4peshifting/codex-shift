import 'dart:convert';
import 'dart:io';

import 'package:codex_shift/features/usage/history.dart';
import 'package:codex_shift/features/usage/usage.dart';
import 'package:codex_shift/platform/session_file.dart';
import 'package:codex_shift/platform/session_monitor.dart';
import 'package:flutter_test/flutter_test.dart';

String sample(int hour, num used) => jsonEncode({
  'type': 'event_msg',
  'timestamp': DateTime.utc(2026, 1, 1, hour).toIso8601String(),
  'payload': {
    'type': 'token_count',
    'rate_limits': {
      'primary': {'used_percent': used, 'window_minutes': 300},
      'secondary': {'used_percent': null},
      'future_field': true,
    },
  },
});

void main() {
  test(
    'Recursive scan resumes at complete lines and handles truncation',
    () async {
      final root = await Directory.systemTemp.createTemp('shift-sessions');
      addTearDown(() => root.delete(recursive: true));
      final nested = await Directory(
        '${root.path}/2026/01',
      ).create(recursive: true);
      final file = File('${nested.path}/example.jsonl');
      final history = UsageHistory()
        ..observe('a', DateTime.utc(2025))
        ..observe('a', DateTime.utc(2027));
      const identities = {'a': ('user', 'space')};
      await file.writeAsString('broken\n${sample(1, 15)}\n${sample(2, 50)}');
      var result = await scanSessions(root.path, {}, history, identities);
      expect(result.history.forAccount('a').single.percent, 15);
      await file.writeAsString('\n', mode: FileMode.append);
      result = await scanSessions(
        root.path,
        result.cursors,
        result.history,
        identities,
      );
      expect(result.history.forAccount('a').single.percent, 50);
      await file.writeAsString('${sample(4, 60)}\n');
      result = await scanSessions(
        root.path,
        result.cursors,
        result.history,
        identities,
      );
      expect(result.history.forAccount('a').single.percent, 60);
      expect(result.folders, hasLength(3));
    },
  );
  test(
    'Attribute each event before merging by window and retain inactive usage',
    () {
      DateTime hour(int i) => DateTime.utc(2026, 1, 1, i);
      final history = UsageHistory()
        ..observe('a', hour(1))
        ..observe('b', hour(3), transition: true)
        ..observe('b', hour(6));
      final reader = UsageReader(
        onSample: (r, user, space) {
          history.accept(r, {'a': ('1', 's'), 'b': ('2', 's')}, user, space);
        },
      );
      reader.accept(sample(3, 80));
      reader.accept(sample(2, 50));
      reader.accept(sample(1, 20));
      reader.accept(sample(0, 10));
      reader.accept(
        sample(
          4,
          70,
        ).replaceFirst('"token_count"', '"token_count","user_id":"1"'),
      );
      final saved = UsageHistory.decode(
        jsonDecode(jsonEncode(history.encode())),
      );
      expect(saved.forAccount('a').single.percent, 50);
      expect(saved.forAccount('b').single.percent, 80);
      expect(saved.forAccount(null).single.percent, 70);
      saved.observe('a', hour(9));
      expect(saved.owner(hour(7)), isNull);
      saved.forget('b');
      expect(saved.owner(hour(4)), isNull);
      expect(saved.forAccount('b'), isEmpty);
    },
  );
  test(
    'Keeps latest snapshot despite malformed, resumed or unknown records',
    () {
      final reader = UsageReader()
        ..accept('{"type":"session_meta","creator_account_id":"fake-a"}')
        ..accept(sample(4, 112))
        ..accept('{"type":"session_meta","creator_account_id":"fake-b"}')
        ..accept(sample(1, 35))
        ..accept('{"rate_limits":')
        ..accept('{"type":"unknown","rate_limits":{}}')
        ..accept(sample(5, -1));
      expect(reader.snapshots.single.percent, 112);
      expect(reader.snapshots.single.duration, '5 小时');
      expect(reader.snapshots.single.reset, isNull);
    },
  );

  test(
    'A concurrent partial record is read only after the next newline',
    () async {
      final dir = await Directory.systemTemp.createTemp('shift-test');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/synthetic.jsonl');
      final source = SessionFile(file);
      await file.writeAsString('${sample(2, 14)}\n${sample(3, 80)}');
      expect((await source.read()).single.percent, 14);
      await file.writeAsString('\n', mode: FileMode.append);
      expect((await source.read()).single.percent, 80);
    },
  );
}
