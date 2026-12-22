import 'dart:convert';

import 'package:codex_shift/features/vault/envelope.dart';

class MemoryKeys implements KeyStore {
  final entries = <String, String>{};
  @override
  Future<void> store(String id, String key) async {
    entries[id] = key;
  }

  @override
  Future<String?> read(String id) async => entries[id];
  @override
  Future<void> remove(String id) async {
    entries.remove(id);
  }
}

String synthetic(
  String who, {
  String space = 'fixture-space',
  int generation = 1,
  int expiry = 2000000000,
}) {
  String jwt(Json claims) =>
      'fixture.${base64Url.encode(utf8.encode(jsonEncode(claims)))}.test';
  return jsonEncode({
    'auth_mode': 'chatgpt',
    'extra': true,
    'last_refresh': DateTime.utc(2026, 1, generation).toIso8601String(),
    'tokens': {
      'id_token': jwt({
        'email': '$who@example.invalid',
        'https://api.openai.com/auth': {
          'chatgpt_user_id': who,
          'chatgpt_account_id': space,
        },
      }),
      'account_id': space,
      'access_token': jwt({'exp': expiry}),
      'refresh_token': 'synthetic-$generation',
    },
  });
}
