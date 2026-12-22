import 'package:flutter/material.dart';

import '../../app/design.dart';
import '../accounts/manager.dart';
import '../accounts/vault_dialogs.dart';
import '../accounts/workspace.dart';
import 'preferences.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage(this.settings, this.accounts, {this.manager, super.key});
  final Manager? manager;
  final Preferences settings;
  final Workspace accounts;

  Future<void> clear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('清空演示账号？'),
        content: const Text('将移除全部演示账号，包括当前演示账号。'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) accounts.clear();
  }

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      const PageTitle('设置'),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('外观', style: context.type.titleMedium),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (mode, label, icon) in const [
                  (ThemeMode.system, '跟随系统', Icons.desktop_windows_outlined),
                  (ThemeMode.light, '浅色', Icons.light_mode_outlined),
                  (ThemeMode.dark, '深色', Icons.dark_mode_outlined),
                ])
                  ChoiceChip(
                    avatar: Icon(icon, size: 18),
                    label: Text(label),
                    showCheckmark: false,
                    selected: settings.theme == mode,
                    onSelected: (_) => settings.update(mode: mode),
                  ),
              ],
            ),
            const Divider(height: 36),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('关闭窗口后留在托盘'),
              subtitle: settings.trayAvailable
                  ? null
                  : const Text('托盘不可用，关闭窗口将退出'),
              value: settings.trayAvailable && settings.keepInTray,
              onChanged: settings.trayAvailable
                  ? (v) => settings.update(tray: v)
                  : null,
            ),
            if (settings.temporary)
              Text(
                '设置无法写入，仅本次运行有效。可通过 --data-dir 指定目录。',
                style: TextStyle(color: context.colors.error),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      if (manager != null)
        VaultSettings(manager!)
      else
        Panel(
          child: ListenableBuilder(
            listenable: accounts,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('演示数据', style: context.type.titleMedium),
                const SizedBox(height: 8),
                Text(
                  '演示账号在退出后清空，不影响 Codex 的登录和聊天记录。',
                  style: TextStyle(color: context.muted),
                ),
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: accounts.profiles.isEmpty
                      ? null
                      : () => clear(context),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('清空演示账号'),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
