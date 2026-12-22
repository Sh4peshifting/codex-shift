import 'package:flutter/widgets.dart';

enum Health {
  saved('已保存'),
  pending('待验证'),
  expired('需重新授权');

  const Health(this.label);
  final String label;
}

class Profile {
  const Profile(
    this.id,
    this.name,
    this.space,
    this.plan,
    this.health, {
    this.shortUse,
    this.longUse,
  });

  final int id;
  final String name;
  final String space;
  final String plan;
  final Health health;
  final int? shortUse;
  final int? longUse;

  Profile rename(String alias) => Profile(
    id,
    alias,
    space,
    plan,
    health,
    shortUse: shortUse,
    longUse: longUse,
  );
}

/// In-memory rehearsal only. No credential material crosses this boundary.
class Workspace extends ChangeNotifier {
  final _profiles = <Profile>[];
  int _next = 1;
  int? _current;

  List<Profile> get profiles => List.unmodifiable(_profiles);
  int? get current => _current;
  Profile? lookup(int? id) => _profiles.where((p) => p.id == id).firstOrNull;

  void loadExample() {
    if (_profiles.isNotEmpty) return;
    _current = _next;
    _profiles.addAll([
      Profile(
        _next++,
        '林舟',
        '个人空间',
        'Plus',
        Health.saved,
        shortUse: 36,
        longUse: 62,
      ),
      Profile(
        _next++,
        'Studio',
        '设计工作室',
        'Pro',
        Health.saved,
        shortUse: 12,
        longUse: 44,
      ),
      Profile(_next++, '实验室', '开发测试', 'Free', Health.pending),
    ]);
    notifyListeners();
  }

  bool save(String name, {int? id}) {
    final alias = name.trim();
    if (alias.isEmpty ||
        alias.characters.length > 28 ||
        _profiles.any((p) => p.id != id && p.name == alias)) {
      return false;
    }
    if (id == null) {
      _current ??= _next;
      _profiles.add(Profile(_next++, alias, '个人空间', 'Free', Health.saved));
    } else {
      final index = _profiles.indexWhere((p) => p.id == id);
      if (index == -1) return false;
      _profiles[index] = _profiles[index].rename(alias);
    }
    notifyListeners();
    return true;
  }

  bool activate(int id) {
    final item = lookup(id);
    if (item == null || item.health != Health.saved) return false;
    _profiles.remove(item);
    _profiles.insert(0, item);
    _current = id;
    notifyListeners();
    return true;
  }

  bool remove(int id) {
    if (_current == id || lookup(id) == null) return false;
    _profiles.removeWhere((p) => p.id == id);
    notifyListeners();
    return true;
  }

  void clear() {
    _profiles.clear();
    _current = null;
    notifyListeners();
  }
}
