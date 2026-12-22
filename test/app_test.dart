import 'package:codex_shift/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Desktop app starts', (tester) async {
    await tester.pumpWidget(const ShiftApp());
    expect(find.text('Codex Shift'), findsOneWidget);
  });
}
