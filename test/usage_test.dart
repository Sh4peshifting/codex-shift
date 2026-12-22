import 'dart:convert';
import 'dart:io';

import 'package:codex_shift/features/usage/usage.dart';
import 'package:codex_shift/platform/session_file.dart';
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
