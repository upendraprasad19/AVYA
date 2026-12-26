// OI-715: a button in a box of exactly so many points cuts a second line of its
// words without a word in a release build. With system text at 2.0 on a 320-wide
// phone only a short label stays on one line, so such a box is allowed for the
// labels below (measured with the app's fonts, 2026-12-25) and for no other: a
// longer one stands in a ConstrainedBox(minHeight: ...) and grows by a line.
//
// It reads the source. It does not see: a button one level further in (a Center
// or a Padding between it and the box), a height given in the button's own style
// (`fixedSize`), and pills this app draws itself (a Container with a Text;
// WardButton shrinks its words by itself).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// file -> the words of its buttons in a box of fixed height.
const _oneLine = <String, List<String>>{
  'lib/features/onboarding/screens/mission_brief_screen.dart': ['CONTINUE  \u2192'],
  'lib/features/onboarding/screens/onboarding_chat_screen.dart': ["LET'S GO"],
  'lib/features/auth/screens/restoring_screen.dart': ['CONTINUE  \u2192'],
  'lib/features/profile/screens/apply_referral_sheet.dart': ['APPLY CODE  \u2192'],
  'lib/features/profile/screens/delete_account_screen.dart': ['CONTINUE'],
  'lib/features/profile/screens/invite_friends_sheet.dart': ['REGENERATE  \u2192', 'APPLY'],
};

/// The source of every box with a fixed height (`SizedBox`, `SizedBox.square`,
/// `Container`, or a `ConstrainedBox` with tight constraints) whose child is one
/// of Flutter's own buttons.
List<String> fixedHeightButtons(String source) {
  final out = <String>[];
  for (final m in RegExp(r'\b(?:SizedBox(?:\.square)?|Container|ConstrainedBox)\(').allMatches(source)) {
    var depth = 1;
    var i = m.end;
    while (depth > 0 && i < source.length) {
      final c = source[i++];
      if (c == '(') depth++;
      if (c == ')') depth--;
    }
    final args = source.substring(m.end, i);
    final child = RegExp(
            r'child:\s*(?:const\s+)?(?:Elevated|Outlined|Filled|Text)Button(?:\.icon|\.tonal|\.tonalIcon)?\(')
        .firstMatch(args);
    if (child == null) continue;
    // the button is the box's own child, not one further in
    if ('('.allMatches(args.substring(0, child.start)).length !=
        ')'.allMatches(args.substring(0, child.start)).length) {
      continue;
    }
    final before = args.substring(0, child.start);
    final fixed = m.group(0) == 'ConstrainedBox('
        ? RegExp(r'\bBoxConstraints\.tight(?:For)?\(').hasMatch(before) &&
            RegExp(r'\bheight:|\.tight\(').hasMatch(before)
        : RegExp(r'\b(?:height|dimension):').hasMatch(before);
    if (fixed) out.add(args);
  }
  return out;
}

void main() {
  test('what the scan finds', () {
    const button = 'ElevatedButton(onPressed: f, child: Text("A (b)"))';
    expect(fixedHeightButtons('SizedBox(width: 9, height: 52, child: $button)'), hasLength(1));
    expect(fixedHeightButtons('Container(height: 48, child: const TextButton.icon(x))'), hasLength(1));
    expect(fixedHeightButtons('SizedBox.square(dimension: 52, child: $button)'), hasLength(1));
    expect(fixedHeightButtons('SizedBox(height: 52, child: FilledButton.tonal(onPressed: f, child: x))'), hasLength(1));
    expect(
        fixedHeightButtons('ConstrainedBox(constraints: BoxConstraints.tightFor(height: 52), child: $button)'),
        hasLength(1));
    expect(
        fixedHeightButtons('ConstrainedBox(constraints: BoxConstraints.tightFor(width: 52), child: $button)'),
        isEmpty);
    expect(fixedHeightButtons('SizedBox(width: double.infinity, child: $button)'), isEmpty);
    expect(
        fixedHeightButtons('ConstrainedBox(constraints: const BoxConstraints(minHeight: 52), child: $button)'),
        isEmpty);
    expect(fixedHeightButtons('SizedBox(height: 52, child: Row(children: [$button]))'), isEmpty);
  });

  test('a button in a box of fixed height has a label that fits one line', () {
    final seen = <String, int>{};
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      for (final args in fixedHeightButtons(f.readAsStringSync())) {
        final labels = _oneLine[path] ?? const <String>[];
        expect(labels.any((l) => args.contains("'$l'") || args.contains('"$l"')), isTrue,
            reason: '$path: a button in a box of fixed height. Give it '
                'ConstrainedBox(constraints: BoxConstraints(minHeight: ...)), or add '
                'its words here after measuring them at 320 wide and text size 2.0.');
        seen[path] = (seen[path] ?? 0) + 1;
      }
    }
    expect(seen, {for (final e in _oneLine.entries) e.key: e.value.length},
        reason: 'the list above holds what is in lib/');
  });
}
