import 'package:flutter/material.dart';

import '../../app/design.dart';
import 'workspace.dart';

class AccountsPage extends StatefulWidget {
  const AccountsPage(this.model, {super.key});
  final Workspace model;
  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  Workspace get model => widget.model;
  int? selected;

  Future<void> edit([Profile? item]) async {
    final key = GlobalKey<FormState>();
    var value = item?.name ?? '';
    await showDialog<void>(
      context: context,
      builder: (dialog) {
        void submit() {
          if (key.currentState!.validate() && model.save(value, id: item?.id)) {
            Navigator.pop(dialog);
            setState(() => selected = item?.id ?? model.profiles.last.id);
          }
        }

        return AlertDialog(
          title: Text(item == null ? '添加演示账号' : '修改别名'),
          content: SizedBox(
            width: 340,
            child: Form(
              key: key,
              child: TextFormField(
                autofocus: true,
                maxLength: 28,
                initialValue: value,
                decoration: const InputDecoration(
                  labelText: '账号别名',
                  helperText: '仅本次运行有效，不会修改 Codex 登录。',
                ),
                onChanged: (v) => value = v,
                onFieldSubmitted: (_) => submit(),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return '请输入别名';
                  if (model.profiles.any(
                    (p) => p.id != item?.id && p.name == v.trim(),
                  )) {
                    return '别名已存在';
                  }
                  return null;
                },
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: submit,
              child: Text(item == null ? '添加' : '保存'),
            ),
          ],
        );
      },
    );
  }

  Future<void> remove(Profile p) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('删除演示账号？'),
        content: Text('将从演示列表移除「${p.name}」。'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.error,
            ),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted && model.remove(p.id)) {
      setState(() => selected = null);
    }
  }

  void switchDemo(Profile p) {
    if (model.activate(p.id)) {
      setState(() => selected = p.id);
      notice(context, '演示已切换至 ${p.name}');
    } else {
      notice(context, '待验证账号无法直接切换');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final items = model.profiles;
      if (items.isEmpty) {
        return Center(
          child: SingleChildScrollView(
            child: Column(
              children: [
                const WelcomeArt(),
                const SizedBox(height: 18),
                Text(
                  '添加第一个账号',
                  style: context.type.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '演示模式 · 不读取或更改登录凭证',
                  style: TextStyle(color: context.muted),
                ),
                const SizedBox(height: 26),
                FilledButton.icon(
                  onPressed: () => edit(),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('添加账号'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: model.loadExample,
                  child: const Text('载入示例账号'),
                ),
              ],
            ),
          ),
        );
      }
      return LayoutBuilder(
        builder: (context, bounds) {
          final split =
              bounds.maxWidth >= 700 &&
              MediaQuery.textScalerOf(context).scale(14) < 20;
          final chosen = model.lookup(selected);
          final item = chosen ?? items.first;
          final detail = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!split)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => selected = null),
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('账号列表'),
                  ),
                ),
              _Detail(
                profile: item,
                current: model.current == item.id,
                onSwitch: () => switchDemo(item),
                onRename: () => edit(item),
                onRemove: () => remove(item),
              ),
            ],
          );
          final list = Panel(
            padding: 8,
            child: Column(
              children: [
                for (final p in items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      selected: split && item.id == p.id,
                      selectedTileColor: context.colors.primary.withValues(
                        alpha: .09,
                      ),
                      leading: _Avatar(p),
                      title: Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        p.space,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: context.muted, fontSize: 12),
                      ),
                      trailing: p.id == model.current
                          ? Tag('当前', color: context.good)
                          : IconButton(
                              tooltip: '切换至 ${p.name}',
                              onPressed: () => switchDemo(p),
                              icon: const Icon(Icons.swap_horiz_rounded),
                            ),
                      onTap: () => setState(() => selected = p.id),
                    ),
                  ),
              ],
            ),
          );
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageTitle(
                  '账号管理',
                  action: FilledButton.icon(
                    onPressed: () => edit(),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('添加账号'),
                  ),
                ),
                if (split)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: bounds.maxWidth * .39, child: list),
                      const SizedBox(width: 18),
                      Expanded(child: detail),
                    ],
                  )
                else if (chosen != null)
                  detail
                else
                  list,
              ],
            ),
          );
        },
      );
    },
  );
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.item, {this.size = 42});
  final Profile item;
  final double size;
  @override
  Widget build(BuildContext context) {
    final shade = [
      const Color(0xffbf6026),
      const Color(0xff5954ce),
      const Color(0xff037e72),
    ][item.id % 3];
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: shade.withValues(alpha: .15),
      foregroundColor: context.dark
          ? Color.lerp(shade, Colors.white, .58)
          : shade,
      child: Text(
        item.name.characters.first.toUpperCase(),
        style: TextStyle(fontWeight: FontWeight.w700, fontSize: size * .43),
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({
    required this.profile,
    required this.current,
    required this.onSwitch,
    required this.onRename,
    required this.onRemove,
  });
  final Profile profile;
  final bool current;
  final VoidCallback onSwitch, onRename, onRemove;
  @override
  Widget build(BuildContext context) {
    final p = profile;
    return Panel(
      padding: 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Avatar(p, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: context.type.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(p.space, style: TextStyle(color: context.muted)),
                  ],
                ),
              ),
              IconButton(
                onPressed: onRename,
                tooltip: '修改别名',
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Tag(p.plan),
              Tag(
                p.health.label,
                color: p.health == Health.saved
                    ? context.good
                    : context.colors.error,
              ),
              Tag('演示账号', color: context.muted),
            ],
          ),
          const Divider(height: 44),
          Text(
            '额度用量',
            style: context.type.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),
          if (p.shortUse == null)
            Text('暂无记录', style: TextStyle(color: context.muted))
          else ...[
            Meter('5 小时已用', p.shortUse!.toDouble()),
            const SizedBox(height: 20),
            Meter('7 天已用', p.longUse!.toDouble(), accent: context.good),
          ],
          const SizedBox(height: 30),
          if (current)
            Row(
              children: [
                Icon(
                  Icons.check_circle_outline_rounded,
                  color: context.good,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Flexible(child: Text('当前演示账号')),
              ],
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (p.health == Health.saved)
                  FilledButton.icon(
                    onPressed: onSwitch,
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: const Text('切换账号'),
                  ),
                TextButton.icon(
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('删除'),
                  style: TextButton.styleFrom(
                    foregroundColor: context.colors.error,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class WelcomeArt extends StatelessWidget {
  const WelcomeArt({super.key});
  @override
  Widget build(BuildContext context) {
    Widget card(double angle, Color shade, IconData icon) => Transform.rotate(
      angle: angle,
      child: Container(
        width: 108,
        height: 126,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(shade, Colors.white, .20)!, shade],
          ),
          borderRadius: BorderRadius.circular(23),
          boxShadow: [
            BoxShadow(
              color: shade.withValues(alpha: .20),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 46, color: Colors.white),
            const SizedBox(height: 11),
            for (final length in [57.0, 36.0])
              Container(
                width: length,
                height: 5,
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: Colors.white70,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ],
        ),
      ),
    );
    return SizedBox(
      width: 256,
      height: 182,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: 23,
            top: 22,
            child: card(-.17, const Color(0xff4f46c7), Icons.person_rounded),
          ),
          Positioned(
            right: 23,
            top: 30,
            child: card(.17, const Color(0xff098d83), Icons.work_rounded),
          ),
          CircleAvatar(
            radius: 26,
            backgroundColor: context.sheet,
            child: Icon(
              Icons.swap_horiz_rounded,
              size: 32,
              color: context.colors.primary,
            ),
          ),
        ],
      ),
    );
  }
}
