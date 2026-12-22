import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../features/accounts/accounts_page.dart';
import '../features/accounts/manager.dart';
import '../features/accounts/vault_page.dart';
import '../features/accounts/workspace.dart';
import '../features/settings/preferences.dart';
import '../features/settings/settings_page.dart';
import '../features/usage/usage_page.dart';
import 'design.dart';

const _version = String.fromEnvironment('SHIFT_VERSION', defaultValue: 'dev');

class ShiftApp extends StatelessWidget {
  const ShiftApp(this.accounts, this.settings, {this.manager, super.key});
  final Manager? manager;
  final Workspace accounts;
  final Preferences settings;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => MaterialApp(
      title: 'Codex Shift',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: shiftTheme(Brightness.light),
      darkTheme: shiftTheme(Brightness.dark),
      themeMode: settings.theme,
      home: _Shell(accounts, settings, manager),
    ),
  );
}

class _Shell extends StatefulWidget {
  const _Shell(this.accounts, this.settings, this.manager);
  final Manager? manager;
  final Workspace accounts;
  final Preferences settings;
  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  int page = 0;
  static const tabs = [
    ('账号', Icons.people_outline_rounded, Icons.people_rounded),
    ('用量', Icons.bar_chart_outlined, Icons.bar_chart_rounded),
    ('设置', Icons.settings_outlined, Icons.settings_rounded),
  ];
  void select(int index) => setState(() => page = index);

  @override
  Widget build(BuildContext context) {
    final wide =
        MediaQuery.sizeOf(context).width >= 780 &&
        MediaQuery.textScalerOf(context).scale(14) < 20;
    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            if (wide)
              Container(
                width: 196,
                color: context.sheet,
                padding: const EdgeInsets.fromLTRB(14, 26, 14, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Image.asset('assets/shift.png', width: 36, height: 36),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Codex Shift',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -.6,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 30),
                    Expanded(
                      child: ListView(
                        children: [
                          for (var i = 0; i < tabs.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Material(
                                color: page == i
                                    ? context.colors.primary.withValues(
                                        alpha: .11,
                                      )
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(16),
                                child: ListTile(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  selected: page == i,
                                  leading: Icon(
                                    page == i ? tabs[i].$3 : tabs[i].$2,
                                  ),
                                  title: Text(tabs[i].$1),
                                  onTap: () => select(i),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Tag('预览版  $_version'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1140),
                  child: Padding(
                    padding: EdgeInsets.all(wide ? 32 : 18),
                    child: IndexedStack(
                      index: page,
                      sizing: StackFit.expand,
                      children: [
                        if (widget.manager == null)
                          AccountsPage(widget.accounts)
                        else
                          VaultPage(widget.manager!),
                        UsagePage(manager: widget.manager),
                        SettingsPage(
                          widget.settings,
                          widget.accounts,
                          manager: widget.manager,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: page,
              onDestinationSelected: select,
              destinations: [
                for (final tab in tabs)
                  NavigationDestination(
                    icon: Icon(tab.$2),
                    selectedIcon: Icon(tab.$3),
                    label: tab.$1,
                  ),
              ],
            ),
    );
  }
}
