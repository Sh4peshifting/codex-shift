import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../features/vault/envelope.dart';

class SystemKeys implements KeyStore {
  static const _store = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  @override
  Future<String?> read(String id) => _store.read(key: 'codex_shift_v1_$id');

  @override
  Future<void> store(String id, String key) =>
      _store.write(key: 'codex_shift_v1_$id', value: key);

  @override
  Future<void> remove(String id) => _store.delete(key: 'codex_shift_v1_$id');
}
