import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../app/design.dart';
import '../vault/envelope.dart';
import 'accounts_page.dart';
import 'manager.dart';
import 'vault_dialogs.dart';
import 'workspace.dart';

enum _Source { current, file, cli, desktop }

class VaultPage extends StatefulWidget {
  const VaultPage(this.manager, {super.key});
  final Manager manager;
  @override
  State<VaultPage> createState() => _VaultPageState();
}

class _VaultPageState extends State<VaultPage> with WidgetsBindingObserver {
  Manager get m => widget.manager;
  String? selected;
  bool deciding = false;

  @override
  void initState() {
    super.initState();
    m.requestSwitch = switchTo;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    m.requestSwitch = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        m.opened &&
        m.folder != null &&
        !m.recovering) {
      m.sync(quiet: true);
    }
  }

  Future<void> unlock() async {
    String? password;
    if (m.mode == StorageMode.password) {
      password = await prompt(context, '解锁凭证库', secret: true);
      if (password == null) {
        return;
      }
    }
    await m.unlock(password);
  }

  Future<bool> ensureHome() async {
    if (m.folder == null) await chooseHome(context, m);
    return mounted && m.folder != null;
  }

  Future<void> switchTo(AccountView item) async {
    if (deciding || m.busy || m.recovering || item.active) {
      return;
    }
    deciding = true;
    try {
      if (!await ensureHome() || !mounted) {
        return;
      }
      final ok = await confirm(
        context,
        '切换至「${item.name}」？',
        '${item.pending ? '登录有效性待验证，可在详情重新授权。\n' : ''}请先保存工作，退出 Codex 桌面端、CLI 和相关扩展。切换完成后重新打开 Codex。',
        '已退出，切换',
      );
      if (ok && await m.activate(item.id) && mounted) {
        setState(() => selected = item.id);
        notice(context, '登录文件已切换，请重新打开 Codex');
      }
    } finally {
      deciding = false;
    }
  }

  Future<void> add([AccountView? target]) async {
    if (m.mode == null && !await configure(context, m)) {
      return;
    }
    if (!mounted || !m.opened) {
      return;
    }
    final source = await showDialog<_Source>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(target == null ? '添加账号' : '更新「${target.name}」'),
        children: [
          for (final (kind, title, icon) in [
            if (target == null)
              (_Source.current, '保存当前登录', Icons.person_pin_outlined),
            (_Source.file, '导入 auth.json', Icons.file_open_outlined),
            if (!Platform.isMacOS)
              (_Source.cli, 'Codex CLI 官方登录', Icons.terminal),
            (_Source.desktop, 'Codex 桌面授权', Icons.desktop_windows_outlined),
          ])
            ListTile(
              leading: Icon(icon),
              title: Text(title),
              onTap: () => Navigator.pop(dialog, kind),
            ),
        ],
      ),
    );
    if (source == null || !mounted) {
      return;
    }
    if (source == _Source.desktop || source == _Source.current) {
      if (!await ensureHome() || !mounted) {
        return;
      }
    }
    if (source == _Source.desktop) {
      if (await confirm(
        context,
        '开始桌面授权？',
        '请退出所有 Codex 进程。将按当前保存模式备份原登录并临时移走认证文件。随后请手动打开官方桌面端完成登录。',
        '已退出，开始',
      )) {
        await m.startDesktop(expected: target?.id);
      }
      return;
    }
    final alias = target?.name ?? await prompt(context, '添加账号');
    if (alias == null || !mounted) {
      return;
    }
    if (source == _Source.current) {
      await m.saveCurrent(alias);
      return;
    }
    final cli = source == _Source.cli;
    if (target != null &&
        !await confirm(
          context,
          '更新「$alias」的凭证？',
          '只接受相同用户和工作区。若为当前账号，将替换当前登录文件，请先退出所有 Codex 进程。',
          '继续',
        )) {
      return;
    }
    if (cli &&
        (!mounted ||
            !await confirm(
              context,
              '选择可信的官方 Codex CLI',
              '请选择已安装的 codex 可执行文件。它将在独立临时目录运行 login 并打开官方授权页面。',
              '选择程序',
            ))) {
      return;
    }
    XFile? file;
    try {
      file = await openFile(
        acceptedTypeGroups: cli
            ? const []
            : const [
                XTypeGroup(label: 'Codex', extensions: ['json']),
              ],
      );
    } catch (_) {
      if (mounted) notice(context, '文件选择器不可用');
      return;
    }
    if (file == null || !mounted) {
      return;
    }
    final ok = cli
        ? await m.login(file.path, alias, expected: target?.id)
        : await m.importFile(file.path, alias, expected: target?.id);
    if (!mounted || !ok) {
      return;
    }
    final item = m.rows.where((r) => r.name == alias.trim()).firstOrNull;
    if (item != null) {
      setState(() => selected = item.id);
      if (!item.active &&
          target == null &&
          await confirm(
            context,
            '账号已保存',
            '要立即使用「${item.name}」吗？取消将保留当前登录。',
            '立即使用',
          ) &&
          mounted) {
        await switchTo(item);
      }
    }
  }

  Future<void> finish() async {
    final id =
        m.expectedLogin ??
        await showDialog<String>(
          context: context,
          builder: (dialog) => SimpleDialog(
            title: const Text('保存桌面登录'),
            children: [
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('作为新账号添加'),
                onTap: () => Navigator.pop(dialog, ''),
              ),
              for (final account in m.rows)
                ListTile(
                  leading: const Icon(Icons.refresh_rounded),
                  title: Text('重新授权 · ${account.name}'),
                  onTap: () => Navigator.pop(dialog, account.id),
                ),
            ],
          ),
        );
    if (!mounted || id == null) {
      return;
    }
    final alias = id.isEmpty ? await prompt(context, '添加账号') : '';
    if (!mounted || alias == null) {
      return;
    }
    final keep = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('授权完成后使用哪个账号？'),
        content: const Text('请确保已完成官方登录，并退出所有 Codex 进程。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('恢复原账号'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('保留新登录'),
          ),
        ],
      ),
    );
    if (keep != null) {
      await m.finishDesktop(alias, id.isEmpty ? null : id, keep);
    }
  }

  Future<void> remove(AccountView item) async {
    if (await confirm(
      context,
      '删除「${item.name}」？',
      '仅删除凭证库内的此条记录。导入源文件和本地聊天记录不会更改。',
      '删除',
    )) {
      if (await m.remove(item.id) && mounted) setState(() => selected = null);
    }
  }

  Future<void> rename(AccountView item) async {
    final name = await prompt(context, '修改别名', initial: item.name);
    if (name != null) await m.rename(item.id, name);
  }

  Widget recovery() => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(m.desktop ? '等待桌面授权' : '切换中断', style: context.type.titleLarge),
        const SizedBox(height: 12),
        Text(
          m.desktop
              ? '打开官方 Codex 桌面端登录，然后退出所有 Codex 进程，回到此处保存。'
              : '关闭所有 Codex 进程后恢复原登录。若文件已被其他程序修改，将暂停恢复。',
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          children: [
            if (m.desktop)
              FilledButton(onPressed: finish, child: const Text('已登录并退出')),
            OutlinedButton(
              onPressed: () async {
                if (!m.desktop ||
                    await confirm(
                      context,
                      '取消桌面授权？',
                      '将放弃本次未保存的新登录并恢复原账号。若为同一账号，将保留最新登录。',
                      '恢复原账号',
                    )) {
                  await m.restore(discard: m.desktop);
                }
              },
              child: Text(m.desktop ? '取消授权' : '恢复原登录'),
            ),
          ],
        ),
      ],
    ),
  );

  Widget detail(AccountView item) {
    final expiry = item.expiry;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(item.name, style: context.type.titleLarge),
              IconButton(
                tooltip: '修改别名',
                onPressed: () => rename(item),
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
          IdentityLabel(item, key: ValueKey(item.id)),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Tag(item.plan),
              Tag(
                item.pending ? '待验证' : '已保存',
                color: item.pending ? context.colors.tertiary : context.good,
              ),
              if (item.active) Tag('当前', color: context.good),
            ],
          ),
          const Divider(height: 36),
          for (final sample in m.usage(item.id)) ...[
            Meter('${sample.limit} · ${sample.duration}已用', sample.percent),
            const SizedBox(height: 6),
            Text('用量更新  ${sample.at.toString().split('.').first}'),
            if (sample.reset != null)
              Text(
                '${sample.reset!.isAfter(DateTime.now()) ? '重置' : '已过期'}  ${sample.reset.toString().split('.').first}',
              ),
            const SizedBox(height: 16),
          ],
          Text('来源  ${item.source}'),
          Text('更新时间  ${item.updated.toString().split('.').first}'),
          Text('访问令牌到期  ${expiry?.toString().split('.').first ?? '未知'}'),
          const SizedBox(height: 24),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              if (!item.active)
                FilledButton.icon(
                  onPressed: () => switchTo(item),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('切换账号'),
                ),
              OutlinedButton(
                onPressed: () => add(item),
                child: const Text('更新或重新授权'),
              ),
              if (!item.active)
                IconButton(
                  tooltip: '删除账号',
                  onPressed: () => remove(item),
                  icon: Icon(Icons.delete_outline, color: context.colors.error),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget accounts(bool wide) {
    final chosen = m.rows.where((r) => r.id == selected).firstOrNull;
    final list = Panel(
      padding: 8,
      child: Column(
        children: [
          for (final item in m.rows)
            ListTile(
              selected: wide && item.id == (chosen ?? m.rows.first).id,
              selectedTileColor: context.colors.primary.withValues(alpha: .08),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              leading: CircleAvatar(child: Text(item.name.characters.first)),
              title: Text(item.name, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                item.pending ? '待验证' : item.workspace,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => setState(() => selected = item.id),
              trailing: item.active
                  ? Tag('当前', color: context.good)
                  : IconButton(
                      tooltip: '切换至 ${item.name}',
                      onPressed: () => switchTo(item),
                      icon: const Icon(Icons.swap_horiz_rounded),
                    ),
            ),
        ],
      ),
    );
    if (!wide) {
      if (chosen == null) {
        return list;
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => selected = null),
              label: const Text('账号列表'),
              icon: const Icon(Icons.arrow_back),
            ),
          ),
          detail(chosen),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 4, child: list),
        const SizedBox(width: 18),
        Expanded(flex: 6, child: detail(chosen ?? m.rows.first)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: m,
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) {
        final ready = m.opened && !m.recovering;
        final wide =
            box.maxWidth >= 730 &&
            MediaQuery.textScalerOf(context).scale(14) < 20;
        return ListView(
          children: [
            PageTitle(
              '账号管理',
              action: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (ready && m.canUndo)
                    IconButton(
                      tooltip: '撤销上次切换',
                      icon: const Icon(Icons.undo_rounded),
                      onPressed: m.busy
                          ? null
                          : () async {
                              if (await confirm(
                                context,
                                '撤销上次切换？',
                                '请先退出所有 Codex 进程。恢复切换前的登录或未登录状态。',
                                '已退出，恢复',
                              )) {
                                await m.undo();
                              }
                            },
                    ),
                  if (ready && m.folder != null)
                    IconButton(
                      tooltip: '同步当前登录',
                      onPressed: m.busy ? null : () => m.sync(),
                      icon: const Icon(Icons.sync),
                    ),
                  if (m.opened)
                    IconButton(
                      tooltip: '锁定凭证库',
                      onPressed: m.busy ? null : m.lock,
                      icon: const Icon(Icons.lock_outline),
                    ),
                  if (ready && m.rows.isNotEmpty)
                    FilledButton.icon(
                      onPressed: m.busy ? null : () => add(),
                      icon: const Icon(Icons.add),
                      label: const Text('添加账号'),
                    ),
                ],
              ),
            ),
            if (m.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  m.error!,
                  style: TextStyle(color: context.colors.error),
                ),
              ),
            if (m.operation != null) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 12),
              Text(m.operation!),
              if (m.authorizing)
                TextButton(onPressed: m.cancel, child: const Text('取消授权')),
              const SizedBox(height: 16),
            ],
            AbsorbPointer(
              absorbing: m.busy,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (m.mode != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Wrap(
                        spacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Tag(
                            m.mode!.label,
                            color: m.mode == StorageMode.plain
                                ? context.colors.error
                                : null,
                          ),
                          if (ready)
                            TextButton.icon(
                              icon: Icon(
                                m.folder == null
                                    ? Icons.link
                                    : Icons.folder_outlined,
                              ),
                              onPressed: () => chooseHome(context, m),
                              label: Text(
                                m.folder == null ? '连接 Codex 目录' : '更改目录',
                              ),
                            ),
                          if (m.previous != null)
                            TextButton(
                              onPressed: () => cleanPrior(context, m),
                              child: Text('清理旧库 · ${m.previous!.label}'),
                            ),
                        ],
                      ),
                    ),
                  if (m.recovering && m.opened)
                    recovery()
                  else if (ready && m.rows.isNotEmpty)
                    accounts(wide)
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 50),
                      child: Column(
                        children: [
                          const WelcomeArt(),
                          const SizedBox(height: 16),
                          if (m.mode != null && !m.opened)
                            FilledButton.icon(
                              onPressed: unlock,
                              icon: const Icon(Icons.lock_open),
                              label: const Text('解锁凭证库'),
                            )
                          else
                            FilledButton.icon(
                              onPressed: () => add(),
                              icon: const Icon(Icons.add),
                              label: const Text('添加账号'),
                            ),
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => Scaffold(
                                  appBar: AppBar(title: const Text('演示空间')),
                                  body: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: AccountsPage(
                                      Workspace()..loadExample(),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            child: const Text('查看示例账号'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

class IdentityLabel extends StatefulWidget {
  const IdentityLabel(this.account, {super.key});
  final AccountView account;
  @override
  State<IdentityLabel> createState() => _IdentityLabelState();
}

class _IdentityLabelState extends State<IdentityLabel> {
  bool visible = false;
  @override
  Widget build(BuildContext context) {
    final item = widget.account;
    return Row(
      children: [
        Flexible(
          child: Text(
            visible
                ? '${item.email}\n工作区 ${item.workspaceId}'
                : '${item.mask} · ${item.workspace}',
            style: TextStyle(color: context.muted),
          ),
        ),
        IconButton(
          tooltip: visible ? '隐藏邮箱和工作区' : '显示邮箱和工作区',
          isSelected: visible,
          onPressed: () => setState(() => visible = !visible),
          icon: const Icon(Icons.visibility_outlined),
          selectedIcon: const Icon(Icons.visibility_off_outlined),
        ),
      ],
    );
  }
}
