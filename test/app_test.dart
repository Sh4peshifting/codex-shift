import 'package:codex_shift/app/shift_app.dart';
import 'package:codex_shift/features/accounts/workspace.dart';
import 'package:codex_shift/features/settings/preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Wide layout switches and edits a demo account', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final model = Workspace();
    await tester.pumpWidget(ShiftApp(model, Preferences()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('载入示例账号'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('切换至 Studio'));
    await tester.pumpAndSettle();
    expect(model.profiles.first.name, 'Studio');
    await tester.tap(find.byTooltip('修改别名'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Focus');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(model.profiles.first.name, 'Focus');
  });

  testWidgets('Compact navigation keeps state across pages', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final prefs = Preferences();
    await tester.pumpWidget(ShiftApp(Workspace(), prefs));
    await tester.pumpAndSettle();
    await tester.tap(find.text('用量'));
    await tester.pumpAndSettle();
    expect(find.text('选择会话文件'), findsOneWidget);
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(prefs.theme, ThemeMode.dark);
    expect(tester.takeException(), isNull);
  });
}
