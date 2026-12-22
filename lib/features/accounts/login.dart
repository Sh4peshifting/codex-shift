import 'dart:convert';

import '../../platform/private_files.dart';
import '../usage/history.dart';
import '../vault/envelope.dart';

const badLogin = Problem('仅支持完整的个人 ChatGPT 登录文件，身份或格式无法确认');
const mismatch = Problem('用户或工作区不一致，未覆盖原账号');

String requiredText(dynamic value) {
  if (value is! String || value.trim().isEmpty) {
    throw badLogin;
  }
  return value;
}

/// Claims are local hints, never proof of authentication.
Json _claims(String token) {
  final parts = token.split('.');
  if (parts.length != 3 || parts.any((part) => part.isEmpty)) {
    throw badLogin;
  }
  return jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      )
      as Json;
}

class Login {
  Login._(
    this.raw,
    this.identity,
    this.mask,
    this.email,
    this.workspace,
    this.plan,
    this.expiry,
    this.refreshed,
  );
  final String raw;
  final (String, String) identity;
  final String mask, email, workspace, plan;
  final DateTime? expiry, refreshed;

  bool get needsCheck => expiry == null || !expiry!.isAfter(DateTime.now());

  factory Login.parse(String raw) {
    try {
      final json = jsonDecode(raw) as Json;
      if (utf8.encode(raw).length > 1024 * 1024 ||
          ![null, 'chatgpt'].contains(json['auth_mode']) ||
          [
            'OPENAI_API_KEY',
            'openai_api_key',
            'agent_identity',
            'personal_access_token',
            'bedrock_api_key',
            'bedrock_access_keys',
          ].any((k) => json[k] != null)) {
        throw badLogin;
      }
      final tokens = json['tokens'] as Json;
      final id = _claims(requiredText(tokens['id_token']));
      final access = requiredText(tokens['access_token']);
      requiredText(tokens['refresh_token']);
      final auth = id['https://api.openai.com/auth'] as Json;
      final user = requiredText(auth['chatgpt_user_id'] ?? id['sub']);
      final workspace = requiredText(
        auth['chatgpt_account_id'] ?? tokens['account_id'],
      );
      if (tokens['account_id'] != null && tokens['account_id'] != workspace) {
        throw badLogin;
      }
      final email = id['email'];
      final masked =
          email is String && RegExp(r'^[a-zA-Z0-9].*@[^@]+$').hasMatch(email)
          ? '${email[0]}•••@•••'
          : '个人账号';
      final plan = auth['chatgpt_plan_type'];
      final label =
          const [
            'free',
            'plus',
            'pro',
            'team',
            'business',
            'enterprise',
            'edu',
          ].contains(plan)
          ? plan as String
          : 'ChatGPT';
      DateTime? expires;
      if (access.split('.').length == 3) {
        final claims = _claims(access);
        final a = claims['https://api.openai.com/auth'];
        if (a is Map &&
            ((a['chatgpt_account_id'] != null &&
                    a['chatgpt_account_id'] != workspace) ||
                (a['chatgpt_user_id'] != null &&
                    auth['chatgpt_user_id'] != null &&
                    a['chatgpt_user_id'] != user))) {
          throw badLogin;
        }
        if (claims['exp'] is int) {
          expires = DateTime.fromMillisecondsSinceEpoch(claims['exp'] * 1000);
        }
      }
      final stamp = json['last_refresh'];
      final suffix = RegExp(r'[a-zA-Z0-9]{4}$').firstMatch(workspace)?.group(0);
      return Login._(
        raw,
        (user, workspace),
        masked,
        email is String && email.contains('@') ? email : '邮箱未知',
        '工作区 •••${suffix ?? ''}',
        label,
        expires,
        stamp is String ? DateTime.tryParse(stamp) : null,
      );
    } catch (_) {
      throw badLogin;
    }
  }
}

class AccountEntry {
  AccountEntry(this.id, this.name, this.login, this.updated, this.source);
  final String id;
  String name;
  Login login;
  DateTime updated;
  String source;

  Json encode() => {
    'id': id,
    'name': name,
    'file': login.raw,
    'updated': updated.toUtc().toIso8601String(),
    'source': source,
  };
  factory AccountEntry.read(Json row) {
    final id = requiredText(row['id']);
    if (!RegExp(r'^[a-zA-Z0-9_-]{24}$').hasMatch(id)) {
      throw invalid;
    }
    return AccountEntry(
      id,
      requiredText(row['name']),
      Login.parse(row['file']),
      DateTime.parse(row['updated']),
      requiredText(row['source']),
    );
  }
  void replace(Login next, String origin) {
    if (login.identity != next.identity) {
      throw mismatch;
    }
    login = next;
    updated = DateTime.now();
    source = origin;
  }
}

class Library {
  Library(this.rows, this.home, this.journal);
  final List<AccountEntry> rows;
  String? home;
  Json? journal;
  Json? undo;
  UsageHistory history = UsageHistory();
  factory Library.decode(Json json) {
    if (!json.keys.toSet().containsAll(['accounts', 'home', 'journal'])) {
      throw invalid;
    }
    final rows = (json['accounts'] as List)
        .map((e) => AccountEntry.read(e))
        .toList();
    if (rows.map((e) => e.id).toSet().length != rows.length ||
        rows.map((e) => e.login.identity).toSet().length != rows.length) {
      throw invalid;
    }
    final book = Library(rows, json['home'], json['journal']);
    book.history = UsageHistory.decode(json['usage']);
    book.undo = json['undo'];
    if (book.undo case final Json undo) {
      if (undo['home'] is! String ||
          undo['target'] is! String ||
          !undo.containsKey('old')) {
        throw invalid;
      }
      if (undo['old'] != null) Login.parse(undo['old']);
    }
    return book;
  }
  Json encode() => {
    'accounts': rows.map((r) => r.encode()).toList(),
    'home': home,
    'journal': journal,
    'undo': undo,
    'usage': history.encode(),
  };
  AccountEntry? match(Login? login) =>
      rows.where((r) => r.login.identity == login?.identity).firstOrNull;
  AccountEntry byId(String id) =>
      rows.firstWhere((r) => r.id == id, orElse: () => throw changed);
  String alias(String value, [String? id]) {
    final name = value.trim();
    if (name.isEmpty ||
        name.runes.length > 32 ||
        name.contains(RegExp(r'[\x00-\x1F]')) ||
        rows.any((r) => r.name == name && r.id != id)) {
      throw const Problem('请选择未使用的别名（1 至 32 个字符）');
    }
    return name;
  }

  AccountEntry add(Login login, String name, String source) {
    if (match(login) != null) {
      throw const Problem('此账号已保存，请在详情中更新登录文件');
    }
    final row = AccountEntry(
      randomId(),
      alias(name),
      login,
      DateTime.now(),
      source,
    );
    rows.add(row);
    return row;
  }
}
