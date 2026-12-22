import 'dart:convert';

/// Only quota metadata survives parsing. The session creator may differ from
/// the person using a resumed thread, so no snapshot is bound to a profile.
class Usage {
  const Usage(
    this.limit,
    this.window,
    this.percent,
    this.minutes,
    this.reset,
    this.at,
    this.plan,
  );

  final String limit;
  final String window;
  final double percent;
  final int? minutes;
  final DateTime? reset;
  final DateTime at;
  final String? plan;

  Map<String, dynamic> encode() => {
    'limit': limit,
    'window': window,
    'used': percent,
    'minutes': minutes,
    'reset': reset?.millisecondsSinceEpoch,
    'at': at.microsecondsSinceEpoch,
    'plan': plan,
  };

  factory Usage.decode(Map data) => Usage(
    data['limit'],
    data['window'],
    (data['used'] as num).toDouble(),
    data['minutes'],
    data['reset'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(data['reset']),
    DateTime.fromMicrosecondsSinceEpoch(data['at']),
    data['plan'],
  );

  String get duration {
    final m = minutes;
    if (m == null) return window == 'primary' ? '主要窗口' : '次要窗口';
    if (m % 1440 == 0) return '${m ~/ 1440} 天';
    if (m % 60 == 0) return '${m ~/ 60} 小时';
    return '$m 分钟';
  }
}

class UsageReader {
  UsageReader({this.onSample});
  final void Function(Usage sample, String? user, String? space)? onSample;
  final _latest = <(String, String), Usage>{};
  List<Usage> get snapshots =>
      _latest.values.toList()..sort((a, b) => b.at.compareTo(a.at));

  void accept(String line) {
    if (!line.contains('rate_limits')) return;
    final Object? data;
    try {
      data = jsonDecode(line);
    } on FormatException {
      return;
    }
    if (data is! Map || data['type'] != 'event_msg') return;
    final payload = data['payload'];
    if (payload is! Map || payload['type'] != 'token_count') return;
    final rate = payload['rate_limits'];
    final timestamp = data['timestamp'];
    if (rate is! Map || timestamp is! String) return;
    final at = DateTime.tryParse(timestamp);
    if (at == null) return;
    final limit = rate['limit_id'] ?? 'codex';
    if (limit is! String ||
        !RegExp(r'^[a-zA-Z0-9_.-]{1,64}$').hasMatch(limit)) {
      return;
    }
    final user = payload['user_id'];
    final space = payload['account_id'];
    if (user != null && user is! String || space != null && space is! String) {
      return;
    }
    final plan = rate['plan_type'];
    for (final key in ['primary', 'secondary']) {
      final row = rate[key];
      if (row is! Map) continue;
      final used = row['used_percent'];
      if (used is! num || !used.isFinite || used < 0) continue;
      final minutes = row['window_minutes'];
      final seconds = row['resets_at'];
      final sample = Usage(
        limit,
        key,
        used.toDouble(),
        minutes is int && minutes > 0 ? minutes : null,
        seconds is int && seconds >= 0 && seconds < 253402300800
            ? DateTime.fromMillisecondsSinceEpoch(seconds * 1000)
            : null,
        at.toLocal(),
        plan is String &&
                const {
                  'free',
                  'plus',
                  'pro',
                  'team',
                  'business',
                  'enterprise',
                  'edu',
                }.contains(plan)
            ? plan
            : null,
      );
      if (onSample != null) {
        onSample!(sample, user, space);
      } else {
        final prior = _latest[(limit, key)];
        if (prior == null || prior.at.isBefore(at)) {
          _latest[(limit, key)] = sample;
        }
      }
    }
  }
}
