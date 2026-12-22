import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../app/design.dart';
import '../vault/envelope.dart';
import 'manager.dart';

Future<bool> confirm(
  BuildContext context,
  String title,
  String detail,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: SizedBox(width: 400, child: Text(detail)),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

Future<String?> prompt(
  BuildContext context,
  String title, {
  String? initial,
  bool secret = false,
  bool twice = false,
}) async {
  final key = GlobalKey<FormState>();
  String value = initial ?? '';
  return showDialog<String>(
    context: context,
    builder: (dialog) {
      void submit() {
        if (key.currentState!.validate()) Navigator.pop(dialog, value);
      }

      return AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 360,
          child: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  autofocus: true,
                  initialValue: value,
                  obscureText: secret,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: secret ? '密码' : '账号别名',
                    helperText: twice ? '至少 10 个字符，忘记后无法找回。' : null,
                  ),
                  validator: (v) =>
                      v == null ||
                          v.trim().isEmpty ||
                          (twice && v.trim().length < 10)
                      ? '请输入有效内容'
                      : null,
                  onChanged: (v) => value = v,
                  onFieldSubmitted: twice ? null : (_) => submit(),
                ),
                if (twice)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: TextFormField(
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(labelText: '再次输入密码'),
                      validator: (v) => v != value ? '两次输入不一致' : null,
                      onFieldSubmitted: (_) => submit(),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FilledButton(onPressed: submit, child: const Text('确定')),
        ],
      );
    },
  );
}

Future<bool> configure(BuildContext context, Manager manager) async {
  final choice = await showDialog<StorageMode>(
    context: context,
    builder: (dialog) => SimpleDialog(
      title: const Text('凭证保存模式'),
      children: [
        for (final (kind, icon, description) in const [
          (StorageMode.system, Icons.shield_outlined, '推荐 · 绑定当前系统用户'),
          (StorageMode.password, Icons.password_rounded, '跨设备使用，启动时需要密码'),
          (StorageMode.plain, Icons.warning_amber_rounded, '任何能读取目录的人都能使用账号'),
        ])
          ListTile(
            leading: Icon(icon),
            title: Text(kind.label),
            subtitle: Text(description),
            onTap: () => Navigator.pop(dialog, kind),
          ),
      ],
    ),
  );
  if (choice == null || !context.mounted) {
    return false;
  }
  String? password;
  if (choice == StorageMode.password) {
    password = await prompt(context, '设置凭证库密码', secret: true, twice: true);
    if (password == null) {
      return false;
    }
  }
  if (choice == StorageMode.plain) {
    if (!context.mounted ||
        !await confirm(
          context,
          '确认明文保存？',
          '所有账号的登录凭证和恢复副本都将以明文保存，包括切换前临时备份的当前登录。任何能读取这些文件的人都可能使用对应账号。',
          '确认明文保存',
        )) {
      return false;
    }
  }
  final result = await manager.configure(
    choice,
    password: password,
    confirmed: choice == StorageMode.plain,
  );
  if (result && context.mounted && manager.previous != null) {
    await cleanPrior(context, manager);
  }
  return result;
}

Future<void> cleanPrior(BuildContext context, Manager m) async {
  final plain = m.previous == StorageMode.plain;
  if (await confirm(
    context,
    '清理旧凭证库？',
    plain
        ? '旧库 shift-vault/prior.json 仍为明文。删除后请检查自行复制的明文备份。'
        : '将删除 shift-vault/prior.json 和对应的旧系统密钥。取消会保留旧副本。',
    '删除旧库',
  )) {
    await m.removePrevious();
  }
}

Future<void> chooseHome(BuildContext context, Manager m) async {
  if (!await confirm(
    context,
    '连接 Codex 状态目录',
    '请选择自己的 CODEX_HOME。仅在明确使用 file 模式、没有组织限制或其他配置覆盖时连接。连接后将监听当前登录，并同步已添加的账号。',
    '选择目录',
  )) {
    return;
  }
  try {
    final path = await getDirectoryPath(confirmButtonText: '连接');
    if (path != null) await m.bind(path);
  } catch (_) {
    if (context.mounted) notice(context, '无法打开目录选择器');
  }
}

class VaultSettings extends StatelessWidget {
  const VaultSettings(this.manager, {super.key});
  final Manager manager;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: manager,
    builder: (context, _) {
      final m = manager;
      final canEdit = m.opened && !m.busy && !m.recovering;
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('凭证库', style: context.type.titleMedium),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock_outline),
              title: Text(m.mode?.label ?? '尚未创建'),
              subtitle: m.opened ? null : const Text('请在账号页创建或解锁'),
              trailing: TextButton(
                onPressed: canEdit && m.previous == null
                    ? () => configure(context, m)
                    : null,
                child: const Text('更改'),
              ),
            ),
            if (m.previous != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('旧库 · ${m.previous!.label}'),
                subtitle: const Text('shift-vault/prior.json'),
                trailing: TextButton(
                  onPressed: canEdit ? () => cleanPrior(context, m) : null,
                  child: const Text('清理'),
                ),
              ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.folder_outlined),
              title: const Text('Codex 状态目录'),
              subtitle: Text(
                m.folder ?? '未连接',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: TextButton(
                onPressed: m.opened && !m.busy
                    ? () => chooseHome(context, m)
                    : null,
                child: const Text('选择'),
              ),
            ),
            if (m.error != null)
              Text(m.error!, style: TextStyle(color: context.colors.error)),
          ],
        ),
      );
    },
  );
}
