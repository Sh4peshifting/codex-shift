import 'package:flutter/material.dart';

import '../../app/design.dart';
import '../../platform/session_file.dart';
import '../accounts/manager.dart';
import 'usage.dart';

class UsagePage extends StatefulWidget {
  const UsagePage({this.manager, super.key});
  final Manager? manager;
  @override
  State<UsagePage> createState() => _UsagePageState();
}

class _UsagePageState extends State<UsagePage> {
  SessionFile? source;
  List<Usage> results = [];
  bool busy = false;

  Future<void> scan({bool pick = false}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final next = pick ? await SessionFile.choose() : source;
      if (next == null) return;
      final data = await next.read();
      if (!mounted) return;
      if (!pick && data.isEmpty && results.isNotEmpty) {
        notice(context, '未读到完整的新记录，保留原快照');
        return;
      }
      setState(() {
        source = next;
        results = data;
      });
    } catch (_) {
      if (mounted) notice(context, '无法读取会话，请重新选择文件');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String time(DateTime date) {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${date.year}-${pad(date.month)}-${pad(date.day)}  ${pad(date.hour)}:${pad(date.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final manager = widget.manager;
    if (manager == null) return content();
    return ListenableBuilder(listenable: manager, builder: (_, _) => content());
  }

  Widget content() {
    final m = widget.manager;
    final automatic = m != null && source == null;
    final samples = <(String, Usage)>[
      if (m != null && source == null) ...[
        for (final item in m.rows)
          for (final sample in m.usage(item.id)) (item.name, sample),
        for (final sample in m.usage(null)) ('未知账号', sample),
      ] else
        for (final sample in results) ('未知账号', sample),
    ];
    return ListView(
      children: [
        PageTitle(
          '本地用量',
          action: source == null
              ? m == null
                    ? null
                    : IconButton(
                        tooltip: '重新扫描本地会话',
                        onPressed:
                            !m.opened ||
                                m.recovering ||
                                m.busy ||
                                m.folder == null
                            ? null
                            : () => m.sync(),
                        icon: const Icon(Icons.refresh_rounded),
                      )
              : Wrap(
                  children: [
                    IconButton(
                      onPressed: busy ? null : () => scan(),
                      tooltip: '重新读取',
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    IconButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              source = null;
                              results = [];
                            }),
                      tooltip: '关闭会话文件',
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
        ),
        Panel(
          child: Wrap(
            spacing: 16,
            runSpacing: 16,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.insert_chart_outlined_rounded,
                    size: 32,
                    color: context.colors.primary,
                  ),
                  const SizedBox(height: 14),
                  Text('Codex 会话', style: context.type.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    automatic
                        ? !m.opened
                              ? '解锁凭证库后自动读取'
                              : m.folder == null
                              ? '请连接 Codex 目录'
                              : '自动读取 sessions · 仅保留额度快照'
                        : '只读 JSONL 末尾 4 MiB · 不保存对话内容',
                    style: TextStyle(color: context.muted),
                  ),
                ],
              ),
              FilledButton.icon(
                onPressed: busy ? null : () => scan(pick: true),
                icon: const Icon(Icons.folder_open_rounded),
                label: Text(source == null ? '选择会话文件' : '更换文件'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        if (busy)
          const LinearProgressIndicator()
        else if ((automatic || source != null) && samples.isEmpty)
          const Center(child: Text('暂无完整额度记录')),
        for (final (label, r) in samples)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Tag(r.limit),
                      if (r.plan != null) Tag(r.plan!),
                      Tag(label, color: context.muted),
                      if (r.reset != null && !r.reset!.isAfter(DateTime.now()))
                        Tag('已过期', color: context.colors.error),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Meter('${r.duration}已用', r.percent),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 20,
                    runSpacing: 6,
                    children: [
                      Text(
                        '更新  ${time(r.at)}',
                        style: TextStyle(color: context.muted),
                      ),
                      if (r.reset != null)
                        Text(
                          '重置  ${time(r.reset!)}',
                          style: TextStyle(color: context.muted),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
