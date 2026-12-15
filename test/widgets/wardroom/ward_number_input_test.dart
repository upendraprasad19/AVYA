// WardNumberInput, the one number field (plan docs/plans/number-field-3a.md,
// slice 3a-0). BEHAVIOURAL: the tap that focuses the field selects its whole
// text (one keystroke replaces a value the app filled in); a tap in a field
// that already has focus places the caret; Next, code and autofocus select;
// none of it changes the text.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_number_input.dart';

class _Form extends StatefulWidget {
  const _Form({this.autofocusFirst = false});
  final bool autofocusFirst;
  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  final a = TextEditingController(text: '72.5');
  final b = TextEditingController(text: '175');
  final aNode = FocusNode();
  final bNode = FocusNode();

  @override
  void dispose() {
    a.dispose();
    b.dispose();
    aNode.dispose();
    bNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        home: Scaffold(
          body: Column(children: [
            SizedBox(
              width: 200,
              child: WardNumberInput(
                key: const Key('a'),
                controller: a,
                focusNode: aNode,
                autofocus: widget.autofocusFirst,
                maxIntDigits: 3,
                maxDecimals: 1,
                semanticsLabel: 'Weight in kilograms',
              ),
            ),
            SizedBox(
              width: 200,
              child: WardNumberInput(
                key: const Key('b'),
                controller: b,
                focusNode: bNode,
                maxIntDigits: 3,
                maxDecimals: 0,
                last: true,
              ),
            ),
          ]),
        ),
      );
}

/// Between two taps, wait past the double-tap window, so the second is a
/// separate single tap (a double tap never calls onTap and selects a word).
Future<void> _apart(WidgetTester t) =>
    t.pump(kDoubleTapTimeout + const Duration(milliseconds: 100));

TextSelection _all(String t) =>
    TextSelection(baseOffset: 0, extentOffset: t.length);

void main() {
  late _FormState form;

  Future<void> pumpForm(WidgetTester tester, {bool autofocus = false}) async {
    await tester.pumpWidget(_Form(autofocusFirst: autofocus));
    form = tester.state<_FormState>(find.byType(_Form));
    await tester.pump();
  }

  testWidgets('the tap that focuses the field selects all; a second tap '
      'places the caret; the text never changes', (tester) async {
    await pumpForm(tester);
    await tester.tap(find.byKey(const Key('a')));
    await tester.pump();
    await _apart(tester);
    expect(form.aNode.hasFocus, isTrue);
    expect(form.a.selection, _all('72.5'));
    expect(form.a.text, '72.5');

    await tester.tap(find.byKey(const Key('a')));
    await tester.pump();
    await _apart(tester);
    expect(form.a.selection.isCollapsed, isTrue,
        reason: 'a tap in a focused field places the caret');
    expect(form.a.text, '72.5');
  });

  testWidgets('selectAllOnEveryTap (3c-2a, a faded set box): a second tap '
      'selects all again', (tester) async {
    final c = TextEditingController(text: '60');
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 200,
          child: WardNumberInput(
            key: const Key('f'),
            controller: c,
            maxIntDigits: 4,
            maxDecimals: 2,
            selectAllOnEveryTap: true,
          ),
        ),
      ),
    ));
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byKey(const Key('f')));
      await tester.pump();
      await _apart(tester);
      expect(c.selection, _all('60'), reason: 'tap ${i + 1}');
    }
    expect(c.text, '60');
  });

  testWidgets('one keystroke after the focusing tap replaces the value',
      (tester) async {
    await pumpForm(tester);
    await tester.tap(find.byKey(const Key('a')));
    await tester.pump();
    await _apart(tester);
    final v = form.a.value;
    tester.testTextInput.updateEditingValue(v.copyWith(
        text: '7', selection: const TextSelection.collapsed(offset: 1)));
    await tester.pump();
    expect(form.a.text, '7');
  });

  testWidgets('blur, then tap again: selects all again', (tester) async {
    await pumpForm(tester);
    await tester.tap(find.byKey(const Key('a')));
    await tester.pump();
    await _apart(tester);
    await tester.tap(find.byKey(const Key('a')));
    await tester.pump();
    await _apart(tester);
    expect(form.a.selection.isCollapsed, isTrue);
    form.aNode.unfocus();
    await tester.pump();
    await tester.tap(find.byKey(const Key('a')));
    await tester.pump();
    await _apart(tester);
    expect(form.a.selection, _all('72.5'));
  });

  testWidgets('autofocus selects all once; a later tap places the caret',
      (tester) async {
    await pumpForm(tester, autofocus: true);
    await tester.pump();
    expect(form.aNode.hasFocus, isTrue);
    expect(form.a.selection, _all('72.5'));
    await tester.tap(find.byKey(const Key('a')));
    await tester.pump();
    await _apart(tester);
    expect(form.a.selection.isCollapsed, isTrue,
        reason: 'the autofocused field already had focus at the tap');
  });

  testWidgets('Next moves to the next field and selects it; Done on the last '
      'field unfocuses', (tester) async {
    await pumpForm(tester);
    await tester.tap(find.byKey(const Key('a')));
    await tester.pump();
    await _apart(tester);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(form.bNode.hasFocus, isTrue);
    expect(form.b.selection, _all('175'));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(form.bNode.hasFocus, isFalse);
    expect(form.aNode.hasFocus, isFalse,
        reason: 'Done closes the keyboard; it never wraps to the first field');
  });

  testWidgets('with a caller onEditingComplete (the SDK handling is off): '
      'it runs, then Next moves on and Done on the last field unfocuses',
      (tester) async {
    final a = TextEditingController(text: '1');
    final b = TextEditingController(text: '2');
    final aNode = FocusNode();
    final bNode = FocusNode();
    addTearDown(() {
      a.dispose();
      b.dispose();
      aNode.dispose();
      bNode.dispose();
    });
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          WardNumberInput(
            key: const Key('ca'),
            controller: a,
            focusNode: aNode,
            maxIntDigits: 3,
            maxDecimals: 0,
            onEditingComplete: () => calls.add('a'),
          ),
          WardNumberInput(
            key: const Key('cb'),
            controller: b,
            focusNode: bNode,
            maxIntDigits: 3,
            maxDecimals: 0,
            last: true,
            onEditingComplete: () => calls.add('b'),
          ),
        ]),
      ),
    ));
    await tester.tap(find.byKey(const Key('ca')));
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(calls, ['a']);
    expect(bNode.hasFocus, isTrue, reason: 'Next moves to the next field');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(calls, ['a', 'b']);
    expect(aNode.hasFocus || bNode.hasFocus, isFalse,
        reason: 'Done on the last field unfocuses, never wraps');
  });

  testWidgets('focus by code selects all', (tester) async {
    await pumpForm(tester);
    form.bNode.requestFocus();
    await tester.pump();
    expect(form.b.selection, _all('175'));
  });

  testWidgets('keypad and action follow the field: decimals and Next, or '
      'digits and Done; a spoken label', (tester) async {
    await pumpForm(tester);
    final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields[0].keyboardType,
        const TextInputType.numberWithOptions(decimal: true));
    expect(fields[0].textInputAction, TextInputAction.next);
    expect(fields[1].keyboardType,
        const TextInputType.numberWithOptions(decimal: false));
    expect(fields[1].textInputAction, TextInputAction.done);
    expect(identical(fields[0].focusNode, form.aNode), isTrue,
        reason: 'the caller node is passed through');
    expect(find.bySemanticsLabel('Weight in kilograms'), findsOneWidget);
  });

  testWidgets('typing is filtered by the shared rules', (tester) async {
    await pumpForm(tester);
    await tester.enterText(find.byKey(const Key('a')), '81,4');
    expect(form.a.text, '81.4');
    await tester.enterText(find.byKey(const Key('a')), '81.45');
    expect(form.a.text, '81.4');
    await tester.enterText(find.byKey(const Key('b')), '17.5');
    expect(form.b.text, '175');
  });

  // number-field 3b: `enabled` and `fieldKey` are forwarded to the TextField.
  testWidgets('enabled: false: the TextField is disabled and a tap leaves it '
      'unfocused', (tester) async {
    final c = TextEditingController(text: '12');
    final node = FocusNode();
    addTearDown(c.dispose);
    addTearDown(node.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WardNumberInput(
          controller: c,
          focusNode: node,
          maxIntDigits: 3,
          maxDecimals: 0,
          enabled: false,
        ),
      ),
    ));
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(node.hasFocus, isFalse);
    expect(c.text, '12');
  });

  testWidgets('fieldKey sits on the TextField; the widget key on the wrapper',
      (tester) async {
    final c = TextEditingController(text: '5');
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WardNumberInput(
          key: const Key('wrapper'),
          fieldKey: const ValueKey('inner'),
          controller: c,
          maxIntDigits: 3,
          maxDecimals: 0,
        ),
      ),
    ));
    expect(tester.widget(find.byKey(const ValueKey('inner'))), isA<TextField>());
    expect(tester.widget<TextField>(find.byKey(const ValueKey('inner'))).controller,
        same(c));
    expect(tester.widget(find.byKey(const Key('wrapper'))), isA<WardNumberInput>());
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue,
        reason: 'enabled by default');
  });
}

