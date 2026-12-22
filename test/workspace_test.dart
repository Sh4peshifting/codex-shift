import 'package:codex_shift/features/accounts/workspace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Switch A to B and back without deleting the current profile', () {
    final state = Workspace()..loadExample();
    final a = state.current!;
    final b = state.profiles[1].id;
    expect(state.activate(state.profiles.last.id), isFalse);
    expect(state.current, a);
    expect(state.activate(b), isTrue);
    expect(state.profiles.first.id, b);
    expect(state.remove(b), isFalse);
    expect(state.activate(a), isTrue);
    expect(state.remove(b), isTrue);
    expect(state.activate(b), isFalse);
  });

  test('Aliases are trimmed, editable and unique', () {
    final state = Workspace();
    expect(state.save('  '), isFalse);
    expect(state.save(' Lab '), isTrue);
    expect(state.save('Lab'), isFalse);
    expect(state.save('Team', id: state.current), isTrue);
    expect(state.profiles.single.name, 'Team');
    state.clear();
    expect(state.current, isNull);
    expect(state.profiles, isEmpty);
  });
}
