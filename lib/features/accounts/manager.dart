import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../platform/codex_home.dart';
import '../../platform/official_login.dart';
import '../../platform/private_files.dart';
import '../../platform/session_monitor.dart';
import '../settings/preferences.dart';
import '../switching/transaction.dart';
import '../usage/history.dart';
import '../usage/usage.dart';
import '../vault/envelope.dart';
import '../vault/vault.dart';
import 'login.dart';

class AccountView {
  AccountView(AccountEntry row, this.active)
    : id = row.id,
      name = row.name,
      mask = row.login.mask,
      email = row.login.email,
      workspaceId = row.login.identity.$2,
      workspace = row.login.workspace,
      plan = row.login.plan,
      updated = row.updated.toLocal(),
      source = row.source,
      expiry = row.login.expiry?.toLocal();
  final String id, name, mask, email, workspaceId, workspace, plan, source;
  final DateTime updated;
  final DateTime? expiry;
  final bool active;
  bool get pending => expiry == null || !expiry!.isAfter(DateTime.now());
}

class Manager extends ChangeNotifier {
  Manager(this._vault, {this.makeHome = _home, this.suggestedHome});
  Vault _vault;
  final Directory? suggestedHome;
  static CodexHome _home(Directory dir) => CodexHome(dir);
  final CodexHome Function(Directory) makeHome;
  StorageMode? mode, previous;
  bool get opened => _vault.mode != null;
  bool busy = false;
  String? error, folder, operation;
  String? _recovery;
  bool get recovering => _recovery != null;
  bool get desktop => _recovery == 'desktop';
  bool canUndo = false;
  String? expectedLogin;
  List<AccountView> rows = const [];
  OfficialLogin? _login;
  bool get authorizing => _login != null;
  void cancel() => _login?.cancel();
  String? _current;
  SessionMonitor? _monitor;
  UsageHistory _usage = UsageHistory();
  List<Usage> usage(String? id) => opened ? _usage.forAccount(id) : [];
  bool _scanning = false;
  int _revision = 0;
  Timer? _debounce, _periodic;
  StreamSubscription<FileSystemEvent>? _events;
  String? _watching;
  bool _closed = false;
  Completer<void>? _background;
  Future<void> Function(AccountView)? requestSwitch;

  Future<void> initialize() async {
    try {
      mode = await _vault.inspect();
      if (mode == StorageMode.system) await unlock();
    } catch (_) {
      error = invalid.message;
    }
    notifyListeners();
  }

  void _stop() {
    _monitor?.dispose();
    _monitor = null;
    _periodic?.cancel();
    _debounce?.cancel();
    unawaited(_events?.cancel());
    _events = null;
    _watching = null;
  }

  Future<void> lock() async {
    // _publish can expose updated rows before the background lock is released.
    final pending = _background;
    if (pending != null) await pending.future;
    if (busy || _closed) {
      return;
    }
    _stop();
    _vault.lock();
    _usage = UsageHistory();
    rows = const [];
    _current = null;
    _recovery = null;
    canUndo = false;
    expectedLogin = null;
    folder = null;
    previous = null;
    error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    cancel();
    _stop();
    _vault.lock();
    super.dispose();
  }

  void _watch() {
    final path = folder;
    if (!opened || recovering || path == null) {
      _stop();
      return;
    }
    if (path == _watching) {
      return;
    }
    _stop();
    _watching = path;
    void scan() {
      if (busy && path == folder) {
        _monitor?.schedule();
        return;
      }
      if (!_closed && opened && !recovering && path == folder) {
        unawaited(sync(quiet: true));
      }
    }

    _monitor = SessionMonitor(scan);
    _monitor!.schedule();
    _periodic = Timer.periodic(const Duration(seconds: 45), (_) => scan());
    try {
      _events = Directory(path).watch().listen(
        (event) {
          if (p.basename(event.path) == 'sessions') _monitor?.schedule();
          if (p.basename(event.path) != 'auth.json' &&
              !(event is FileSystemMoveEvent &&
                  event.destination != null &&
                  p.basename(event.destination!) == 'auth.json')) {
            return;
          }
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 450), scan);
        },
        onError: (Object _) {
          _watching = null;
        },
        onDone: () {
          _watching = null;
        },
      );
    } catch (_) {
      _watching = null;
    }
  }

  Future<void> _useDefault(Library book) async {
    final dir = suggestedHome;
    if (book.home != null || dir == null || !await dir.exists()) return;
    try {
      await makeHome(dir).verify(_vault.root);
      book.home = await canonical(dir);
    } catch (_) {
      // Keep explicit folder selection available for unsupported homes.
      return;
    }
    await _vault.save(book.encode());
  }

  Future<void> _publish() async {
    if (!opened) {
      rows = const [];
      _current = null;
      folder = null;
      return;
    }
    final book = Library.decode(await _vault.read());
    _usage = book.history;
    mode = _vault.mode;
    previous = await _vault.previous();
    folder = book.home;
    _recovery = book.journal?['kind'];
    expectedLogin = book.journal?['expected'];
    canUndo =
        book.undo != null &&
        book.undo?['target'] == _current &&
        book.undo?['home'] == folder;
    final views = book.rows
        .map((r) => AccountView(r, r.id == _current && !recovering))
        .toList();
    rows = List.unmodifiable([
      ...views.where((r) => r.active),
      ...views.where((r) => !r.active),
    ]);
  }

  Future<bool> _run(String? title, Future<void> Function() action) async {
    // A file picker returning focus can also trigger a background refresh.
    // Let the explicit action wait for it instead of dropping the selection.
    if (title != null && _background != null) {
      await _background!.future;
    }
    if (busy || _closed) {
      return false;
    }
    if (title == null) _background = Completer<void>();
    if (title != null) _revision++;
    busy = true;
    operation = title;
    if (title != null) {
      error = null;
      notifyListeners();
    }
    try {
      await _vault.exclusive(() async {
        try {
          await action();
        } finally {
          try {
            await _publish();
          } catch (_) {
            _vault.lock();
            rows = const [];
            throw invalid;
          }
        }
      });
      if (title != null) error = null;
      return true;
    } catch (e) {
      if (!opened) rows = const [];
      error = e is Problem ? e.message : '操作未完成，请检查目录权限、密钥服务和文件格式';
      return false;
    } finally {
      busy = false;
      _background?.complete();
      _background = null;
      operation = null;
      _login = null;
      if (!_closed) {
        _watch();
        notifyListeners();
      }
    }
  }

  Future<bool> configure(
    StorageMode kind, {
    String? password,
    bool confirmed = false,
  }) => _run('正在验证凭证库', () async {
    if (mode != null && !opened) {
      throw locked;
    }
    await _vault.configure(kind, password: password, confirmed: confirmed);
    await _useDefault(await _book());
  });

  Future<bool> relocate(
    Preferences settings,
    Directory parent, {
    String? password,
  }) => _run('正在验证新目录', () async {
    if (mode != null && !opened) throw locked;
    if (await _vault.previous() != null) throw const Problem('请先清理旧库');
    if (await _vault.inspect() != mode) throw changed;
    final state = opened ? await _vault.read() : null;
    if (state?['journal'] != null) throw recoveryNeeded;
    final location = await canonical(parent);
    final source = await canonical(_vault.root);
    final home = state?['home'] as String? ?? suggestedHome?.path;
    if (p.equals(source, location) ||
        p.isWithin(source, location) ||
        (home != null &&
            (p.equals(home, location) || p.isWithin(home, location)))) {
      throw unsafe;
    }
    if (mode == StorageMode.password) {
      await _vault.unlock(password, mode);
    }
    final target = Directory(p.join(location, 'codex-shift-data'));
    if (await FileSystemEntity.type(target.path, followLinks: false) !=
            FileSystemEntityType.notFound ||
        (home != null &&
            (p.equals(home, target.path) || p.isWithin(target.path, home)))) {
      throw const Problem('目标位置已占用或不安全，请选择其他文件夹');
    }
    final next = Vault(target, _vault.keys);
    await next.exclusive(() async {
      if (await next.inspect() != null) throw changed;
      await settings.relocate(target, () async {
        if (state == null) return;
        await next.configure(mode!, password: password, confirmed: true);
        await next.save(state);
        next.lock();
        final restored = await next.unlock(password, mode);
        if (jsonEncode(restored) != jsonEncode(state)) throw invalid;
      });
    });
    _stop();
    _vault.lock();
    _vault = next;
  });

  Future<bool> removePrevious() => _run('清理旧库', _vault.discardPrevious);

  Future<bool> unlock([String? password]) async {
    final ok = await _run('正在解锁', () async {
      final state = await _vault.unlock(password, mode);
      await _useDefault(Library.decode(state));
    });
    if (ok && !recovering && folder != null) await sync();
    return ok;
  }

  Future<Library> _book() async {
    final book = Library.decode(await _vault.read());
    if (book.journal != null) {
      throw recoveryNeeded;
    }
    return book;
  }

  Future<void> _withHome(
    Library book,
    Future<void> Function(Transaction tx) action,
  ) async {
    final path = book.home;
    if (path == null) {
      throw const Problem('请先选择 Codex 状态目录');
    }
    final home = makeHome(Directory(path));
    await inHome(_vault.root, home, () async {
      await action(Transaction(_vault, home, book));
    });
  }

  Future<bool> bind(String path) => _run('检查文件模式', () async {
    final book = Library.decode(await _vault.read());
    final home = makeHome(Directory(path));
    await home.verify(_vault.root);
    final actual = await canonical(home.dir);
    if (book.journal != null && !p.equals(actual, book.home!)) {
      throw recoveryNeeded;
    }
    if (book.home != actual) {
      book.history = UsageHistory();
      book.undo = null;
    }
    book.home = actual;
    _current = null;
    await _vault.save(book.encode());
    if (book.journal == null) await _sync(book);
  });

  Future<void> _sync(Library book) async {
    _current = null;
    await _withHome(book, (tx) async {
      final raw = await tx.home.stable();
      final live = raw == null ? null : Login.parse(raw);
      _current = book.match(live)?.id;
      final changedOwner = book.history.observe(_current, DateTime.now());
      if (changedOwner) _revision++;
      if ((live != null && Transaction.synchronize(book, live)) ||
          changedOwner) {
        if (await readSmall(tx.home.auth) != raw) {
          throw changed;
        }
        await _vault.save(book.encode());
      }
    });
  }

  Future<bool> sync({bool quiet = false}) async {
    late Library book;
    final ok = await _run(quiet ? null : '同步当前登录', () async {
      book = await _book();
      await _sync(book);
    });
    if (ok && !recovering && opened && book.home == folder) {
      final accounts = {for (final r in book.rows) r.id: r.login.identity};
      unawaited(_refreshUsage(book.history, accounts));
    }
    return ok;
  }

  Future<void> _refreshUsage(
    UsageHistory history,
    Map<String, Identity> accounts,
  ) async {
    final monitor = _monitor;
    if (monitor == null || _closed) return;
    if (_scanning) {
      monitor.schedule();
      return;
    }
    _scanning = true;
    final revision = _revision;
    try {
      final result = await scanSessions(
        p.join(folder!, 'sessions'),
        monitor.cursors,
        history,
        accounts,
      );
      if (_closed || monitor != _monitor || !opened || recovering) return;
      if (_revision != revision || busy) {
        monitor.schedule();
        return;
      }
      if (result.changed) {
        final saved = await _run(null, () async {
          final current = await _book();
          current.history = result.history;
          await _vault.save(current.encode());
        });
        if (!saved || monitor != _monitor) return;
      }
      monitor.update(result);
    } catch (_) {
      // Keep the last known values and retry on the next periodic scan.
    } finally {
      _scanning = false;
    }
  }

  Future<bool> saveCurrent(String name) => _run('保存当前登录', () async {
    final book = await _book();
    await _withHome(book, (tx) async {
      final raw = await tx.home.stable();
      if (raw == null) {
        throw const Problem('当前尚未登录');
      }
      final item = book.add(Login.parse(raw), name, '当前登录');
      if (await readSmall(tx.home.auth) != raw) {
        throw changed;
      }
      book.history.observe(item.id, DateTime.now());
      await _vault.save(book.encode());
      _current = item.id;
      _monitor?.schedule();
    });
  });

  Future<bool> rename(String id, String alias) => _run('保存别名', () async {
    final book = await _book();
    book.byId(id).name = book.alias(alias, id);
    await _vault.save(book.encode());
  });

  Future<bool> remove(String id) => _run('删除账号', () async {
    final book = await _book();
    Future<void> removeRow() async {
      if (_current == id) {
        throw const Problem('当前账号不能删除，请先切换或在 Codex 退出登录');
      }
      book.rows.remove(book.byId(id));
      book.history.forget(id);
      final old = book.undo?['old'] as String?;
      if (book.undo?['target'] == id ||
          (old != null && book.match(Login.parse(old)) == null)) {
        book.undo = null;
      }
      await _vault.save(book.encode());
    }

    if (book.home == null) {
      await removeRow();
    } else {
      await _withHome(book, (tx) async {
        final raw = await tx.home.stable();
        _current = raw == null ? null : book.match(Login.parse(raw))?.id;
        await removeRow();
      });
    }
  });

  Future<bool> importFile(String file, String alias, {String? expected}) =>
      _run('导入登录文件', () async {
        final raw = await readSmall(File(file));
        if (raw == null) {
          throw badLogin;
        }
        await _accept(Login.parse(raw), alias, expected, '文件导入');
      });

  Future<bool> login(String executable, String alias, {String? expected}) =>
      _run('请在官方登录页面完成授权', () async {
        final book = await _book();
        if (expected == null) book.alias(alias);
        if (expected != null && book.home != null) {
          await _withHome(book, (tx) async {
            final raw = await tx.home.stable();
            if (raw != null && book.match(Login.parse(raw))?.id == expected) {
              await tx.home.stopped();
            }
          });
        }
        final login = OfficialLogin();
        _login = login;
        notifyListeners();
        final fresh = await login.run(_vault.folder, executable);
        _login = null;
        await _accept(fresh, alias, expected, 'CLI 授权');
      });

  Future<void> _accept(
    Login fresh,
    String alias,
    String? expected,
    String source,
  ) async {
    final book = await _book();
    if (expected == null) {
      book.add(fresh, alias, source);
    } else {
      final item = book.byId(expected);
      if (item.login.identity != fresh.identity) {
        throw mismatch;
      }
      if (book.home != null) {
        await _withHome(book, (tx) async {
          final before = await tx.home.stable();
          if (before != null &&
              Login.parse(before).identity == fresh.identity) {
            await tx.home.stopped();
            await tx.replace(
              before,
              fresh.raw,
              commit: () => item.replace(fresh, source),
            );
            _current = item.id;
          } else {
            item.replace(fresh, source);
            await _vault.save(book.encode());
          }
        });
        return;
      }
      item.replace(fresh, source);
    }
    await _vault.save(book.encode());
    if (book.home != null) await _sync(book);
  }

  Future<bool> activate(String id) => _run('正在切换账号', () async {
    final book = await _book();
    await _withHome(book, (tx) => tx.activate(id));
    _current = id;
  });

  Future<bool> undo() => _run('正在撤销切换', () async {
    final book = await _book();
    await _withHome(book, (tx) => tx.undo());
    await _sync(book);
  });

  Future<bool> startDesktop({String? expected}) => _run('正在准备桌面授权', () async {
    final book = await _book();
    await _withHome(book, (tx) => tx.startDesktop(expected: expected));
    _current = null;
  });

  Future<bool> finishDesktop(String alias, String? id, bool keep) =>
      _run('正在验证桌面登录', () async {
        final book = Library.decode(await _vault.read());
        await _withHome(book, (tx) => tx.finishDesktop(alias, id, keep: keep));
        await _sync(book);
      });

  Future<bool> restore({bool discard = false}) => _run('正在恢复原登录', () async {
    final book = Library.decode(await _vault.read());
    await _withHome(book, (tx) => tx.recover(discardDesktopLogin: discard));
    await _sync(book);
  });
}
