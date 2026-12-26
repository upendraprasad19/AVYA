@Timeout(Duration(minutes: 2))
library;

// OI-208 piece C2 - the callers CONSUME `AuthNotifier.signOut()`'s outcome.
//
// DERIVED, not hand-listed (the OI-51 sweep taught this: a closed list written
// by the author who missed the sites is not a check). The set of
// `.signOut()` call sites is computed from `lib/`, comments stripped and
// whitespace collapsed so a multiline `ref\n.read(...)\n.signOut()` is seen,
// and each site must ASSIGN the awaited result to a name that is REFERENCED
// afterwards (a bare `await ... signOut();` or `final _ = await ...` fails).
// Direct gotrue calls (`.auth.signOut(...)`) and calls with a `scope:` argument
// are not the notifier and are skipped by shape.
//
// Plan: docs/plans/oi208-signout-outcome.md section 4 item 4.
// Run: flutter test test/contracts/signout_callers_use_outcome_test.dart

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/sign_out_copy.dart';
import 'package:icanbefitter/features/auth/models/sign_out_outcome.dart';
import 'package:icanbefitter/features/auth/services/sign_out_outcome_notice.dart';

/// Removes `//` and `/* */` comments and collapses whitespace. Naive about
/// `//` inside a string, which is acceptable for a sweep that only looks for
/// `.signOut()` and the statement before it.
String _strip(String src) {
  final noBlock = src.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ');
  final noLine = noBlock
      .split('\n')
      .map((l) {
        final i = l.indexOf('//');
        return i < 0 ? l : l.substring(0, i);
      })
      .join('\n');
  return noLine.replaceAll(RegExp(r'\s+'), ' ');
}

class _Site {
  _Site(this.path, this.statement, this.rest);
  final String path;
  final String statement;
  final String rest;
}

List<_Site> _sites() {
  final sites = <_Site>[];
  for (final f in Directory('lib').listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.dart')) continue;
    final src = _strip(f.readAsStringSync());
    for (final m in RegExp(r'\.signOut\(\)').allMatches(src)) {
      final pre = src.substring(0, m.start);
      if (pre.trimRight().endsWith('.auth')) continue; // gotrue, not ours
      final cut = [pre.lastIndexOf(';'), pre.lastIndexOf('{'), pre.lastIndexOf('}')]
          .reduce((a, b) => a > b ? a : b);
      sites.add(_Site(f.path, pre.substring(cut + 1).trim(),
          src.substring(m.end)));
    }
  }
  return sites;
}

void main() {
  test('DERIVED: every notifier signOut() call site uses its outcome', () {
    final sites = _sites();
    expect(sites.length, greaterThanOrEqualTo(3),
        reason: 'found ${sites.length} sites: the enumerator is probably '
            'broken, not the tree (settings, confirm-email, profile)');
    final bad = <String>[];
    for (final s in sites) {
      final m = RegExp(r'^(?:(?:final|var)\s+(?:[\w<>?]+\s+)?)?(\w+)\s*=\s*await\s')
          .firstMatch(s.statement);
      if (m == null) {
        bad.add('${s.path}: result not assigned: "${s.statement}"');
        continue;
      }
      final name = m.group(1)!;
      if (name == '_' || !RegExp('\\b$name\\b').hasMatch(s.rest)) {
        bad.add('${s.path}: "$name" is never referenced after the call');
      }
    }
    expect(bad, isEmpty,
        reason: 'signOut() reports what the teardown could not do; a caller '
            'that drops it tells the user nothing:\n${bad.join('\n')}');
  });

  test('PRESENCE ONLY: each caller shows the notice and gates the navigation '
      'on the outcome (behavioural proof: confirm_email_screen_test.dart)', () {
    // Settings and the profile screen have no widget harness of their own
    // (their screens need a long provider tree), so their wiring is pinned by
    // text; the confirm-email screen's identical shape is proven behaviourally.
    for (final path in [
      'lib/features/profile/screens/settings_screen.dart',
      'lib/features/auth/screens/confirm_email_screen.dart',
      'lib/features/profile/screens/profile/perform_sign_out.dart',
    ]) {
      final src = _strip(File(path).readAsStringSync());
      final decl = src.indexOf('var outcome = SignOutOutcome.completed;');
      final call = src.indexOf('.signOut()');
      final show = src.indexOf('showSignOutNotice(context, outcome);');
      final go = src.indexOf("if (outcome.shouldLeaveForSignIn) context.go('/sign-in');");
      expect(decl, greaterThan(0), reason: '$path: outcome defaults to completed');
      expect(call, greaterThan(decl), reason: '$path: the call assigns it');
      expect(show, greaterThan(call), reason: '$path: the notice follows the call');
      expect(go, greaterThan(show),
          reason: '$path: only a user who is signed out is sent to /sign-in');
    }
  });

  test('no tear-off or alias of the notifier signOut hides from the sweep', () {
    // `onTap: ref.read(authNotifierProvider.notifier).signOut,` has no `()`, so
    // the call-site enumerator above cannot see it and its outcome would be
    // dropped by whatever invokes it (B-pass, PR 403). Doc-comment mentions are
    // stripped by _strip; gotrue's `.auth.signOut` is not ours.
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final src = _strip(f.readAsStringSync());
      // A receiver that is a call result `...notifier).signOut,` or a
      // `notifier.signOut` name; the text `AuthNotifier.signOut:` inside a
      // string or the gotrue `.auth.signOut` are not tear-offs.
      hits.addAll(RegExp(r'(?:\)|\bnotifier)\s*\.signOut\b(?!\s*\()')
          .allMatches(src)
          .map((_) => f.path));
    }
    expect(hits, isEmpty,
        reason: 'a tear-off of signOut drops its SignOutOutcome:\n$hits');
    // The scan's own mutant: it does flag a tear-off.
    expect(
        RegExp(r'(?:\)|\bnotifier)\s*\.signOut\b(?!\s*\()')
            .hasMatch('onTap: ref.read(p.notifier).signOut,'),
        isTrue);
    expect(
        RegExp(r'(?:\)|\bnotifier)\s*\.signOut\b(?!\s*\()')
            .hasMatch("debugPrint('x AuthNotifier.signOut: \$e');"),
        isFalse,
        reason: 'a mention inside a string is not a tear-off');
  });

  test('settings and profile navigate to /sign-in only through the guard', () {
    // Each of these two files has exactly one /sign-in navigation and it is the
    // outcome-guarded one (confirm-email has a second, unrelated one and is
    // proven behaviourally in confirm_email_screen_test.dart).
    for (final path in [
      'lib/features/profile/screens/settings_screen.dart',
      'lib/features/profile/screens/profile/perform_sign_out.dart',
    ]) {
      final src = _strip(File(path).readAsStringSync());
      expect(RegExp(r"go\('/sign-in'\)").allMatches(src).length, 1,
          reason: '$path: one /sign-in navigation');
      expect(src, contains("if (outcome.shouldLeaveForSignIn) context.go('/sign-in');"));
    }
  });

  test('the enumerator sees a multiline call and rejects the lazy shapes', () {
    // The enumerator's own mutants, so the sweep above cannot go vacuous.
    final multiline = _strip('''
      var outcome = X.completed;
      try {
        outcome = await ref
            .read(authNotifierProvider.notifier)
            .signOut();
      } catch (e) {}
      use(outcome);
    ''');
    final m = RegExp(r'\.signOut\(\)').firstMatch(multiline)!;
    expect(multiline.substring(0, m.start).trimRight().endsWith('.auth'), isFalse);
    expect(multiline.substring(m.end), contains('outcome'));
    expect(
        RegExp(r'^(?:(?:final|var)\s+(?:[\w<>?]+\s+)?)?(\w+)\s*=\s*await\s')
            .hasMatch('await ref.read(authNotifierProvider.notifier)'),
        isFalse,
        reason: 'a bare await is not an assignment');
    expect(
        RegExp(r'^(?:(?:final|var)\s+(?:[\w<>?]+\s+)?)?(\w+)\s*=\s*await\s')
            .firstMatch('final _ = await ref.read(x)')!
            .group(1),
        '_',
        reason: 'the discard name is caught by the name check');
  });

  test('DERIVED: the two notice strings live only in SignOutCopy', () {
    final literals = [SignOutCopy.unrecovered, SignOutCopy.notSignedOut];
    final heads = literals.map((l) => l.substring(0, 24)).toList();
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.replaceAll(r'\', '/').endsWith('core/copy/sign_out_copy.dart')) continue;
      final src = f.readAsStringSync();
      for (final h in heads) {
        if (src.contains(h)) offenders.add('${f.path} carries "$h..."');
      }
    }
    expect(offenders, isEmpty,
        reason: 'a caller types no copy: it goes through showSignOutNotice');
    for (final l in literals) {
      expect(l, isNot(contains('—')), reason: 'no em dashes in app copy');
      expect(l, isNot(contains('–')));
    }
  });

  group('the notice mapping', () {
    test('only unrecovered and notSignedOut have words', () {
      expect(signOutNoticeFor(SignOutOutcome.unrecovered),
          SignOutCopy.unrecovered);
      expect(signOutNoticeFor(SignOutOutcome.notSignedOut),
          SignOutCopy.notSignedOut);
      for (final o in [
        SignOutOutcome.completed,
        SignOutOutcome.recovered,
        SignOutOutcome.superseded,
      ]) {
        expect(signOutNoticeFor(o), isNull, reason: '$o is silent');
      }
    });

    test('the two strings claim no cause and no time', () {
      expect(SignOutCopy.unrecovered.toLowerCase(),
          isNot(contains('reminder')));
      expect(SignOutCopy.unrecovered.toLowerCase(),
          isNot(contains('reconnect')));
      expect(SignOutCopy.notSignedOut, contains('If you are still signed in'),
          reason: 'hedged: the abandoned teardown may still finish');
    });
  });

  group('showSignOutNotice', () {
    Future<BuildContext> pump(WidgetTester tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (c) {
            ctx = c;
            return const SizedBox();
          }),
        ),
      ));
      return ctx;
    }

    testWidgets('shows a SnackBar for the two noisy outcomes', (tester) async {
      final ctx = await pump(tester);
      showSignOutNotice(ctx, SignOutOutcome.unrecovered);
      await tester.pump();
      expect(find.text(SignOutCopy.unrecovered), findsOneWidget);
    });

    testWidgets('shows nothing for the silent outcomes', (tester) async {
      final ctx = await pump(tester);
      for (final o in [
        SignOutOutcome.completed,
        SignOutOutcome.recovered,
        SignOutOutcome.superseded,
      ]) {
        showSignOutNotice(ctx, o);
      }
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('N joined taps show ONE notice (the current one is hidden)',
        (tester) async {
      final ctx = await pump(tester);
      showSignOutNotice(ctx, SignOutOutcome.notSignedOut);
      showSignOutNotice(ctx, SignOutOutcome.notSignedOut);
      showSignOutNotice(ctx, SignOutOutcome.notSignedOut);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(SnackBar), findsOneWidget);
      // Without the hide-before-show, two more notices wait in the messenger's
      // queue and the next one appears the moment this one is dismissed.
      ScaffoldMessenger.of(ctx).hideCurrentSnackBar();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SnackBar), findsNothing,
          reason: 'N joined taps queue ONE notice, not N');
    });

    testWidgets('an unmounted context shows nothing and does not throw',
        (tester) async {
      final ctx = await pump(tester);
      await tester.pumpWidget(const SizedBox());
      showSignOutNotice(ctx, SignOutOutcome.unrecovered);
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
