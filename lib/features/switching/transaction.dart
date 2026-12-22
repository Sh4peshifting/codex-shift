import 'dart:io';

import '../../platform/codex_home.dart';
import '../../platform/private_files.dart';
import '../accounts/login.dart';
import '../vault/envelope.dart';
import '../vault/vault.dart';

const recoveryNeeded = Problem('有未完成的操作。请先关闭 Codex 并处理恢复');
const externalWrite = Problem('检测到其他版本，已保留现场和恢复副本。请核对后再恢复');
const stale = Problem('当前文件比已保存记录更旧，已阻止覆盖。请核对后重新授权');

/// Caller holds both vault and home locks. No Codex process is terminated.
class Transaction {
  Transaction(this.vault, this.home, this.book, {this.checkpoint});
  final Vault vault;
  final CodexHome home;
  final Library book;
  final Future<void> Function()? checkpoint;

  void record(String? raw) {
    final id = raw == null ? null : book.match(Login.parse(raw))?.id;
    book.history.observe(id, DateTime.now(), transition: true);
  }

  Future<String?> snapshot() async {
    if (book.journal != null) {
      throw recoveryNeeded;
    }
    await home.stopped();
    final before = await home.stable();
    if (before != null) synchronize(book, Login.parse(before));
    return before;
  }

  static bool synchronize(Library book, Login fresh) {
    final row = book.match(fresh);
    if (row == null || row.login.raw == fresh.raw) {
      return false;
    }
    final old = row.login.refreshed;
    if (old != null &&
        (fresh.refreshed == null || fresh.refreshed!.isBefore(old))) {
      throw stale;
    }
    row.replace(fresh, 'Codex 同步');
    return true;
  }

  Future<void> activate(String id) async {
    final before = await snapshot();
    final target = book.byId(id).login.raw;
    if (before == target) {
      record(target);
      await vault.save(book.encode());
      return;
    }
    await replace(
      before,
      target,
      commit: () {
        book.undo = {'home': book.home, 'old': before, 'target': id};
      },
    );
  }

  /// A committed switch is undoable only while the expected target is active.
  Future<void> undo() async {
    final point = book.undo;
    if (point == null || point['home'] != book.home) throw externalWrite;
    final before = await snapshot();
    if (before == null ||
        book.match(Login.parse(before))?.id != point['target']) {
      throw externalWrite;
    }
    final old = point['old'] as String?;
    final saved = old == null ? null : book.match(Login.parse(old));
    await replace(
      before,
      saved?.login.raw ?? old,
      commit: () {
        book.undo = null;
      },
    );
  }

  Future<void> replace(
    String? before,
    String? next, {
    void Function()? commit,
    bool desktop = false,
    String? expected,
  }) async {
    if (book.journal != null) {
      throw recoveryNeeded;
    }
    final marker = <String, dynamic>{
      'kind': desktop ? 'desktop' : 'switch',
      'expected': expected,
      'before': before,
      'after': next,
      'home': book.home,
    };
    book.history.observe(
      before == null ? null : book.match(Login.parse(before))?.id,
      DateTime.now(),
    );
    record(null);
    book.journal = marker;
    await vault.save(book.encode());
    try {
      await home.install(vault.root, before, next);
      await checkpoint?.call();
      if (await home.stable() != next) {
        throw externalWrite;
      }
      if (desktop) {
        return;
      }
      commit?.call();
      record(next);
      book.journal = null;
      await vault.save(book.encode());
    } catch (_) {
      final original = Library.decode(await vault.read());
      await Transaction(vault, home, original).recover();
      rethrow;
    }
  }

  Future<void> recover({bool discardDesktopLogin = false}) async {
    final marker = book.journal;
    if (marker == null) {
      return;
    }
    if (marker['home'] != book.home ||
        !['desktop', 'switch'].contains(marker['kind']) ||
        !marker.containsKey('before') ||
        !marker.containsKey('after')) {
      throw invalid;
    }
    final before = marker['before'] as String?;
    final after = marker['after'] as String?;
    if (before != null) Login.parse(before);
    if (after != null) Login.parse(after);
    await home.stopped();
    final actual = await home.stable();
    if (actual != before) {
      if (actual != after) {
        if (marker['kind'] != 'desktop' ||
            !discardDesktopLogin ||
            actual == null) {
          throw externalWrite;
        }
        final newLogin = Login.parse(actual);
        if (before != null &&
            newLogin.identity == Login.parse(before).identity) {
          synchronize(book, newLogin);
          record(actual);
          book.journal = null;
          await vault.save(book.encode());
          return;
        }
      }
      await home.install(vault.root, actual, before);
    }
    record(before);
    book.journal = null;
    await vault.save(book.encode());
  }

  Future<void> startDesktop({String? expected}) async {
    if (expected != null) book.byId(expected);
    final before = await snapshot();
    await replace(before, null, desktop: true, expected: expected);
  }

  Future<void> finishDesktop(
    String name,
    String? expected, {
    required bool keep,
  }) async {
    final marker = book.journal;
    if (marker == null ||
        marker['kind'] != 'desktop' ||
        marker['home'] != book.home) {
      throw recoveryNeeded;
    }
    if (marker['expected'] != null && expected != marker['expected']) {
      throw mismatch;
    }
    await home.stopped();
    final raw = await home.stable();
    if (raw == null) {
      throw const Problem('尚未发现新的官方登录，请完成登录并退出 Codex');
    }
    final login = Login.parse(raw);
    final old = marker['before'] as String?;
    if (expected == null) {
      book.add(login, name, '桌面授权');
    } else {
      book.byId(expected).replace(login, '桌面授权');
    }
    if (!keep && (old == null || Login.parse(old).identity != login.identity)) {
      // Persist the new record before removing it from the active location.
      book.journal = {
        'kind': 'switch',
        'before': old,
        'after': raw,
        'home': book.home,
      };
      await vault.save(book.encode());
      await recover();
    } else {
      if (await home.stable() != raw) {
        throw externalWrite;
      }
      if (old == null || Login.parse(old).identity != login.identity) {
        book.undo = {
          'home': book.home,
          'old': old,
          'target': book.match(login)!.id,
        };
      }
      record(raw);
      book.journal = null;
      await vault.save(book.encode());
    }
  }
}

Future<T> inHome<T>(
  Directory data,
  CodexHome home,
  Future<T> Function() run,
) async {
  await home.verify(data);
  return withFileLock(home.dir, run);
}
