// Rule 25 (CLAUDE.md §4.4), the constants table (OI-538 4f-ii, OI-609): every
// number a server function, a migration and the app both state about prices,
// plan days, day swaps, the referral and the body-composition interval is
// pinned here, server against the app's own constant or function.
//
// Dart values come from the real constants and functions (imports). TS is read
// with tsCodeOnly / tsStringLiterals (test/helpers/ts_string_lexer.dart); SQL by
// the latest migration defining a function (comments stripped). The mutants are
// tests in this file, run on copied text.
//
// Stated limits:
//   - The scans S-ref and S-swap read quoted strings on Dart code lines and TS
//     string literals holding a keyword; copy that states one of these numbers
//     without a keyword is not seen (the anchored pins cover the known ones).
//   - lib/features/profile/services/est_seal_date.dart keeps its own 365 / 30:
//     a display-only approximation, back-computed.
//   - Play prices (₹449 / ₹3,499) appear only in server comments; the store sets
//     them.
//   - The server refuses a referral only ABOVE the window (`age >
//     SIGNUP_WINDOW_MS`) while the app says 0 days at exactly 7: a pre-existing
//     millisecond edge, not a fix target.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/copy/referral_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/services/payment_end_estimate.dart';
import 'package:icanbefitter/features/profile/providers/referral_eligibility_provider.dart';

import '../helpers/ts_string_lexer.dart';

const String kOrder = 'supabase/functions/create-razorpay-order/index.ts';
const String kWebhook = 'supabase/functions/razorpay-webhook/index.ts';
const String kVerify = 'supabase/functions/verify-payment/index.ts';
const String kHarness = 'supabase/functions/_shared/payment_writer_harness.ts';
const String kAdmin = 'supabase/functions/admin-dashboard-data/index.ts';
const String kTelegram = 'supabase/functions/telegram-admin-bot/index.ts';
const String kDigest = 'supabase/functions/_shared/founder_digest_content.ts';
const String kLegacy = 'supabase/functions/_shared/parity_text_legacy.ts';
const String kSwapIndex = 'supabase/functions/consume-day-swap/index.ts';
const String kSwapLogic = 'supabase/functions/consume-day-swap/logic.ts';
const String kRouting = 'supabase/functions/_shared/day_swap_routing.ts';
const String kReferral = 'supabase/functions/redeem-referral/index.ts';
const String kBodyComp = 'supabase/functions/assess-body-composition/index.ts';
const String kEditProfile = 'lib/features/profile/screens/edit_profile_screen.dart';
const String kWelcome = 'lib/features/onboarding/screens/welcome_screen.dart';

// ---------------------------------------------------------------------------
// Readers
// ---------------------------------------------------------------------------

/// `const NAME = <int>;` or a product of ints (with `_` separators), declared
/// EXACTLY once in [code] (tsCodeOnly text). Throws on anything else.
int tsConst(String code, String name) {
  final re = RegExp('(?:export\\s+)?const\\s+$name\\s*(?::\\s*\\w+\\s*)?=\\s*([^;]+);');
  final hits = re.allMatches(code).toList();
  if (hits.length != 1) throw StateError('$name declared ${hits.length} times (want 1)');
  final expr = hits.single.group(1)!.trim();
  if (!RegExp(r'^[\d_]+(\s*\*\s*[\d_]+)*$').hasMatch(expr)) {
    throw StateError('$name = $expr is not an integer literal or a product of them');
  }
  return expr.split('*').map((t) => int.parse(t.trim().replaceAll('_', ''))).reduce((a, b) => a * b);
}

/// `key: N` inside the `const NAME ... = { ... }` object literal, once.
int tsObjectKey(String code, String name, String key) {
  final m = RegExp('const\\s+$name\\b[^=]*=\\s*\\{([^}]*)\\}').firstMatch(code);
  if (m == null) throw StateError('$name object literal not found');
  final hits = RegExp('\\b$key\\s*:\\s*(\\d+)').allMatches(m.group(1)!).toList();
  if (hits.length != 1) throw StateError('$name.$key appears ${hits.length} times');
  return int.parse(hits.single.group(1)!);
}

/// Quoted strings on Dart code lines (a comment line, or text after a `//`
/// outside quotes, is not code).
List<String> dartStrings(String text) {
  final out = <String>[];
  for (final raw in text.split('\n')) {
    final t = raw.trimLeft();
    if (t.startsWith('//') || t.startsWith('*') || t.startsWith('/*')) continue;
    for (final m in RegExp('\'([^\']*)\'|"([^"]*)"').allMatches(raw)) {
      final before = raw.substring(0, m.start);
      if (before.contains('//')) break;
      out.add(m.group(1) ?? m.group(2)!);
    }
  }
  return out;
}

List<String> tsStrings(String text) =>
    [for (final l in tsStringLiterals(text)) if (!l.isImport) l.text];

/// The one capture of [re] across [strings]; throws unless exactly one string matches.
int oneNumber(Iterable<String> strings, RegExp re, String what) {
  final hits = [for (final s in strings) ...re.allMatches(s)];
  if (hits.length != 1) throw StateError('$what: ${hits.length} matches (want 1)');
  return int.parse(hits.single.group(1)!);
}

// --- SQL --------------------------------------------------------------------

String stripSql(String s) => s.split('\n').map((l) {
      final i = l.indexOf('--');
      return i >= 0 ? l.substring(0, i) : l;
    }).join('\n');

/// The body of the LAST migration (by leading number) that defines [fn], with
/// or without a `public.` / `private.` schema prefix. Throws when none does or
/// when a timestamp-named migration (8+ leading digits) defines it.
String sqlFunction(Map<String, String> repo, String fn) {
  final def = RegExp('CREATE\\s+(?:OR\\s+REPLACE\\s+)?FUNCTION\\s+(?:public\\.|private\\.)?$fn\\b');
  var best = -1;
  String? bestBody;
  for (final e in repo.entries) {
    if (!e.key.startsWith('supabase/migrations/') || !e.key.endsWith('.sql')) continue;
    final body = stripSql(e.value);
    final m = def.firstMatch(body);
    if (m == null) continue;
    final base = e.key.split('/').last;
    final digits = RegExp(r'^(\d+)').firstMatch(base)?.group(1) ?? '';
    if (digits.length >= 8) throw StateError('$base (timestamp-named) defines $fn: order it by hand');
    final n = int.parse(digits);
    if (n <= best) continue;
    final rest = body.substring(m.start);
    final tag = RegExp(r'\$([A-Za-z_][A-Za-z0-9_]*)?\$').firstMatch(rest);
    if (tag == null) throw StateError('$base: $fn has no dollar-quoted body');
    final close = rest.indexOf(tag.group(0)!, tag.end);
    if (close < 0) throw StateError('$base: $fn body never closes');
    best = n;
    bestBody = rest.substring(0, close + tag.group(0)!.length);
  }
  if (bestBody == null) throw StateError('no migration defines $fn');
  return bestBody;
}

// ---------------------------------------------------------------------------
// The checks (pure over a path -> text map)
// ---------------------------------------------------------------------------

Map<String, String> loadRepo() {
  final out = <String, String>{};
  void walk(String root, bool Function(String) want) {
    for (final e in Directory(root).listSync(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final p = e.path.replaceAll('\\', '/');
      if (p.split('/').any((s) => s.startsWith('.') || s == 'node_modules')) continue;
      if (want(p)) out[p] = e.readAsStringSync();
    }
  }

  walk('supabase/functions', (p) => p.endsWith('.ts'));
  walk('supabase/migrations', (p) => p.endsWith('.sql'));
  walk('lib', (p) => p.endsWith('.dart'));
  return out;
}

bool _isTsTest(String p) =>
    p.endsWith('_test.ts') || p.endsWith('.test.ts') || p.contains('/__tests__/');

int get appMonthlyDays => _daysOf('monthly');
int get appYearlyDays => _daysOf('yearly');
int _daysOf(String plan) {
  final now = DateTime(2026, 6, 15, 12);
  return DateTime.parse(estimatePaidEndDate(plan: plan, now: now)).difference(now).inDays;
}

/// The window of the app's referral eligibility, in days, from its probes.
int appReferralWindow() {
  final now = DateTime.now();
  final probes = <Duration, int>{
    const Duration(days: 1): 6,
    const Duration(days: 6, hours: 1): 1,
    const Duration(days: 7): 0,
    const Duration(days: 10): 0,
    const Duration(days: -3): 7,
  };
  for (final e in probes.entries) {
    final got = ReferralEligibility.computeDaysRemaining(now.subtract(e.key));
    if (got != e.value) throw StateError('computeDaysRemaining(now - ${e.key}) = $got (want ${e.value})');
  }
  return ReferralEligibility.computeDaysRemaining(now);
}

/// The plan name of the nearest string literal before [offset] (within 200 chars).
String planBefore(List<TsLiteral> lits, int offset) {
  final cands = lits.where((l) => !l.isImport && l.end <= offset && offset - l.end < 200 &&
      (l.text == 'monthly' || l.text == 'yearly'));
  if (cands.isEmpty) throw StateError('no plan literal before offset $offset');
  return cands.last.text;
}

String _other(String plan) => plan == 'monthly' ? 'yearly' : 'monthly';

List<String> checkPrices(Map<String, String> repo) {
  final out = <String>[];
  final m = AppConstants.monthlyPriceInr * 100;
  final y = AppConstants.yearlyPriceInr * 100;
  for (final f in const [kOrder, kWebhook, kVerify, kHarness]) {
    final code = tsCodeOnly(repo[f]!);
    try {
      if (tsConst(code, 'MONTHLY_PAISE') != m) out.add('P1 $f: MONTHLY_PAISE != ${AppConstants.monthlyPriceInr} * 100');
      if (tsConst(code, 'YEARLY_PAISE') != y) out.add('P1 $f: YEARLY_PAISE != ${AppConstants.yearlyPriceInr} * 100');
    } on StateError catch (e) {
      out.add('P1 $f: ${e.message}');
    }
  }
  // Polarity, read on the comment-blanked source (string literals kept, so the
  // plan names are read in place; a match starting inside a literal is skipped).
  for (final f in const [kOrder, kWebhook, kVerify]) {
    final src = repo[f]!;
    final text = tsCommentsBlanked(src);
    final code = tsCodeOnly(src);
    final lits = tsStringLiterals(src);
    bool inLiteral(Match m) => lits.any((l) => l.offset <= m.start && m.start < l.end);
    // `plan === "<p>" ? MONTHLY_PAISE : YEARLY_PAISE`.
    final ternaries = RegExp(r'plan\s*===\s*("|\x27)(\w+)\1\s*\?\s*(MONTHLY_PAISE|YEARLY_PAISE)\s*:\s*(MONTHLY_PAISE|YEARLY_PAISE)')
        .allMatches(text)
        .where((m) => !inLiteral(m))
        .toList();
    for (final t in ternaries) {
      final plan = t.group(2)!;
      final want = plan == 'monthly' ? 'MONTHLY_PAISE' : 'YEARLY_PAISE';
      if (t.group(3) != want) out.add('P1 $f: the "$plan" arm of a price ternary is ${t.group(3)}');
    }
    // `=== MONTHLY_PAISE) { return { plan: "monthly", ..., originalPaise: MONTHLY_PAISE`.
    final returns = RegExp(
            r'===\s*(MONTHLY_PAISE|YEARLY_PAISE|discountedMonthly|discountedYearly)\s*\)\s*\{\s*return\s*\{\s*plan:\s*("|\x27)(\w+)\2\s*,[^}]*?originalPaise:\s*(MONTHLY_PAISE|YEARLY_PAISE)')
        .allMatches(text)
        .where((m) => !inLiteral(m))
        .toList();
    for (final r in returns) {
      final isMonthly = r.group(1)!.toLowerCase().contains('monthly');
      final plan = r.group(3)!;
      if ((plan == 'monthly') != isMonthly) out.add('P1 $f: a return after `=== ${r.group(1)}` names plan "$plan"');
      if ((r.group(4) == 'MONTHLY_PAISE') != isMonthly) out.add('P1 $f: a return after `=== ${r.group(1)}` has originalPaise ${r.group(4)}');
    }
    // Every *_PAISE use is a read shape: a new one must be read, then the count updated.
    final uses = RegExp(r'\b(MONTHLY_PAISE|YEARLY_PAISE)\b').allMatches(code).length;
    final shape = kPaiseShapes[f]!;
    if (ternaries.length != shape.$1 || returns.length != shape.$2 || uses != shape.$3) {
      out.add('P1 $f: ${ternaries.length} ternaries / ${returns.length} returns / $uses *_PAISE uses (pinned ${shape.$1} / ${shape.$2} / ${shape.$3})');
    }
  }
  return out;
}

List<String> checkOtherPrices(Map<String, String> repo) {
  final out = <String>[];
  for (final f in const [kAdmin, kTelegram]) {
    final code = tsCodeOnly(repo[f]!);
    try {
      if (tsConst(code, 'MONTHLY_PRICE_INR') != AppConstants.monthlyPriceInr) out.add('P2 $f: MONTHLY_PRICE_INR');
      if (tsConst(code, 'YEARLY_PRICE_INR') != AppConstants.yearlyPriceInr) out.add('P2 $f: YEARLY_PRICE_INR');
    } on StateError catch (e) {
      out.add('P2 $f: ${e.message}');
    }
  }
  try {
    final code = tsCodeOnly(repo[kDigest]!);
    if (tsObjectKey(code, 'PLAN_PRICES_RUPEES', 'monthly') != AppConstants.monthlyPriceInr) out.add('P2 PLAN_PRICES_RUPEES.monthly');
    if (tsObjectKey(code, 'PLAN_PRICES_RUPEES', 'yearly') != AppConstants.yearlyPriceInr) out.add('P2 PLAN_PRICES_RUPEES.yearly');
  } on StateError catch (e) {
    out.add('P2 $kDigest: ${e.message}');
  }
  final prices = <int>{};
  for (final s in tsStrings(repo[kLegacy]!)) {
    for (final m in RegExp(r'₹([\d,]+)').allMatches(s)) {
      final n = int.parse(m.group(1)!.replaceAll(',', ''));
      if (n != AppConstants.monthlyPriceInr && n != AppConstants.yearlyPriceInr) {
        out.add('P2 $kLegacy: ₹$n is not an app price');
      }
      prices.add(n);
    }
  }
  if (!prices.contains(AppConstants.monthlyPriceInr) || !prices.contains(AppConstants.yearlyPriceInr)) {
    out.add('P2 $kLegacy: the OFF-path coach text no longer states both app prices');
  }
  return out;
}

List<String> checkPlanDays(Map<String, String> repo) {
  final out = <String>[];
  final want = {'monthly': appMonthlyDays, 'yearly': appYearlyDays};
  for (final f in const [kWebhook, kVerify]) {
    final src = repo[f]!;
    final lits = tsStringLiterals(src);
    final code = tsCodeOnly(src);
    final literals = RegExp(r'\b(30|365)\b').allMatches(code).length;
    final text = tsCommentsBlanked(src);
    final setDates = RegExp(r'setDate\(\s*endDate\.getDate\(\)\s*\+\s*(\d+)\s*\)').allMatches(text).toList();
    final plains = RegExp(r'plainEndDate\(\s*now\s*,\s*plan\s*===\s*("|\x27)(\w+)\1\s*\?\s*(\d+)\s*:\s*(\d+)\s*\)')
        .allMatches(text).toList();
    final allPlainCalls = RegExp(r'plainEndDate\(').allMatches(code).length;
    if (setDates.length != 2) out.add('P3 $f: ${setDates.length} setDate(endDate.getDate() + N) sites (want 2)');
    if (plains.length != 1 || allPlainCalls != 1) {
      out.add('P3 $f: ${plains.length} read plainEndDate ternaries of $allPlainCalls calls (want 1 of 1)');
    }
    if (literals != setDates.length + 2 * plains.length) {
      out.add('P3 $f: $literals 30 / 365 literals, the read shapes hold ${setDates.length + 2 * plains.length}');
    }
    // The pair is `if (plan === "<p>") { first } else { second }`: the first site
    // is the plan the `if` names, the second its other plan.
    if (setDates.length == 2) {
      final p = planBefore(lits, setDates.first.start);
      for (final (s, plan) in [(setDates.first, p), (setDates.last, _other(p))]) {
        if (int.parse(s.group(1)!) != want[plan]) out.add('P3 $f: the $plan branch adds ${s.group(1)} days (app ${want[plan]})');
      }
    }
    for (final t in plains) {
      final plan = t.group(2)!;
      if (int.parse(t.group(3)!) != want[plan] || int.parse(t.group(4)!) != want[_other(plan)]) {
        out.add('P3 $f: plainEndDate arms ${t.group(3)} / ${t.group(4)} for "$plan" (app ${want[plan]} / ${want[_other(plan)]})');
      }
    }
  }
  // P3b: the stacked (ON) path's days.
  try {
    final body = sqlFunction(repo, 'record_paid_subscription');
    for (final plan in const ['monthly', 'yearly']) {
      final m = RegExp("'$plan'\\s*THEN\\s*v_days\\s*:=\\s*(\\d+)").firstMatch(body) ??
          RegExp("'$plan'[^;]*?v_days\\s*:=\\s*(\\d+)", dotAll: true).firstMatch(body);
      if (m == null) {
        out.add('P3b record_paid_subscription: no v_days for $plan');
      } else if (int.parse(m.group(1)!) != want[plan]) {
        out.add('P3b record_paid_subscription: $plan v_days ${m.group(1)} (app ${want[plan]})');
      }
    }
  } on StateError catch (e) {
    out.add('P3b ${e.message}');
  }
  return out;
}

List<String> checkSwaps(Map<String, String> repo) {
  final out = <String>[];
  try {
    final idx = tsCodeOnly(repo[kSwapIndex]!);
    final logic = tsCodeOnly(repo[kSwapLogic]!);
    if (tsConst(idx, 'FREE_LIMIT') != DaySwapAllowance.freeLimit) out.add('P4 $kSwapIndex: FREE_LIMIT');
    if (tsConst(idx, 'PRO_LIMIT') != DaySwapAllowance.proLimit) out.add('P4 $kSwapIndex: PRO_LIMIT');
    if (tsConst(logic, 'FREE_DAY_SWAP_LIMIT') != DaySwapAllowance.freeLimit) out.add('P4 $kSwapLogic: FREE_DAY_SWAP_LIMIT');
    if (tsConst(logic, 'PRO_DAY_SWAP_LIMIT') != DaySwapAllowance.proLimit) out.add('P4 $kSwapLogic: PRO_DAY_SWAP_LIMIT');
    final routing = tsStringLiterals(repo[kRouting]!);
    final line = routing.where((l) => !l.isImport && l.text.contains('You have')).map((l) => l.text);
    if (oneNumber(line, RegExp(r'You have (\d+) swap'), 'DAY_SWAP_FREE_FALLBACK_LINE') != DaySwapAllowance.freeLimit) {
      out.add('P4 $kRouting: DAY_SWAP_FREE_FALLBACK_LINE states another free allowance');
    }
    if (oneNumber([DaySwapCopy.spentBodyFree], RegExp(r'PRO gets (\d+) swaps'), 'spentBodyFree') != DaySwapAllowance.proLimit) {
      out.add('P4 DaySwapCopy.spentBodyFree states another PRO allowance');
    }
  } on StateError catch (e) {
    out.add('P4 ${e.message}');
  }
  return out;
}

/// The referral numbers of the server and the migrations.
({int window, int granted, int conversion, int vest, int monthly, int yearly}) serverReferral(Map<String, String> repo) {
  final code = tsCodeOnly(repo[kReferral]!);
  final windowMs = tsConst(code, 'SIGNUP_WINDOW_MS');
  if (windowMs % 86400000 != 0) throw StateError('SIGNUP_WINDOW_MS is not whole days');
  final body = sqlFunction(repo, 'process_referral_conversions');
  int interval(String name) {
    final m = RegExp("$name\\s+CONSTANT\\s+interval\\s*:=\\s*interval\\s*'(\\d+) days'").firstMatch(body);
    if (m == null) throw StateError('process_referral_conversions: no $name');
    return int.parse(m.group(1)!);
  }

  final cases = RegExp(r"CASE\s+calc\.plan\s+WHEN\s+'yearly'\s+THEN\s+(\d+)\s+WHEN\s+'monthly'\s+THEN\s+(\d+)\s+END")
      .allMatches(body)
      .toList();
  if (cases.isEmpty) throw StateError('process_referral_conversions: no reward CASE');
  if (cases.map((c) => '${c.group(1)}/${c.group(2)}').toSet().length != 1) {
    throw StateError('process_referral_conversions: the reward CASE texts differ');
  }
  return (
    window: windowMs ~/ 86400000,
    granted: tsConst(code, 'DAYS_GRANTED'),
    conversion: interval('c_window'),
    vest: interval('c_vest'),
    monthly: int.parse(cases.first.group(2)!),
    yearly: int.parse(cases.first.group(1)!),
  );
}

List<String> checkReferral(Map<String, String> repo) {
  final out = <String>[];
  try {
    final s = serverReferral(repo);
    final app = appReferralWindow();
    if (s.window != app) out.add('P5 SIGNUP_WINDOW_MS is ${s.window} days, the app window $app');
    if (s.granted != app) out.add('P5 DAYS_GRANTED ${s.granted} != the app window $app');
    final d = ReferralCopy.inviteDescription;
    void anchored(String text, String pattern, int want, String what) {
      final n = oneNumber([text], RegExp(pattern), what);
      if (n != want) out.add('P5 $what states $n (want $want)');
    }

    anchored(d, r'within (\d+) days of signing up', s.window, 'inviteDescription window');
    anchored(d, r'get (\d+) days of PRO', s.granted, 'inviteDescription grant');
    anchored(d, r'subscribe within (\d+) days', s.conversion, 'inviteDescription conversion window');
    anchored(d, r'you get (\d+) days too', s.monthly, 'inviteDescription monthly reward');
    anchored(d, r'\((\d+) for the yearly plan\)', s.yearly, 'inviteDescription yearly reward');
    if (!d.contains('a week after their first payment') || s.vest != 7) {
      out.add('P5 inviteDescription "a week after" vs c_vest ${s.vest} days');
    }
    anchored(ReferralCopy.codeApplied, r'\+(\d+) days PRO', s.granted, 'codeApplied');
    anchored(tsStrings(repo[kReferral]!).join('\n'), r'within (\d+) days of signup', s.window, 'redeem-referral refusal');
    anchored(dartStrings(repo[kWelcome]!).join('\n'), r'within (\d+) days of signup', s.window, 'welcome_screen');
    final allowed = {s.window, s.granted, s.conversion, s.vest, s.monthly, s.yearly};
    for (final (file, text, n) in referralScan(repo)) {
      if (!allowed.contains(n)) out.add('S-ref $file: "$text" states $n days (allowed $allowed)');
    }
  } on StateError catch (e) {
    out.add('P5 ${e.message}');
  }
  return out;
}

final RegExp _refKeyword =
    RegExp(r'referral|invite|recruit|signup|sign up|signing up|days of PRO|days PRO', caseSensitive: false);

/// Every (file, string, N) of an `N day(s)` in a referral-keyword string.
List<(String, String, int)> referralScan(Map<String, String> repo) => _scan(repo, _refKeyword, RegExp(r'(\d+)[ -]days?\b'));

/// Every (file, string, N) of an `N swap(s)` in a string holding `swap`.
List<(String, String, int)> swapScan(Map<String, String> repo) =>
    _scan(repo, RegExp('swap', caseSensitive: false), RegExp(r'(\d+) swaps?\b'));

List<(String, String, int)> _scan(Map<String, String> repo, RegExp keyword, RegExp number) {
  final out = <(String, String, int)>[];
  final keys = repo.keys.toList()..sort();
  for (final p in keys) {
    final List<String> strings;
    if (p.startsWith('lib/') && p.endsWith('.dart')) {
      strings = dartStrings(repo[p]!);
    } else if (p.startsWith('supabase/functions/') && p.endsWith('.ts') && !_isTsTest(p)) {
      if (!keyword.hasMatch(repo[p]!)) continue;
      strings = tsStrings(repo[p]!);
    } else {
      continue;
    }
    // One line of a string is the unit: a long template (the coach manual) holds
    // a keyword in one line and unrelated day counts in others.
    for (final s in [for (final x in strings) ...x.split(RegExp(r'\n|\\n'))]) {
      if (!keyword.hasMatch(s)) continue;
      for (final m in number.allMatches(s)) {
        out.add((p, s, int.parse(m.group(1)!)));
      }
    }
  }
  return out;
}

List<String> checkSwapScan(Map<String, String> repo) => [
      for (final (file, text, n) in swapScan(repo))
        if (n != DaySwapAllowance.freeLimit && n != DaySwapAllowance.proLimit) 'S-swap $file: "$text" states $n swaps',
    ];

List<String> checkBodyComposition(Map<String, String> repo) {
  final out = <String>[];
  try {
    final src = repo[kBodyComp]!;
    final code = tsCodeOnly(src);
    final since = RegExp(r'daysSince\s*<\s*(\d+)').allMatches(code).toList();
    final ms = RegExp(r'(\d+)\s*\*\s*86_?400_?000').allMatches(code).toList();
    if (since.length != 1 || ms.length != 1) throw StateError('body composition: ${since.length} / ${ms.length} interval sites (want 1 / 1)');
    final message = oneNumber(tsStrings(src), RegExp(r'once every (\d+) days'), 'body composition message');
    final app = oneNumber(dartStrings(repo[kEditProfile]!), RegExp(r'Try again in (\d+) days'), 'edit_profile fallback');
    for (final n in [int.parse(since.single.group(1)!), int.parse(ms.single.group(1)!), message]) {
      if (n != app) out.add('P6 $kBodyComp states $n days, the app fallback $app');
    }
  } on StateError catch (e) {
    out.add('P6 ${e.message}');
  }
  return out;
}

List<String> allProblems(Map<String, String> repo) => [
      ...checkPrices(repo),
      ...checkOtherPrices(repo),
      ...checkPlanDays(repo),
      ...checkSwaps(repo),
      ...checkSwapScan(repo),
      ...checkReferral(repo),
      ...checkBodyComposition(repo),
    ];

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

final Map<String, String> _repo = loadRepo();

Map<String, String> _with(String path, String Function(String) edit) {
  final before = _repo[path]!;
  final after = edit(before);
  expect(after, isNot(before), reason: 'mutant did not apply to $path');
  return {..._repo, path: after};
}

String _once(String text, String from, String to) {
  final at = text.indexOf(from);
  expect(at, greaterThanOrEqualTo(0), reason: 'anchor not found: $from');
  expect(text.indexOf(from, at + 1), -1, reason: 'anchor not unique: $from');
  return text.replaceFirst(from, to);
}

void _redWith(Map<String, String> repo, String expected, String label) {
  final p = allProblems(repo);
  expect(p.any((x) => x.contains(expected)), isTrue, reason: '$label did not report "$expected"; got $p');
}

void main() {
  test('the constants table holds (P1-P6, S-ref, S-swap)', () {
    expect(allProblems(_repo), isEmpty);
  });

  test('the app values the pins compare with', () {
    expect(AppConstants.monthlyPriceInr, 349);
    expect(AppConstants.yearlyPriceInr, 2999);
    expect(appMonthlyDays, 30);
    expect(appYearlyDays, 365);
    expect(appReferralWindow(), 7);
    expect([DaySwapAllowance.freeLimit, DaySwapAllowance.proLimit], [1, 3]);
  });

  test('the scans see the copy (counts pinned: a new string forces a reading)', () {
    final ref = referralScan(_repo);
    final swap = swapScan(_repo);
    // ignore: avoid_print
    print('S-ref ${ref.length}: ${ref.map((r) => '${r.$1.split('/').last}=${r.$3}').join(', ')}');
    // ignore: avoid_print
    print('S-swap ${swap.length}: ${swap.map((r) => '${r.$1.split('/').last}=${r.$3}').join(', ')}');
    expect(ref.length, kRefScanCount, reason: 'S-ref hit count changed: read the new string, then update the count');
    expect(swap.length, kSwapScanCount, reason: 'S-swap hit count changed: read the new string, then update the count');
  });

  group('price mutants', () {
    test('each payment file and the harness', () {
      for (final f in const [kOrder, kWebhook, kVerify, kHarness]) {
        _redWith(_with(f, (s) => s.replaceFirst('34900', '34800')), 'P1 $f: MONTHLY_PAISE', 'monthly $f');
      }
      _redWith(_with(kOrder, (s) => s.replaceFirst('299900', '299800')), 'P1 $kOrder: YEARLY_PAISE', 'yearly');
      _redWith(_with(kWebhook, (s) => '$s\nconst MONTHLY_PAISE = 34900;\n'), 'declared 2 times', 'second declaration');
      _redWith(_with(kWebhook, (s) => s.replaceFirst(RegExp(r'const MONTHLY_PAISE = 34900;'), 'const MONTHLY_PAISE = BASE;')),
          'is not an integer literal', 'identifier initialiser');
    });

    test('price polarity: a ternary or a return swapped', () {
      _redWith(_with(kOrder, (s) => s.replaceFirst(RegExp(r'\?\s*MONTHLY_PAISE\s*:\s*YEARLY_PAISE'), '? YEARLY_PAISE : MONTHLY_PAISE')),
          'arm of a price ternary', 'order ternary');
      _redWith(_with(kVerify, (s) => s.replaceFirstMapped(RegExp(r'(===\s*MONTHLY_PAISE\s*\)\s*\{\s*return\s*\{\s*plan:\s*)"monthly"'), (m) => '${m[1]}"yearly"')),
          'names plan "yearly"', 'verify return plan');
      _redWith(_with(kWebhook, (s) => s.replaceFirst('plan: "yearly", promoApplied: true, promoCode, originalPaise: YEARLY_PAISE', 'plan: "yearly", promoApplied: true, promoCode, originalPaise: MONTHLY_PAISE')),
          'has originalPaise MONTHLY_PAISE', 'webhook originalPaise');
      _redWith(_with(kVerify, (s) => s.replaceFirst(RegExp(r'if \(amountPaise === YEARLY_PAISE\) \{\s*return [^\n]*\n\s*\}'), '')),
          '3 returns', 'verify return deleted');
      _redWith(_with(kOrder, (s) => s.replaceFirst('let amountPaise = plan === "monthly" ? MONTHLY_PAISE : YEARLY_PAISE;', 'let amountPaise = pick(plan, MONTHLY_PAISE, YEARLY_PAISE);')),
          '0 ternaries', 'order ternary rewritten');
    });

    test('founder-only prices and the OFF-path coach text', () {
      _redWith(_with(kAdmin, (s) => s.replaceFirst('MONTHLY_PRICE_INR = 349', 'MONTHLY_PRICE_INR = 399')), 'MONTHLY_PRICE_INR', 'admin');
      _redWith(_with(kTelegram, (s) => s.replaceFirst('YEARLY_PRICE_INR = 2999', 'YEARLY_PRICE_INR = 2499')), 'YEARLY_PRICE_INR', 'telegram');
      _redWith(_with(kDigest, (s) => s.replaceFirst('monthly: 349', 'monthly: 399')), 'PLAN_PRICES_RUPEES.monthly', 'digest');
      _redWith(_with(kLegacy, (s) => s.replaceFirst('₹2,999/year', '₹2,499/year')), 'is not an app price', 'legacy ₹');
    });
  });

  group('plan-day mutants', () {
    test('a pair arm, a ternary arm, a new site, a condition plan', () {
      _redWith(_with(kWebhook, (s) => s.replaceFirst('getDate() + 365', 'getDate() + 366')), 'the yearly branch adds 366', 'webhook pair');
      _redWith(_with(kVerify, (s) => s.replaceFirst('plan === "yearly" ? 365 : 30', 'plan === "yearly" ? 30 : 365')),
          'plainEndDate arms', 'verify ternary');
      _redWith(_with(kWebhook, (s) => '$s\nfunction zz(endDate: Date) { endDate.setDate(endDate.getDate() + 31); }\n'),
          'setDate(endDate.getDate() + N) sites', 'new + 31 site');
      _redWith(_with(kWebhook, (s) => _once(s, 'if (plan === "monthly") {\n      endDate', 'if (plan === "yearly") {\n      endDate')),
          'branch adds', 'condition plan changed');
    });

    test('the stacked path days (migration 161)', () {
      const mig = 'supabase/migrations/161_record_paid_subscription.sql';
      _redWith(_with(mig, (s) => s.replaceFirst('v_days := 365', 'v_days := 366')), 'P3b record_paid_subscription: yearly', 'v_days');
    });
  });

  group('swap mutants', () {
    test('the enforcing pair, the canonical pair, the coach line, the scan', () {
      _redWith(_with(kSwapIndex, (s) => s.replaceFirst('const PRO_LIMIT = 3', 'const PRO_LIMIT = 4')), 'PRO_LIMIT', 'index PRO');
      _redWith(_with(kSwapLogic, (s) => s.replaceFirst('FREE_DAY_SWAP_LIMIT = 1', 'FREE_DAY_SWAP_LIMIT = 2')), 'FREE_DAY_SWAP_LIMIT', 'logic');
      _redWith(_with(kRouting, (s) => s.replaceFirst('You have 1 swap this week', 'You have 2 swap this week')),
          'DAY_SWAP_FREE_FALLBACK_LINE states', 'routing line');
      _redWith(_with('lib/core/services/day_swap/day_swap_copy.dart', (s) => '$s\nconst zz = "PRO gets 5 swaps a week";\n'),
          'states 5 swaps', 'a new swap string');
    });
  });

  group('referral mutants', () {
    test('server constants, the refusal, the SQL, the welcome line, a new string', () {
      _redWith(_with(kReferral, (s) => s.replaceFirst('DAYS_GRANTED = 7', 'DAYS_GRANTED = 8')), 'DAYS_GRANTED 8', 'granted');
      _redWith(_with(kReferral, (s) => s.replaceFirst('7 * 24 * 60 * 60 * 1000', '8 * 24 * 60 * 60 * 1000')),
          'SIGNUP_WINDOW_MS is 8 days', 'window factor');
      _redWith(_with(kReferral, (s) => s.replaceFirst('within 7 days of signup', 'within 8 days of signup')),
          'redeem-referral refusal states 8', 'refusal');
      _redWith(_with(kWelcome, (s) => s.replaceFirst('within 7 days of signup', 'within 6 days of signup')),
          'welcome_screen states 6', 'welcome');
      const mig = 'supabase/migrations/182_play_subscriptions.sql';
      _redWith(_with(mig, (s) => s.replaceFirst("c_window             CONSTANT interval := interval '90 days'", "c_window             CONSTANT interval := interval '60 days'")),
          'conversion window states 90', 'c_window');
      _redWith(_with(mig, (s) => s.replaceFirst("c_vest               CONSTANT interval := interval '7 days'", "c_vest               CONSTANT interval := interval '5 days'")),
          'c_vest 5', 'c_vest');
      // The first `IS DISTINCT FROM (CASE` is the live line 328 (line 788 is a comment).
      _redWith(_with(mig, (s) => s.replaceFirst("IS DISTINCT FROM (CASE calc.plan WHEN 'yearly' THEN 30", "IS DISTINCT FROM (CASE calc.plan WHEN 'yearly' THEN 31")),
          'reward CASE texts differ', 'second CASE');
      _redWith(_with(mig, (s) => s.replaceFirst("referrer_reward_days = CASE calc.plan WHEN 'yearly' THEN 30", "referrer_reward_days = CASE calc.plan WHEN 'yearly' THEN 31")),
          'reward CASE texts differ', 'first CASE');
      _redWith(_with('lib/core/copy/referral_copy.dart', (s) => '$s\nconst zz = "Invite a friend: 8 days of PRO";\n'),
          'states 8 days', 'a new referral string');
    });
  });

  group('body composition mutants', () {
    test('the server interval, its message, the app fallback', () {
      _redWith(_with(kBodyComp, (s) => s.replaceFirst('daysSince < 30', 'daysSince < 28')), 'states 28 days', 'daysSince');
      _redWith(_with(kBodyComp, (s) => s.replaceFirst('once every 30 days', 'once every 31 days')), 'states 31 days', 'message');
      _redWith(_with(kEditProfile, (s) => s.replaceFirst('Try again in 30 days.', 'Try again in 31 days.')),
          'the app fallback 31', 'fallback');
    });
  });

  test('readers: an identifier product, an object key twice', () {
    expect(() => tsConst('const A = 2 * B;', 'A'), throwsStateError);
    expect(tsConst('const A = 86_400_000;', 'A'), 86400000);
    expect(() => tsObjectKey('const P = { monthly: 1, monthly: 2 };', 'P', 'monthly'), throwsStateError);
  });
}

/// Per payment file: (price ternaries, `=== price) { return` shapes, *_PAISE uses),
/// measured on the base tree (2 declarations + the read shapes + 2 discounted).
const Map<String, (int, int, int)> kPaiseShapes = {
  kOrder: (1, 0, 4),
  kWebhook: (1, 4, 12),
  kVerify: (0, 4, 10),
};

// The scan counts on the base tree (read once; a change must be read and the count updated).
const int kRefScanCount = 12;
const int kSwapScanCount = 3;
