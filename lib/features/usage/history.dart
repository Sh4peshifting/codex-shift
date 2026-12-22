import 'usage.dart';

typedef Identity = (String, String);

/// Half-open intervals. A null owner marks a gap (authorization or deletion).
class UsageHistory {
  final _changes = <(int, String?)>[];
  final _latest = <(String?, String, String), Usage>{};
  int _verified = 0;
  int get verified => _verified;

  bool observe(String? id, DateTime time, {bool transition = false}) {
    final at = time.microsecondsSinceEpoch;
    if (at < _verified) return false;
    final last = _changes.lastOrNull?.$2;
    if (last != id) {
      if (!transition && last != null && at > _verified) {
        _changes.add((_verified + 1, null));
      }
      _changes.add((at, id));
      if (_changes.length > 4096) {
        _changes.removeRange(0, _changes.length - 4096);
      }
    }
    _verified = at;
    return last != id;
  }

  String? owner(DateTime time) {
    final at = time.microsecondsSinceEpoch;
    if (at > _verified) return null;
    var low = 0, high = _changes.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_changes[mid].$1 <= at) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low == 0 ? null : _changes[low - 1].$2;
  }

  void forget(String id) {
    for (var i = 0; i < _changes.length; i++) {
      if (_changes[i].$2 == id) _changes[i] = (_changes[i].$1, null);
    }
    _latest.removeWhere((key, _) => key.$1 == id);
  }

  bool accept(
    Usage sample,
    Map<String, Identity> accounts,
    String? user,
    String? space,
  ) {
    if (sample.at.microsecondsSinceEpoch > _verified) return false;
    var id = owner(sample.at);
    final identity = accounts[id];
    if (identity == null ||
        (user != null && user != identity.$1) ||
        (space != null && space != identity.$2)) {
      id = null;
    }
    if (user != null && space != null && owner(sample.at) == null) {
      id = accounts.entries
          .where((e) => e.value == (user, space))
          .firstOrNull
          ?.key;
    }
    return merge(id, sample);
  }

  bool merge(String? id, Usage sample) {
    final key = (id, sample.limit, sample.window);
    final prior = _latest[key];
    if (prior == null && _latest.length >= 1024) return false;
    if (prior != null && !prior.at.isBefore(sample.at)) return false;
    _latest[key] = sample;
    return true;
  }

  List<Usage> forAccount(String? id) => [
    for (final e in _latest.entries)
      if (e.key.$1 == id) e.value,
  ]..sort((a, b) => b.at.compareTo(a.at));

  Map<String, dynamic> encode() => {
    'verified': _verified,
    'changes': [
      for (final c in _changes) [c.$1, c.$2],
    ],
    'latest': [
      for (final e in _latest.entries) [e.key.$1, e.value.encode()],
    ],
  };

  UsageHistory();

  factory UsageHistory.decode(Map? data) {
    final history = UsageHistory();
    if (data == null) return history;
    history._verified = data['verified'];
    for (final c in data['changes'] as List) {
      history._changes.add((c[0] as int, c[1] as String?));
    }
    for (final row in data['latest'] as List) {
      history.merge(row[0], Usage.decode(row[1]));
    }
    return history;
  }
}
