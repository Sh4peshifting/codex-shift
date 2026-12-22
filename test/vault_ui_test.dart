import 'dart:io';

import 'package:codex_shift/app/shift_app.dart';
import 'package:codex_shift/features/accounts/login.dart';
import 'package:codex_shift/features/accounts/vault_page.dart';
import 'package:flutter/material.dart';
import 'package:codex_shift/features/accounts/manager.dart';
import 'package:codex_shift/features/accounts/workspace.dart';
import 'package:codex_shift/features/settings/preferences.dart';
import 'package:codex_shift/features/vault/vault.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  testWidgets('Account details are masked until explicitly revealed', (
    tester,
  ) async {
    final book = Library([], null, null);
    final item = AccountView(
      book.add(Login.parse(synthetic('a')), 'A', 'test'),
      false,
    );
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: IdentityLabel(item))),
    );
    final full = find.textContaining('a@example.invalid');
    expect(full, findsNothing);
    await tester.tap(find.byTooltip('显示邮箱和工作区'));
    await tester.pump();
    expect(full, findsOneWidget);
    expect(find.textContaining('fixture-space'), findsOneWidget);
    await tester.tap(find.byTooltip('隐藏邮箱和工作区'));
    await tester.pump();
    expect(full, findsNothing);
  });
  testWidgets('Cancelling plaintext confirmation never creates the vault', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('shift-ui');
    final vault = Vault(root, MemoryKeys());
    final manager = Manager(vault);
    addTearDown(() {
      manager.dispose();
      root.deleteSync(recursive: true);
    });
    await tester.pumpWidget(
      ShiftApp(Workspace(), Preferences(), manager: manager),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加账号'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('明文保存'));
    await tester.pumpAndSettle();
    expect(find.text('确认明文保存'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(manager.opened, isFalse);
    expect(root.listSync(), isEmpty);
  });
}
