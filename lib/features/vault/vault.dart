import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../platform/private_files.dart';
import 'envelope.dart';

/// One authenticated snapshot includes the recovery journal. Replacing that
/// snapshot is the commit point for both ordinary edits and mode changes.
class Vault {
  Vault(this.root, this.keys);
  final Directory root;
  final KeyStore keys;
  late final Directory folder = Directory(p.join(root.path, 'shift-vault'));
  late final File _file = File(p.join(folder.path, 'vault.json'));
  late final File _prior = File(p.join(folder.path, 'prior.json'));
  Envelope? _session;
  String? _version;
  String? _path;
  bool _busy = false;

  StorageMode? get mode => _session?.mode;
  void lock() {
    _session = null;
    _version = null;
  }

  Future<String?> _read(File f) => readSmall(f, limit: 32 << 20);
  Future<StorageMode?> inspect() async {
    if (!await folder.exists()) {
      return null;
    }
    if (await FileSystemEntity.isLink(folder.path)) {
      throw unsafe;
    }
    final raw = await _read(_file);
    if (raw == null) {
      if (await _prior.exists()) {
        throw invalid;
      }
      return null;
    }
    return Envelope.inspect(jsonDecode(raw));
  }

  Future<T> exclusive<T>(Future<T> Function() task) async {
    if (_busy) {
      throw const Problem('凭证库正在使用中');
    }
    _busy = true;
    try {
      if (await FileSystemEntity.isLink(root.path)) {
        throw unsafe;
      }
      if (!await root.exists()) {
        await root.create(recursive: true);
        await protect(root);
      }
      await canonical(root);
      if (await FileSystemEntity.isLink(folder.path)) {
        throw unsafe;
      }
      if (!await folder.exists()) await folder.create();
      final location = await canonical(folder);
      if (_path == null) {
        await protect(folder);
        _path = location;
      } else if (_path != location) {
        throw unsafe;
      }
      return await withFileLock(folder, () async {
        if (_session != null && await _read(_file) != _version) {
          lock();
          throw changed;
        }
        return task();
      });
    } finally {
      _busy = false;
    }
  }

  Future<Json> unlock([String? password, StorageMode? expected]) async {
    final raw = await _read(_file);
    if (raw == null) {
      throw invalid;
    }
    final frame = jsonDecode(raw) as Json;
    if (expected != null && Envelope.inspect(frame) != expected) {
      throw changed;
    }
    final session = await Envelope.unlock(keys, frame, password);
    final state = await session.decode(frame);
    _session = session;
    _version = raw;
    return state;
  }

  Future<Json> read() async {
    final session = _session;
    if (session == null || _version == null) {
      throw locked;
    }
    return session.decode(jsonDecode(_version!));
  }

  Future<void> _verifySystemKey() async {
    if (mode != StorageMode.system) return;
    try {
      final frame = jsonDecode(_version!) as Json;
      final current = await Envelope.unlock(keys, frame, null);
      await current.decode(frame);
    } catch (_) {
      lock();
      throw locked;
    }
  }

  Future<void> _commit(
    Envelope session,
    Json state, {
    bool verifyKey = false,
    String? password,
  }) async {
    if (!_busy) {
      throw locked;
    }
    await _verifySystemKey();
    final raw = await session.encode(state);
    if (utf8.encode(raw).length > 32 << 20) {
      throw const Problem('凭证库空间不足');
    }
    final frame = jsonDecode(raw) as Json;
    final check = verifyKey
        ? await Envelope.unlock(keys, frame, password)
        : session;
    if (jsonEncode(await check.decode(frame)) != jsonEncode(state)) {
      throw invalid;
    }
    await replaceFile(_file, _version, raw, protectedParent: true);
    _version = raw;
    _session = check;
  }

  Future<void> save(Json state) => _commit(_session!, state);

  Future<void> configure(
    StorageMode mode, {
    String? password,
    bool confirmed = false,
  }) async {
    if (!_busy || await _read(_file) != _version) {
      throw locked;
    }
    if (await _prior.exists()) {
      throw const Problem('请先处理上一次转换保留的旧库');
    }
    final body = _session == null
        ? <String, dynamic>{'accounts': [], 'home': null, 'journal': null}
        : await read();
    if (body['journal'] != null) {
      throw const Problem('请先恢复未完成的切换');
    }
    await _verifySystemKey();
    final next = await Envelope.create(
      keys,
      mode,
      password: password,
      confirmed: confirmed,
    );
    if (_version != null) {
      await replaceFile(_prior, null, _version, protectedParent: true);
    }
    await _commit(next, body, verifyKey: true, password: password);
  }

  Future<StorageMode?> previous() async {
    final old = await _read(_prior);
    return old == null ? null : Envelope.inspect(jsonDecode(old));
  }

  Future<void> discardPrevious() async {
    if (!_busy || _session == null || await _read(_file) != _version) {
      throw locked;
    }
    await _verifySystemKey();
    final old = await _read(_prior);
    if (old == null) {
      return;
    }
    final frame = jsonDecode(old) as Json;
    final kind = Envelope.inspect(frame);
    final id = frame['header']['id'] as String;
    if (kind == StorageMode.system && id != _session!.id) await keys.remove(id);
    await _prior.delete();
  }
}
