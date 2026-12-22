import 'dart:convert';
import 'dart:isolate';

import 'package:cryptography/cryptography.dart';

import '../../platform/private_files.dart';

typedef Json = Map<String, dynamic>;

enum StorageMode {
  system('系统密钥加密'),
  password('自定义密码加密'),
  plain('明文保存');

  const StorageMode(this.label);
  final String label;
}

abstract interface class KeyStore {
  Future<void> store(String id, String key);
  Future<String?> read(String id);
  Future<void> remove(String id);
}

const locked = Problem('无法解锁，请检查密码、系统密钥和凭证库完整性');
const invalid = Problem('凭证库格式不受支持或已损坏，已停止写入');

Future<SecretKey> _derive(String password, List<int> salt) async {
  final bytes = await Isolate.run(() async {
    final argon = Argon2id(
      memory: 19456,
      iterations: 2,
      parallelism: 1,
      hashLength: 32,
    );
    final key = await argon.deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
    return key.extractBytes();
  });
  return SecretKey(bytes);
}

final _aes = AesGcm.with256bits();

Future<String> _seal(List<int> value, SecretKey key, String context) async {
  final box = await _aes.encrypt(
    value,
    secretKey: key,
    aad: utf8.encode(context),
  );
  return base64Encode(box.concatenation());
}

Future<List<int>> _open(String value, SecretKey key, String context) {
  final box = SecretBox.fromConcatenation(
    base64Decode(value),
    nonceLength: 12,
    macLength: 16,
  );
  return _aes.decrypt(box, secretKey: key, aad: utf8.encode(context));
}

class Envelope {
  Envelope._(this.header, this._master);
  final Json header;
  final SecretKey? _master;
  StorageMode get mode => StorageMode.values.byName(header['mode']);
  String get id => header['id'];
  static const _kdf = 'argon2id-m19456-t2-p1';
  static StorageMode inspect(Json frame) {
    final h = frame['header'];
    if (h is! Json ||
        h['format'] != 'shift/1' ||
        h['id'] is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{24}$').hasMatch(h['id'])) {
      throw invalid;
    }
    final mode = StorageMode.values
        .where((m) => m.name == h['mode'])
        .firstOrNull;
    if (mode == null || frame.length != 2) {
      throw invalid;
    }
    if (mode == StorageMode.plain) {
      if (h.length != 3 || frame['plain'] is! Json) {
        throw invalid;
      }
    } else {
      if (frame['encrypted'] is! String) {
        throw invalid;
      }
      if (mode == StorageMode.system && h.length != 3) {
        throw invalid;
      }
      if (mode == StorageMode.password &&
          (h.length != 6 ||
              h['kdf'] != _kdf ||
              h['wrapped'] is! String ||
              h['salt'] is! String ||
              base64Decode(h['salt']).length != 16)) {
        throw invalid;
      }
    }
    return mode;
  }

  static Future<Envelope> create(
    KeyStore keys,
    StorageMode mode, {
    String? password,
    bool confirmed = false,
  }) async {
    final id = randomId();
    final h = <String, dynamic>{
      'format': 'shift/1',
      'id': id,
      'mode': mode.name,
    };
    if (mode == StorageMode.plain) {
      if (!confirmed) {
        throw const Problem('明文保存须单独确认');
      }
      return Envelope._(h, null);
    }
    final master = randomBytes(32);
    if (mode == StorageMode.system) {
      if (await keys.read(id) != null) {
        throw locked;
      }
      await keys.store(id, base64Encode(master));
      if (await keys.read(id) != base64Encode(master)) {
        throw locked;
      }
    } else {
      if (password == null || password.trim().length < 10) {
        throw const Problem('密码至少需要 10 个字符');
      }
      final salt = randomBytes(16);
      final kek = await _derive(password, salt);
      h.addAll({
        'salt': base64Encode(salt),
        'kdf': _kdf,
        'wrapped': await _seal(master, kek, 'shift/1/key/$id'),
      });
    }
    return Envelope._(h, SecretKey(master));
  }

  static Future<Envelope> unlock(
    KeyStore keys,
    Json frame,
    String? password,
  ) async {
    final mode = inspect(frame);
    final h = frame['header'] as Json;
    if (mode == StorageMode.plain) {
      return Envelope._(h, null);
    }
    try {
      final id = h['id'] as String;
      final bytes = mode == StorageMode.system
          ? base64Decode((await keys.read(id))!)
          : await _open(
              h['wrapped'],
              await _derive(password!, base64Decode(h['salt'])),
              'shift/1/key/$id',
            );
      if (bytes.length != 32) {
        throw locked;
      }
      return Envelope._(h, SecretKey(bytes));
    } catch (_) {
      throw locked;
    }
  }

  Future<String> encode(Json body) async {
    if (mode == StorageMode.plain) {
      return jsonEncode({'header': header, 'plain': body});
    }
    final value = await _seal(
      utf8.encode(jsonEncode(body)),
      _master!,
      jsonEncode(header),
    );
    return jsonEncode({'header': header, 'encrypted': value});
  }

  Future<Json> decode(Json frame) async {
    if (inspect(frame) != mode ||
        jsonEncode(frame['header']) != jsonEncode(header)) {
      throw locked;
    }
    if (mode == StorageMode.plain) {
      return frame['plain'] as Json;
    }
    try {
      final bytes = await _open(
        frame['encrypted'],
        _master!,
        jsonEncode(header),
      );
      return jsonDecode(utf8.decode(bytes)) as Json;
    } catch (_) {
      throw locked;
    }
  }
}
