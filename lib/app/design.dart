import 'package:flutter/material.dart';

extension Palette on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get type => Theme.of(this).textTheme;
  bool get dark => colors.brightness == Brightness.dark;
  Color get muted => colors.onSurfaceVariant;
  Color get line => colors.outlineVariant.withValues(alpha: .54);
  Color get sheet => dark ? const Color(0xff21232e) : Colors.white;
  Color get good => dark ? const Color(0xff77dfc2) : const Color(0xff087d64);
}

ThemeData shiftTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff5149ca),
        brightness: brightness,
      ).copyWith(
        primary: dark ? const Color(0xffbab6ff) : const Color(0xff524ad1),
        surface: dark ? const Color(0xff181923) : const Color(0xfff6f7fb),
        onSurface: dark ? const Color(0xfff3f4ff) : const Color(0xff1c2038),
        onSurfaceVariant: dark
            ? const Color(0xffb7bbce)
            : const Color(0xff636982),
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    fontFamilyFallback: const [
      'Microsoft YaHei UI',
      'PingFang SC',
      'Noto Sans CJK SC',
    ],
    scaffoldBackgroundColor: colors.surface,
    dividerColor: colors.outlineVariant.withValues(alpha: .42),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 450),
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = 20});
  final Widget child;
  final double padding;
  @override
  Widget build(BuildContext context) => Material(
    color: context.sheet,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: context.line),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Padding(padding: EdgeInsets.all(padding), child: child),
  );
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, this.action});
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      runSpacing: 12,
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          text,
          style: context.type.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        ?action,
      ],
    ),
  );
}

class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.color});
  final String label;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final ink = color ?? context.colors.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ink.withValues(alpha: .105),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Text(
          label,
          style: context.type.labelMedium?.copyWith(
            color: ink,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class Meter extends StatelessWidget {
  const Meter(this.label, this.percent, {super.key, this.accent});
  final String label;
  final double percent;
  final Color? accent;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          Text(
            label,
            style: context.type.bodyMedium?.copyWith(color: context.muted),
          ),
          Text(
            '${percent.toStringAsFixed(percent == percent.roundToDouble() ? 0 : 1)}%',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      ),
      const SizedBox(height: 10),
      LinearProgressIndicator(
        value: (percent / 100).clamp(0, 1),
        minHeight: 7,
        color: percent >= 90
            ? context.colors.error
            : accent ?? context.colors.primary,
        backgroundColor: context.muted.withValues(alpha: .13),
        borderRadius: BorderRadius.circular(8),
      ),
    ],
  );
}

void notice(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        width: (MediaQuery.sizeOf(context).width - 32)
            .clamp(1.0, 400.0)
            .toDouble(),
        behavior: SnackBarBehavior.floating,
        content: Text(message),
      ),
    );
}
