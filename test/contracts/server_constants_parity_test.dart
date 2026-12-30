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
// Beside each value, its USES are pinned (the plan each price or day count is
// applied to, `isPro ? PRO : FREE`, the referral window compare and grant, the
// SQL interval uses), so a swapped or re-spelt use reddens, not only a changed
// declaration. SQL definitions are found in any case, quoted or not, with block
// and line comments stripped.
//
// Every source line that mentions a pinned number (or a name derived from it)
// is also pinned whole (kUseLines), and the six SQL functions by a body
// fingerprint (kSqlFingerprints): the hand-written shape pins of rounds 3 to 6
// were each open on one side, so the line pins close what they cannot name.
// When one reddens, READ the changed line, then update the pin.
//
// Stated limits:
//   - A line that mentions none of the names is not line-pinned (a new `if`
//     guard on its own line in a TS file); the shape pins and the fingerprints
//     (SQL) cover the known ones. A use through an alias is not followed.
//   - The scans S-ref, S-swap and the rupee scan read quoted strings on Dart
//     code lines and TS string literals, one line of a string at a time, with
//     a keyword (S-ref, S-swap) on that line; a number on a line without a
//     keyword, a number in words ("a week", "seven days") or a Dart string
//     split across lines is not seen. The anchored pins cover the known ones,
//     and the per-file hit pins force a reading of any new or moved string.
//   - A price as `\u{20B9}` or in a Dart triple-quoted string is not read; a
//     Dart string with a nested-quote interpolation (`'${a['x']} 7 days'`) is
//     split at the inner quote by dartStrings.
//   - parity_text_legacy.ts is slated for deletion (OI-552 / OI-556): remove
//     its kLegacy pins here in the same batch (checkOtherPrices, the
//     rupeeScan list, three mutants); a missing file says so by name.
//   - supabase/migrations/all_migrations_combined.sql has no leading number: if
//     it ever defines a pinned function, the lookup refuses (by design).
//   - redeem_referral_atomic (migration 182) and consume_quota (migration 128)
//     are fingerprinted whole; neither holds a day or limit literal (they take
//     p_days / p_limit from the caller, pinned here as DAYS_GRANTED / limit).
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
/// OI-608: the one promo-price rule the three payment functions call (`discountedPaise`).
const String kPromoPrice = 'supabase/functions/_shared/promo_price.ts';
const String kHarness = 'supabase/functions/_shared/payment_writer_harness.ts';
const String kAdmin = 'supabase/functions/admin-dashboard-data/index.ts';
const String kTelegram = 'supabase/functions/telegram-admin-bot/index.ts';
const String kDigest = 'supabase/functions/_shared/founder_digest_content.ts';
const String kLegacy = 'supabase/functions/_shared/parity_text_legacy.ts';
const String kSwapIndex = 'supabase/functions/consume-day-swap/index.ts';
const String kSwapLogic = 'supabase/functions/consume-day-swap/logic.ts';
const String kRouting = 'supabase/functions/_shared/day_swap_routing.ts';
const String kReferral = 'supabase/functions/redeem-referral/index.ts';
const String kAlert = 'supabase/functions/_shared/payment_alert.ts';
const String kBodyComp ='supabase/functions/assess-body-composition/index.ts';
const String kScanGate = 'supabase/functions/assess-body-composition/scan_gate.ts';
const String kPaywallSheet = 'lib/shared/widgets/paywall_sheet.dart';
const String kManual = 'supabase/functions/_shared/captain_manual.ts';
/// Said by every pin failure: where the pins live.
const String kPinHint = ' [pins: kUseLines / kSqlFingerprints / kRefScanFiles / kSwapScanFiles in test/contracts/server_constants_parity_test.dart: read the change, then update]';
const String kStacking = 'supabase/functions/_shared/subscription_stacking.ts';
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
  // The whole value up to the next comma / brace / newline: `349.5`, `349 * 100` are not 349.
  final hits = RegExp('\\b$key\\s*:\\s*([^,}\\n]+)').allMatches(m.group(1)!).toList();
  if (hits.length != 1) throw StateError('$name.$key appears ${hits.length} times');
  final v = hits.single.group(1)!.trim();
  if (!RegExp(r'^[\d_]+$').hasMatch(v)) throw StateError('$name.$key = $v is not an integer literal');
  return int.parse(v.replaceAll('_', ''));
}

/// Quoted strings on Dart code lines, read with a small scanner: a backslash
/// escapes the next character, a `//` inside quotes is text, a `//` outside
/// quotes ends the line's code; a comment line is skipped.
final Map<String, List<String>> _dartStringsMemo = Map.identity();

List<String> dartStrings(String text) => _dartStringsMemo[text] ??= _dartStrings(text);

List<String> _dartStrings(String text) {
  final out = <String>[];
  for (final raw in text.split('\n')) {
    final t = raw.trimLeft();
    if (t.startsWith('//') || t.startsWith('*') || t.startsWith('/*')) continue;
    if (!raw.contains('\'') && !raw.contains('"')) continue;
    String? quote;
    final cur = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final c = raw[i];
      if (quote == null) {
        if (c == '/' && i + 1 < raw.length && raw[i + 1] == '/') break;
        if (c == '\'' || c == '"') quote = c;
      } else if (c == '\\' && i + 1 < raw.length) {
        cur.write(raw[++i]);
      } else if (c == quote) {
        out.add(cur.toString());
        cur.clear();
        quote = null;
      } else {
        cur.write(c);
      }
    }
  }
  return out;
}

/// Dart source with `//` comment lines dropped.
String dartCodeText(String text) => text.split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');

/// The number of matches of [pattern] in [text].
int count(String text, String pattern) => RegExp(pattern).allMatches(text).length;

final Map<String, List<String>> _tsStringsMemo = Map.identity();

List<String> tsStrings(String text) =>
    _tsStringsMemo[text] ??= [for (final l in tsStringLiterals(text)) if (!l.isImport) l.text];

/// The one capture of [re] across [strings]; throws unless exactly one string matches.
int oneNumber(Iterable<String> strings, RegExp re, String what) {
  final hits = [for (final s in strings) ...re.allMatches(s)];
  if (hits.length != 1) throw StateError('$what: ${hits.length} matches (want 1)');
  return int.parse(hits.single.group(1)!);
}

// --- SQL --------------------------------------------------------------------

final Map<String, String> _stripSqlMemo = Map.identity();

/// [s] without `/* */` blocks and `--` line comments (memoised by text identity).
String stripSql(String s) => _stripSqlMemo[s] ??= _stripSql(s);

String _stripSql(String s) => s.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), ' ').split('\n').map((l) {
      final i = l.indexOf('--');
      return i >= 0 ? l.substring(0, i) : l;
    }).join('\n');

/// The body of the LAST migration (by leading number) that defines [fn]: any
/// case, a `public.` / `private.` schema prefix or none, either name quoted or
/// not, comments stripped. Throws when none does or when a timestamp-named
/// migration (8+ leading digits) defines it.
/// The definition search per function name and (stripped) text identity.
final Map<String, Map<String, RegExpMatch?>> _sqlDefMemo = {};

String sqlFunction(Map<String, String> repo, String fn) {
  final def = RegExp('create\\s+(?:or\\s+replace\\s+)?function\\s+(?:"?(?:public|private)"?\\s*\\.\\s*)?"?$fn"?(?=\\s*\\()',
      caseSensitive: false);
  var best = -1;
  String? bestBody;
  for (final e in repo.entries) {
    if (!e.key.startsWith('supabase/migrations/') || !e.key.endsWith('.sql')) continue;
    final body = stripSql(e.value);
    final m = (_sqlDefMemo[fn] ??= Map.identity()).putIfAbsent(body, () => def.firstMatch(body));
    if (m == null) continue;
    final base = e.key.split('/').last;
    final digits = RegExp(r'^(\d+)').firstMatch(base)?.group(1) ?? '';
    if (digits.length >= 8) throw StateError('$base (timestamp-named) defines $fn: order it by hand');
    if (digits.isEmpty) throw StateError('$base (no leading number) defines $fn: order it by hand');
    final n = int.parse(digits);
    if (n == best) throw StateError('two migrations numbered $n define $fn: order them by hand');
    if (n < best) continue;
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
  walk('supabase/local/drafts', (p) => p.endsWith('_pro_daily.sql'));
  walk('lib', (p) => p.endsWith('.dart'));
  return out;
}

/// The text of [path], or a clear refusal: a renamed or deleted source needs its pins re-pointed.
String _src(Map<String, String> repo, String path) =>
    repo[path] ?? (throw StateError('file $path is gone: remove or re-point its pins in test/contracts/server_constants_parity_test.dart'));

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

String _other(String plan) => plan == 'monthly' ? 'yearly' : 'monthly';

List<String> checkPrices(Map<String, String> repo) {
  final out = <String>[];
  final m = AppConstants.monthlyPriceInr * 100;
  final y = AppConstants.yearlyPriceInr * 100;
  for (final f in const [kOrder, kWebhook, kVerify, kHarness]) {
    final code = tsCodeOnly(_src(repo, f));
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
    final src = _src(repo, f);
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
      String priceOf(String p) => p == 'monthly' ? 'MONTHLY_PAISE' : 'YEARLY_PAISE';
      if (t.group(3) != priceOf(plan)) out.add('P1 $f: the "$plan" arm of a price ternary is ${t.group(3)}');
      // The else arm is the other plan's price (a wrong yearly checkout price must redden too).
      if (t.group(4) != priceOf(_other(plan))) out.add('P1 $f: the else arm of a price ternary is ${t.group(4)}, not ${priceOf(_other(plan))}');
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
    final code = tsCodeOnly(_src(repo, f));
    try {
      if (tsConst(code, 'MONTHLY_PRICE_INR') != AppConstants.monthlyPriceInr) out.add('P2 $f: MONTHLY_PRICE_INR');
      if (tsConst(code, 'YEARLY_PRICE_INR') != AppConstants.yearlyPriceInr) out.add('P2 $f: YEARLY_PRICE_INR');
    } on StateError catch (e) {
      out.add('P2 $f: ${e.message}');
    }
  }
  try {
    final code = tsCodeOnly(_src(repo, kDigest));
    if (tsObjectKey(code, 'PLAN_PRICES_RUPEES', 'monthly') != AppConstants.monthlyPriceInr) out.add('P2 PLAN_PRICES_RUPEES.monthly');
    if (tsObjectKey(code, 'PLAN_PRICES_RUPEES', 'yearly') != AppConstants.yearlyPriceInr) out.add('P2 PLAN_PRICES_RUPEES.yearly');
  } on StateError catch (e) {
    out.add('P2 $kDigest: ${e.message}');
  }
  final rupees = rupeeScan(repo);
  for (final (f, n) in rupees) {
    if (n != AppConstants.monthlyPriceInr && n != AppConstants.yearlyPriceInr) out.add('P2 $f: ₹$n is not an app price');
  }
  final prices = {for (final (f, n) in rupees) if (f == kLegacy) n};
  if (!repo.containsKey(kLegacy)) {
    try {
      _src(repo, kLegacy);
    } on StateError catch (e) {
      out.add('P2 ${e.message}');
    }
  } else if (!prices.contains(AppConstants.monthlyPriceInr) || !prices.contains(AppConstants.yearlyPriceInr)) {
    out.add('P2 $kLegacy: the OFF-path coach text no longer states both app prices');
  }
  return out;
}

List<String> checkPlanDays(Map<String, String> repo) {
  final out = <String>[];
  final want = {'monthly': appMonthlyDays, 'yearly': appYearlyDays};
  for (final f in const [kWebhook, kVerify]) {
    final src = _src(repo, f);
    final code = tsCodeOnly(src);
    final literals = count(code, r'\b(30|365)\b');
    final text = tsCommentsBlanked(src);
    final setDates = count(code, r'\.setDate\(');
    // The pair, read whole: `if (plan === "<p>") { +A } else { +B }`. The `if`
    // names the plan of A; B is the other plan.
    const add = r'endDate\.setDate\(\s*endDate\.getDate\(\)\s*\+\s*(\d+)\s*\)\s*;';
    final pairs = RegExp('if\\s*\\(\\s*plan\\s*===\\s*("|\')(\\w+)\\1\\s*\\)\\s*\\{\\s*$add\\s*\\}\\s*else\\s*\\{\\s*$add\\s*\\}')
        .allMatches(text)
        .toList();
    final plains = RegExp(r'plainEndDate\(\s*now\s*,\s*plan\s*===\s*("|\x27)(\w+)\1\s*\?\s*(\d+)\s*:\s*(\d+)\s*\)')
        .allMatches(text).toList();
    final allPlainCalls = count(code, r'plainEndDate\(');
    if (pairs.length != 1 || setDates != 2) {
      out.add('P3 $f: ${pairs.length} plan pairs and $setDates setDate calls (want 1 pair holding the only 2 calls)');
    }
    if (plains.length != 1 || allPlainCalls != 1) {
      out.add('P3 $f: ${plains.length} read plainEndDate ternaries of $allPlainCalls calls (want 1 of 1)');
    }
    if (literals != 2 * pairs.length + 2 * plains.length) {
      out.add('P3 $f: $literals 30 / 365 literals, the read shapes hold ${2 * pairs.length + 2 * plains.length}');
    }
    for (final p in pairs) {
      final plan = p.group(2)!;
      for (final (n, pl) in [(p.group(3)!, plan), (p.group(4)!, _other(plan))]) {
        if (int.parse(n) != want[pl]) out.add('P3 $f: the $pl branch adds $n days (app ${want[pl]})');
      }
    }
    for (final t in plains) {
      final plan = t.group(2)!;
      if (int.parse(t.group(3)!) != want[plan] || int.parse(t.group(4)!) != want[_other(plan)]) {
        out.add('P3 $f: plainEndDate arms ${t.group(3)} / ${t.group(4)} for "$plan" (app ${want[plan]} / ${want[_other(plan)]})');
      }
    }
  }
  // The founder alert's advice names the plan days too.
  final alert = [
    for (final s in tsStrings(_src(repo, kAlert)))
      for (final m in RegExp(r'\((\d+) monthly, (\d+) yearly\)').allMatches(s)) (int.parse(m[1]!), int.parse(m[2]!)),
  ];
  if (alert.length != 1 || alert.single != (want['monthly'], want['yearly'])) {
    out.add('P3 $kAlert: the alert states plan days $alert (app ${(want['monthly'], want['yearly'])})');
  }
  // P3b: the stacked (ON) path's days, and their one use.
  try {
    final body = sqlFunction(repo, 'record_paid_subscription');
    final uses = (
      count(body, r'\bv_days\b'),
      count(body, r'\bv_days\s*:='),
      count(body, r'make_interval\(\s*days\s*=>\s*v_days\s*\)'),
    );
    if (uses != kVDaysShape) {
      out.add('P3b record_paid_subscription: v_days words / assignments / make_interval uses $uses (pinned $kVDaysShape)');
    }
    for (final plan in const ['monthly', 'yearly']) {
      final m = RegExp("'$plan'\\s*THEN\\s*v_days\\s*:=\\s*(\\d+)", caseSensitive: false).firstMatch(body) ??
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
    final idx = tsCodeOnly(_src(repo, kSwapIndex));
    final logic = tsCodeOnly(_src(repo, kSwapLogic));
    if (tsConst(idx, 'FREE_LIMIT') != DaySwapAllowance.freeLimit) out.add('P4 $kSwapIndex: FREE_LIMIT');
    if (tsConst(idx, 'PRO_LIMIT') != DaySwapAllowance.proLimit) out.add('P4 $kSwapIndex: PRO_LIMIT');
    if (tsConst(logic, 'FREE_DAY_SWAP_LIMIT') != DaySwapAllowance.freeLimit) out.add('P4 $kSwapLogic: FREE_DAY_SWAP_LIMIT');
    if (tsConst(logic, 'PRO_DAY_SWAP_LIMIT') != DaySwapAllowance.proLimit) out.add('P4 $kSwapLogic: PRO_DAY_SWAP_LIMIT');
    // Polarity and uses: a bare `isPro ? PRO : FREE` once (no `!`, no `.`, no
    // comparison before the `?`), each name declared and used once, and isPro
    // itself declared and read once.
    for (final (f, code, pro, free) in [(kSwapIndex, idx, 'PRO_LIMIT', 'FREE_LIMIT'), (kSwapLogic, logic, 'PRO_DAY_SWAP_LIMIT', 'FREE_DAY_SWAP_LIMIT')]) {
      final shape = (
        // The whole statement: `const limit = ...;` / `return ...;` (no arithmetic around the ternary).
        count(code, '(?:const\\s+limit\\s*=|return)\\s*isPro\\s*\\?\\s*$pro\\s*:\\s*$free\\s*;'),
        count(code, '\\b$pro\\b'),
        count(code, '\\b$free\\b'),
        count(code, '\\bisPro\\b'),
      );
      if (shape != (1, 2, 2, 2)) {
        out.add('P4 $f: polarity / $pro / $free / isPro uses $shape (want (1, 2, 2, 2): a bare `isPro ? $pro : $free` the only use)');
      }
    }
    // The limit reaches the quota RPC unchanged, and isPro is the subscription answer, not its negation.
    final passthrough = (count(idx, r'p_limit:\s*limit\s*,'), count(idx, r'const\s+isPro\s*=\s*await\s+isProUser\(\s*supabase\s*,\s*userId\s*\)\s*;'));
    if (passthrough != (1, 1)) out.add('P4 $kSwapIndex: p_limit passthrough / isPro initialiser $passthrough (want (1, 1))');
    final routing = tsStringLiterals(_src(repo, kRouting));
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
  final code = tsCodeOnly(_src(repo, kReferral));
  final windowMs = tsConst(code, 'SIGNUP_WINDOW_MS');
  if (windowMs % 86400000 != 0) throw StateError('SIGNUP_WINDOW_MS is not whole days');
  // The constants' only uses: the refusal compares above the window; the grant
  // passes DAYS_GRANTED (and echoes it in the reply).
  final tsShape = (
    count(code, r'refereeSignupAge\s*>\s*SIGNUP_WINDOW_MS\s*\)') *
        count(code, r'refereeSignupAge\s*=\s*Date\.now\(\)\s*-\s*new\s+Date\(\s*referee\.created_at\s*\)\.getTime\(\)\s*;'),
    count(code, r'p_days:\s*DAYS_GRANTED\s*,'),
    count(code, r'\bSIGNUP_WINDOW_MS\b'),
    count(code, r'\bDAYS_GRANTED\b'),
  );
  if (tsShape != (1, 1, 2, 3)) {
    throw StateError('redeem-referral: window compare / p_days / SIGNUP_WINDOW_MS / DAYS_GRANTED uses $tsShape (want (1, 1, 2, 3))');
  }
  final body = sqlFunction(repo, 'process_referral_conversions');
  int interval(String name) {
    final m = RegExp("$name\\s+CONSTANT\\s+interval\\s*:=\\s*interval\\s*'(\\d+) days'", caseSensitive: false).firstMatch(body);
    if (m == null) throw StateError('process_referral_conversions: no $name');
    return int.parse(m.group(1)!);
  }

  // Each interval constant has its one use, with its comparison operator, and no
  // other day interval is written in the body (a use replaced by a literal, or a
  // boundary moved, reddens). c_scan bounds which never-converted rows are read
  // at all (the window plus a 7-day outage grace); c_stall is when a credited-late
  // reward raises the alert (the vesting plus 3 days, stated in the alert text).
  final sqlShape = (
    count(body, r's\.start_date\s*<=\s*c\.created_at\s*\+\s*c_window\b(?!\s*[-+*/%])'),
    count(body, r'rr\.converted_at\s*<=\s*now\(\)\s*-\s*c_vest\b(?!\s*[-+*/%])'),
    count(body, r'rr\.created_at\s*>\s*now\(\)\s*-\s*c_scan\b(?!\s*[-+*/%])'),
    count(body, r'rr\.converted_at\s*<=\s*now\(\)\s*-\s*c_stall\b(?!\s*[-+*/%])'),
    count(body, r'\bc_window\b') + count(body, r'\bc_vest\b') + count(body, r'\bc_scan\b') + count(body, r'\bc_stall\b'),
    RegExp(r"interval\s*'\d+\s*days?'", caseSensitive: false).allMatches(body).length,
  );
  if (sqlShape != kReferralSqlShape) {
    throw StateError('process_referral_conversions: c_window use / c_vest use / c_scan use / c_stall use / constant words / day intervals $sqlShape (pinned $kReferralSqlShape)');
  }
  // grant_referral_days refuses more than its ceiling: it must hold the largest reward and the grant.
  final ceilings = <String, int>{};
  for (final g in const ['grant_referral_days', 'grant_referral_days_direct']) {
    final m = RegExp(r'p_days\s*>\s*(\d+)').firstMatch(sqlFunction(repo, g));
    if (m == null) throw StateError('$g: no `p_days > N` ceiling read');
    ceilings[g] = int.parse(m.group(1)!);
  }
  final scan = interval('c_scan');
  final stall = interval('c_stall');
  final window = interval('c_window');
  final vest = interval('c_vest');
  if (scan != window + 7) throw StateError('process_referral_conversions: c_scan $scan days is not c_window $window + the 7-day grace');
  final stallText = RegExp(r'more than (\d+) days past their vest').firstMatch(body);
  if (stallText == null || stall != vest + int.parse(stallText.group(1)!)) {
    throw StateError('process_referral_conversions: c_stall $stall days is not c_vest $vest + the days its alert states (${stallText?.group(1)})');
  }
  final cases = RegExp(r"CASE\s+calc\.plan\s+WHEN\s+'yearly'\s+THEN\s+(\d+)\s+WHEN\s+'monthly'\s+THEN\s+(\d+)\s+END", caseSensitive: false)
      .allMatches(body)
      .toList();
  if (cases.length != 2) throw StateError('process_referral_conversions: ${cases.length} reward CASEs read (want 2: the set and the IS DISTINCT FROM)');
  if (cases.map((c) => '${c.group(1)}/${c.group(2)}').toSet().length != 1) {
    throw StateError('process_referral_conversions: the reward CASE texts differ');
  }
  final biggest = [tsConst(code, 'DAYS_GRANTED'), int.parse(cases.first.group(1)!), int.parse(cases.first.group(2)!)].reduce((a, b) => a > b ? a : b);
  for (final e in ceilings.entries) {
    if (e.value < biggest) throw StateError('${e.key}: its ceiling ${e.value} days is below the largest grant or reward $biggest');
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
    // The app's window starts at the account's creation date, as the server's does.
    final eligibility = _src(repo, 'lib/features/profile/providers/referral_eligibility_provider.dart');
    final appStart = (count(dartCodeText(eligibility), r'DateTime\.parse\(\s*user\.createdAt\s*\)'), count(dartCodeText(eligibility), r'computeDaysRemaining\(\s*signupDate\s*\)'));
    if (appStart != (1, 1)) out.add('P5 referral_eligibility_provider.dart: signup date source / computeDaysRemaining call $appStart (want (1, 1))');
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
    anchored(tsStrings(_src(repo, kReferral)).join('\n'), r'within (\d+) days of signup', s.window, 'redeem-referral refusal');
    anchored(dartStrings(_src(repo, kWelcome)).join('\n'), r'within (\d+) days of signup', s.window, 'welcome_screen');
    // Every scanned referral line states the signup window or the friend's grant;
    // the conversion window, the vesting and the rewards are stated only in the
    // anchored inviteDescription sentences above.
    final allowed = {s.window, s.granted};
    final refHits = referralScan(repo);
    for (final (file, text, n) in refHits) {
      if (!allowed.contains(n)) out.add('S-ref $file: "$text" states $n days (allowed $allowed)');
    }
    out.addAll(scanFileProblems('S-ref', refHits, kRefScanFiles));
  } on StateError catch (e) {
    out.add('P5 ${e.message}');
  }
  return out;
}

final RegExp _refKeyword =
    RegExp(r'referral|invite|signup|sign up|signing up|days of PRO|days PRO', caseSensitive: false);

/// Every (file, string, N) of an `N day(s)` in a referral-keyword string.
List<(String, String, int)> referralScan(Map<String, String> repo) => _scan(repo, _refKeyword, RegExp(r'(\d+)[ -]days?\b'));

/// Every (file, string, N) of an `N swap(s)` in a string holding `swap`.
List<(String, String, int)> swapScan(Map<String, String> repo) =>
    _scan(repo, RegExp('swap', caseSensitive: false), RegExp(r'(\d+) swaps?\b'));

final Map<String, Map<String, bool>> _keywordMemo = {};
bool _hasKeyword(RegExp keyword, String text) =>
    (_keywordMemo[keyword.pattern] ??= Map.identity())[text] ??= keyword.hasMatch(text);

List<(String, String, int)> _scan(Map<String, String> repo, RegExp keyword, RegExp number) {
  final out = <(String, String, int)>[];
  final keys = repo.keys.toList()..sort();
  for (final p in keys) {
    final List<String> strings;
    if (p.startsWith('lib/') && p.endsWith('.dart')) {
      strings = dartStrings(repo[p]!);
    } else if (p.startsWith('supabase/functions/') && p.endsWith('.ts') && !_isTsTest(p)) {
      if (!_hasKeyword(keyword, repo[p]!)) continue;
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

/// The scan's hits per file, as the sorted numbers each file states.
Map<String, List<int>> scanByFile(List<(String, String, int)> hits) {
  final out = <String, List<int>>{};
  for (final (file, _, n) in hits) {
    (out[file] ??= []).add(n);
  }
  for (final l in out.values) {
    l.sort();
  }
  return out;
}

/// A scan's hits must equal the pinned per-file map: a new, moved or removed
/// string forces a reading.
List<String> scanFileProblems(String label, List<(String, String, int)> hits, Map<String, List<int>> pinned) {
  final got = scanByFile(hits);
  final out = <String>[];
  for (final f in {...got.keys, ...pinned.keys}) {
    final a = got[f] ?? const <int>[];
    final b = pinned[f] ?? const <int>[];
    if (a.join(',') != b.join(',')) out.add('$label $f: hits $a (pinned $b); read the strings$kPinHint');
  }
  return out;
}

List<String> checkSwapScan(Map<String, String> repo) {
  final hits = swapScan(repo);
  return [
    for (final (file, text, n) in hits)
      if (n != DaySwapAllowance.freeLimit && n != DaySwapAllowance.proLimit) 'S-swap $file: "$text" states $n swaps',
    ...scanFileProblems('S-swap', hits, kSwapScanFiles),
  ];
}

/// Every rupee figure in a string (lib/ Dart code lines, non-test TS literals)
/// is an app price.
/// A file may state a price with the glyph, its escape (`\u20B9`, which
/// dartStrings reads as `u20B9`: the backslash is dropped), `Rs` or `INR`.
final RegExp _rupeeWord = RegExp(r'₹|u20[bB]9|&#8377;|\bRs|\bINR|rupee', caseSensitive: false);
final Map<String, bool> _rupeeWordMemo = Map.identity();
bool _hasRupeeWord(String text) => _rupeeWordMemo[text] ??= _rupeeWord.hasMatch(text);

List<(String, int)> rupeeScan(Map<String, String> repo) {
  final out = <(String, int)>[];
  for (final p in repo.keys.toList()..sort()) {
    final List<String> strings;
    if (p.startsWith('lib/') && p.endsWith('.dart')) {
      if (!_hasRupeeWord(repo[p]!)) continue;
      strings = dartStrings(repo[p]!);
    } else if (p.startsWith('supabase/functions/') && p.endsWith('.ts') && !_isTsTest(p)) {
      if (!_hasRupeeWord(repo[p]!)) continue;
      strings = tsStrings(repo[p]!);
    } else {
      continue;
    }
    for (final s in strings) {
      // A sign or code before the figure, or `399 INR` / `349 rupees` after it.
      for (final re in [
        RegExp(r'(?:₹|u20[bB]9|&#8377;|\bRs\.?|\bINR)\s{0,3}(\d[\d,.]*\d|\d)'),
        RegExp(r'(\d[\d,.]*\d|\d)\s{0,3}(?:INR\b|rupees?\b|Rs\b)', caseSensitive: false),
      ]) {
        for (final m in re.allMatches(s)) {
          // The whole figure: `349.99`, `3,49` and `1,2345` are not an app price (-1).
          final f = m.group(1)!;
          final ok = RegExp(r'^(?:\d{1,3}(?:,\d{3})+|\d+)$').hasMatch(f);
          out.add((p, ok ? int.parse(f.replaceAll(',', '')) : -1));
        }
      }
    }
  }
  return out;
}

List<String> checkBodyComposition(Map<String, String> repo) {
  final out = <String>[];
  try {
    // PRO's estimates a day. The database counts; the function's message and the
    // app's copy state the number. The file is the migration, or its draft.
    final sql = repo.entries
        .where((e) => e.key.endsWith('body_fat_scans_pro_daily.sql'))
        .map((e) => e.value.split('\n').where((l) => !l.trimLeft().startsWith('--')).join('\n'))
        .first;
    final limits = RegExp(r'c_pro_daily CONSTANT integer := (\d+);').allMatches(sql).toList();
    if (limits.length != 1 || RegExp(r'c_pro_daily').allMatches(sql).length != 2) {
      throw StateError('body composition: the daily constant has ${limits.length} definitions (want 1, used once)');
    }
    final server = int.parse(limits.single.group(1)!);
    final said = <String, int>{
      'the function message': oneNumber(
          tsStrings(_src(repo, kScanGate)), RegExp(r'all (\d+) estimates for today'), 'body composition message'),
      'the profile caption':
          oneNumber(dartStrings(_src(repo, kEditProfile)), RegExp(r'PRO: up to (\d+) a day'), 'edit_profile caption'),
      'the paywall line': oneNumber(
          dartStrings(_src(repo, kPaywallSheet)), RegExp(r'up to (\d+) body fat estimates a day'), 'paywall line'),
      'the coach manual': oneNumber(
          tsStrings(_src(repo, kManual)), RegExp(r'PRO: up to (\d+) a day; free: one'), 'manual line'),
    };
    said.forEach((what, n) {
      if (n != server) out.add('P6 $what states $n a day, the database $server');
    });
  } on StateError catch (e) {
    out.add('P6 ${e.message}');
  }
  return out;
}

// ---------------------------------------------------------------------------
// Use-line pins: the mechanism that replaced hand-written shapes (round 7)
// ---------------------------------------------------------------------------
//
// Rounds 3 to 7 each found a hand-written use pin open on one side (a left
// anchor, a trailing `* 2`, a second statement, an `|| true`). A shape is
// bounded by what its author imagined; so every comment-free source line that
// MENTIONS a pinned number (or a name derived from it) is pinned whole, with
// whitespace collapsed. An edit to any such line reddens whatever it is, and a
// new line mentioning the name reddens too. The shape pins above stay: they
// give the readable messages and prove the values; these prove nothing else
// touches them. Limit: a use through an alias that mentions none of the names
// (`const x = limit;` is caught, a use of `x` is not).

/// file (or `sql:<function>`) -> the names whose lines are pinned.
final Map<String, RegExp> kUseNames = {
  kOrder: RegExp(r'_PAISE\b|amountPaise|discountPct|originalPaise|(?:const|let)\s+plan\b|\bplan\s*(?:===|!==)'),
  kWebhook: RegExp(r'_PAISE\b|amountPaise|actualPaise|expectedPaise|finalPaise|discountedPrice|discounted(?:Monthly|Yearly)|originalPaise|fullPrice|\bpct\b|\bendDate\b|setDate|plainEndDate|p_plan|(?:const|let)\s+plan\b|\bplan\s*(?:===|!==)'),
  kVerify: RegExp(r'_PAISE\b|amountPaise|actualPaise|expectedPaise|finalPaise|discountedPrice|discounted(?:Monthly|Yearly)|originalPaise|fullPrice|\bpct\b|\bendDate\b|setDate|plainEndDate|p_plan|(?:const|let)\s+plan\b|\bplan\s*(?:===|!==)'),
  kPromoPrice: RegExp(r'\bpct\b|basePaise'),
  kHarness: RegExp(r'_PAISE\b'),
  kStacking: RegExp(r'setDate|\bend\b|p_plan'),
  kAdmin: RegExp(r'PRICE_INR|yearlyInr|monthlyInr'),
  kTelegram: RegExp(r'PRICE_INR'),
  kDigest: RegExp(r'PLAN_PRICES_RUPEES|\bprice\b|rupeesExact|^\s*(?:monthly|yearly)\s*:\s*[\d_]'),
  kSwapIndex: RegExp(r'\blimit\b|_LIMIT\b|isPro|mapQuotaResult|rpcResult|allowed|outcome'),
  kSwapLogic: RegExp(r'\blimit\b|_LIMIT\b|isPro|LIMIT|rpcResult|allowed'),
  kReferral: RegExp(r'SIGNUP_WINDOW_MS|DAYS_GRANTED|refereeSignupAge|days_granted|p_days'),
  kBodyComp: RegExp(r'daysSince|86_?400_?000|lastAssessed|nextAllowed|next_allowed|last_bf_assessed_at|assessedAt|coaching_notes|toISOString'),
  'sql:record_paid_subscription': RegExp(r'v_days|make_interval'),
  'sql:process_referral_conversions': RegExp(r'c_(?:window|vest|scan|stall)\b|reward_days|grant_referral_days|calc\.plan|p_days'),
  'sql:grant_referral_days': RegExp(r'p_days'),
  'sql:grant_referral_days_direct': RegExp(r'p_days'),
  'sql:redeem_referral_atomic': RegExp(r'p_days|days_granted_each|grant_referral_days'),
  'sql:consume_quota': RegExp(r'p_limit|\bused\b'),
};

/// The comment-free, whitespace-collapsed lines of [text] that match [names].
List<String> useLines(String text, RegExp names) => [
      for (final l in text.split('\n'))
        if (names.hasMatch(l)) l.trim().replaceAll(RegExp(r'\s+'), ' '),
    ].where((l) => l.isNotEmpty).toList();

Map<String, List<String>> actualUseLines(Map<String, String> repo) {
  final out = <String, List<String>>{};
  for (final e in kUseNames.entries) {
    final String text;
    if (e.key.startsWith('sql:')) {
      text = sqlFunction(repo, e.key.substring(4));
    } else {
      text = tsCommentsBlanked(_src(repo, e.key));
    }
    out[e.key] = useLines(text, e.value);
  }
  return out;
}

/// FNV-1a (64-bit) of a SQL function body, comments stripped, whitespace
/// collapsed: any edit to the function, on any line, changes it.
int sqlFingerprint(String body) {
  var h = 0xcbf29ce484222325;
  for (final c in body.replaceAll(RegExp(r'\s+'), ' ').trim().codeUnits) {
    h = (h ^ c) * 0x100000001b3;
  }
  return h;
}

Map<String, int> actualSqlFingerprints(Map<String, String> repo) => {
      for (final k in kUseNames.keys)
        if (k.startsWith('sql:')) k: sqlFingerprint(sqlFunction(repo, k.substring(4))),
    };

List<String> checkUseLines(Map<String, String> repo) {
  final out = <String>[];
  late final Map<String, List<String>> got;
  try {
    got = actualUseLines(repo);
  } on StateError catch (e) {
    return ['L ${e.message}'];
  }
  try {
    for (final e in actualSqlFingerprints(repo).entries) {
      if (kSqlFingerprints[e.key] != e.value) {
        out.add('L ${e.key}: the function body changed (fingerprint ${e.value}, pinned ${kSqlFingerprints[e.key]}): read the change, then update the pin');
      }
    }
  } on StateError catch (e) {
    out.add('L ${e.message}');
  }
  for (final k in kUseNames.keys) {
    final a = got[k]!;
    final b = kUseLines[k] ?? const <String>[];
    // The lists are compared as ORDERED lists: a moved, swapped, duplicated or
    // removed line reddens, not only an edited one. The first difference is named.
    if (a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x)) continue;
    for (final l in a) {
      if (!b.contains(l)) out.add('L $k: a line mentioning a pinned number is new or changed: `$l`$kPinHint');
    }
    for (final l in b) {
      if (!a.contains(l)) out.add('L $k: a pinned line is gone or changed: `$l`$kPinHint');
    }
    if (out.where((x) => x.startsWith('L $k:')).isEmpty) {
      out.add('L $k: the lines that mention a pinned number moved, were duplicated or removed (${a.length} lines, pinned ${b.length}): read the order$kPinHint');
    }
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
      ...checkUseLines(repo),
    ];

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

final Map<String, String> _repo = loadRepo();

Map<String, String> _with(String path, String Function(String) edit) {
  final before = _src(_repo, path);
  final after = edit(before);
  expect(after, isNot(before), reason: 'mutant did not apply to $path (its anchor text moved: re-read the line and update the mutant)');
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

  test('the scans see the copy (per-file hits pinned: a new string forces a reading)', () {
    expect(scanByFile(referralScan(_repo)), kRefScanFiles);
    expect(scanByFile(swapScan(_repo)), kSwapScanFiles);
    expect(rupeeScan(_repo), [(kLegacy, 349), (kLegacy, 2999), (kLegacy, 349)]);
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
      // The ELSE arm (the yearly price) is a price too: a wrong yearly checkout must redden.
      _redWith(_with(kOrder, (s) => s.replaceFirst('plan === "monthly" ? MONTHLY_PAISE : YEARLY_PAISE', 'plan === "monthly" ? MONTHLY_PAISE : MONTHLY_PAISE')),
          'the else arm of a price ternary', 'order yearly arm wrong');
      _redWith(_with(kWebhook, (s) => s.replaceFirst('plan === "monthly" ? MONTHLY_PAISE : YEARLY_PAISE', 'plan === "monthly" ? MONTHLY_PAISE : MONTHLY_PAISE')),
          'the else arm of a price ternary', 'webhook yearly arm wrong');
      _redWith(_with(kOrder, (s) => s.replaceFirst('let amountPaise = plan === "monthly" ? MONTHLY_PAISE : YEARLY_PAISE;', 'let amountPaise = pick(plan, MONTHLY_PAISE, YEARLY_PAISE);')),
          '0 ternaries', 'order ternary rewritten');
    });

    test('founder-only prices and the OFF-path coach text', () {
      _redWith(_with(kAdmin, (s) => s.replaceFirst('MONTHLY_PRICE_INR = 349', 'MONTHLY_PRICE_INR = 399')), 'MONTHLY_PRICE_INR', 'admin');
      _redWith(_with(kTelegram, (s) => s.replaceFirst('YEARLY_PRICE_INR = 2999', 'YEARLY_PRICE_INR = 2499')), 'YEARLY_PRICE_INR', 'telegram');
      _redWith(_with(kDigest, (s) => s.replaceFirst('monthly: 349', 'monthly: 399')), 'PLAN_PRICES_RUPEES.monthly', 'digest');
      _redWith(_with(kLegacy, (s) => s.replaceFirst('₹2,999/year', '₹2,499/year')), 'is not an app price', 'legacy ₹');
      _redWith(_with('lib/core/services/razorpay_service.dart', (s) => '$s\nconst zz = "PRO is ₹399/month";\n'),
          'P2 lib/core/services/razorpay_service.dart: ₹399 is not an app price', 'a new rupee string anywhere');
      // Files with no glyph at all (the glyph prefilter once hid them).
      expect(_repo['lib/core/services/day_swap/day_swap_copy.dart']!.contains('₹'), isFalse);
      expect(_repo[kRouting]!.contains('₹'), isFalse);
      _redWith(_with('lib/core/services/day_swap/day_swap_copy.dart', (s) => '$s\nconst zz = "PRO is Rs 399/month";\n'),
          'day_swap_copy.dart: ₹399 is not an app price', 'a new Rs string in a file with no glyph');
      _redWith(_with(kRouting, (s) => '$s\nexport const ZZ = "Refund of INR 399 initiated";\n'),
          'day_swap_routing.ts: ₹399 is not an app price', 'an INR figure in a ts file with no glyph');
      _redWith(_with(kRouting, (s) => '$s\nexport const ZZ = "Only 399 INR a month";\n'),
          'day_swap_routing.ts: ₹399 is not an app price', 'a trailing INR figure');
      _redWith(_with(kRouting, (s) => '$s\nexport const ZZ = "&#8377;399";\n'),
          'day_swap_routing.ts: ₹399 is not an app price', 'an HTML-entity price');
      // "in INR, billed monthly" has no figure: no crash, no hit.
      expect(rupeeScan({'lib/zz.dart': "const a = 'Paid in INR, billed monthly';"}), isEmpty);
      _redWith(_with('lib/core/services/day_swap/day_swap_copy.dart', (s) => '$s\nconst zz = "\\u20B9399/mo";\n'),
          'day_swap_copy.dart: ₹399 is not an app price', 'an escaped rupee sign');
    });
  });

  group('plan-day mutants', () {
    test('a pair arm, a ternary arm, a new site, a condition plan', () {
      _redWith(_with(kWebhook, (s) => s.replaceFirst('getDate() + 365', 'getDate() + 366')), 'the yearly branch adds 366', 'webhook pair');
      _redWith(_with(kVerify, (s) => s.replaceFirst('plan === "yearly" ? 365 : 30', 'plan === "yearly" ? 30 : 365')),
          'plainEndDate arms', 'verify ternary');
      _redWith(_with(kWebhook, (s) => '$s\nfunction zz(endDate: Date) { endDate.setDate(endDate.getDate() + 31); }\n'),
          'plan pairs and 3 setDate calls', 'new + 31 site');
      _redWith(_with(kWebhook, (s) => '$s\nfunction zz(endDate: Date, y: boolean) { endDate.setDate(endDate.getDate() + (y ? 366 : 31)); }\n'),
          'plan pairs and 3 setDate calls', 'new ternary-argument site');
      _redWith(_with(kWebhook, (s) => _once(s, 'if (plan === "monthly") {\n      endDate', 'if (plan === "yearly") {\n      endDate')),
          'branch adds', 'condition plan changed');
      _redWith(_with(kWebhook, (s) => s.replaceFirst('getDate() + 30);\n    } else {\n      endDate.setDate(endDate.getDate() + 365)', 'getDate() + 365);\n    } else {\n      endDate.setDate(endDate.getDate() + 30)')),
          'the monthly branch adds 365', 'pair numbers swapped');
      _redWith(_with(kAlert, (s) => s.replaceFirst('(30 monthly, 365 yearly)', '(31 monthly, 365 yearly)')),
          'the alert states plan days', 'founder alert days');
      _redWith(_with(kWebhook, (s) => _once(s, 'if (plan === "monthly") {\n      endDate', 'if (plan !== "monthly") {\n      endDate')),
          '0 plan pairs', 'condition operator flipped');
      _redWith(_with(kVerify, (s) => _once(s, 'if (plan === "yearly") {\n      endDate', 'if (plan !== "yearly") {\n      endDate')),
          '0 plan pairs', 'verify condition operator flipped');
    });

    test('the stacked path days (migration 161), any spelling of a later definition', () {
      const mig = 'supabase/migrations/161_record_paid_subscription.sql';
      _redWith(_with(mig, (s) => s.replaceFirst('v_days := 365', 'v_days := 366')), 'P3b record_paid_subscription: yearly', 'v_days');
      _redWith(_with(mig, (s) => s.replaceFirst('make_interval(days => v_days)', 'make_interval(days => v_days + 1)')),
          'make_interval uses', 'v_days use changed');
      // A later migration, lowercase and quoted, redefines the function.
      final body = sqlFunction(_repo, 'record_paid_subscription');
      final later = 'create or replace function "public"."record_paid_subscription"${body.substring(body.indexOf('('))}'
          .replaceFirst('v_days := 30', 'v_days := 31');
      _redWith({..._repo, 'supabase/migrations/990_zz_later.sql': '$later;\n'}, 'P3b record_paid_subscription: monthly v_days 31',
          'later lowercase definition');
      // A later definition inside a block comment is not a definition.
      expect(allProblems({..._repo, 'supabase/migrations/991_zz_comment.sql': '/*\n$later;\n*/\n'}), isEmpty);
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
      _redWith(_with('lib/core/services/day_swap/day_swap_copy.dart', (s) => '$s\nconst zz = "PRO gets 3 swaps a week";\n'),
          'S-swap lib/core/services/day_swap/day_swap_copy.dart: hits', 'a new swap string with an allowed number');
      _redWith(_with(kSwapIndex, (s) => s.replaceFirst('isPro ? PRO_LIMIT : FREE_LIMIT', 'isPro ? FREE_LIMIT : PRO_LIMIT')),
          'P4 $kSwapIndex: polarity', 'index arms swapped');
      _redWith(_with(kSwapLogic, (s) => s.replaceFirst('isPro ? PRO_DAY_SWAP_LIMIT : FREE_DAY_SWAP_LIMIT', 'isPro ? FREE_DAY_SWAP_LIMIT : PRO_DAY_SWAP_LIMIT')),
          'P4 $kSwapLogic: polarity', 'logic arms swapped');
      _redWith(_with(kSwapIndex, (s) => s.replaceFirst('isPro ? PRO_LIMIT : FREE_LIMIT', '!isPro ? PRO_LIMIT : FREE_LIMIT')),
          'P4 $kSwapIndex: polarity', 'index tier test negated');
      _redWith(_with(kSwapLogic, (s) => s.replaceFirst('isPro ? PRO_DAY_SWAP_LIMIT', '!isPro ? PRO_DAY_SWAP_LIMIT')),
          'P4 $kSwapLogic: polarity', 'logic tier test negated');
      _redWith(_with(kSwapIndex, (s) => s.replaceFirst('isPro ? PRO_LIMIT : FREE_LIMIT', 'isPro === false ? PRO_LIMIT : FREE_LIMIT')),
          'P4 $kSwapIndex: polarity', 'index tier test compared');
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
      // The grant ceiling, the app's signup source, the swap passthrough.
      // Each ceiling is mutated inside its own function (the first `p_days > 30` is the _direct one).
      String lowerCeiling(String s, String header) {
        final at = s.indexOf(header);
        expect(at, greaterThanOrEqualTo(0), reason: 'anchor not found: $header');
        final c = s.indexOf('p_days > 30', at);
        return s.replaceRange(c, c + 'p_days > 30'.length, 'p_days > 20');
      }

      _redWith(_with(mig, (s) => lowerCeiling(s, 'CREATE OR REPLACE FUNCTION private.grant_referral_days(')),
          'grant_referral_days: its ceiling 20 days is below', 'grant ceiling lowered');
      _redWith(_with(mig, (s) => lowerCeiling(s, 'CREATE FUNCTION private.grant_referral_days_direct(')),
          'grant_referral_days_direct: its ceiling 20 days is below', 'direct grant ceiling lowered');
      _redWith(_with('lib/features/profile/providers/referral_eligibility_provider.dart', (s) => s.replaceFirst('DateTime.parse(user.createdAt)', 'DateTime.now()')),
          'signup date source', 'app window start changed');
      _redWith(_with(kSwapIndex, (s) => s.replaceFirst('p_limit: limit,', 'p_limit: limit + 1,')), 'p_limit passthrough', 'swap limit altered after the ternary');
      _redWith(_with(kSwapIndex, (s) => s.replaceFirst('isPro ? PRO_LIMIT : FREE_LIMIT;', 'isPro ? PRO_LIMIT : FREE_LIMIT + 1;')),
          'P4 $kSwapIndex: polarity', 'arithmetic in the ternary arm');
      _redWith(_with(kSwapIndex, (s) => s.replaceFirst('const limit = isPro ? PRO_LIMIT : FREE_LIMIT;', 'const limit = (isPro ? PRO_LIMIT : FREE_LIMIT) * 2;')),
          'P4 $kSwapIndex: polarity', 'arithmetic around the ternary');
      _redWith(_with(kSwapLogic, (s) => s.replaceFirst('return isPro ? PRO_DAY_SWAP_LIMIT : FREE_DAY_SWAP_LIMIT;', 'return (isPro ? PRO_DAY_SWAP_LIMIT : FREE_DAY_SWAP_LIMIT) * 2;')),
          'P4 $kSwapLogic: polarity', 'logic arithmetic around the ternary');
      _redWith(_with(kSwapIndex, (s) => s.replaceFirst('const isPro = await isProUser(supabase, userId);', 'const isPro = !(await isProUser(supabase, userId));')),
          'isPro initialiser', 'isPro negated at its source');
      // The window moves with its scan bound (window + 7), so the copy is what reddens.
      _redWith(_with(mig, (s) => s.replaceFirst("c_window             CONSTANT interval := interval '90 days'", "c_window             CONSTANT interval := interval '60 days'")
              .replaceFirst("interval '97 days'", "interval '67 days'")),
          'conversion window states 90', 'c_window');
      // The vesting moves with its stall bound (vest + 3), so the copy ("a week after") is what reddens.
      _redWith(_with(mig, (s) => s.replaceFirst("c_vest               CONSTANT interval := interval '7 days'", "c_vest               CONSTANT interval := interval '5 days'")
              .replaceFirst("c_stall              CONSTANT interval := interval '10 days'", "c_stall              CONSTANT interval := interval '8 days'")),
          '"a week after" vs c_vest 5', 'c_vest');
      // The first `IS DISTINCT FROM (CASE` is the live line 328 (line 788 is a comment).
      _redWith(_with(mig, (s) => s.replaceFirst("IS DISTINCT FROM (CASE calc.plan WHEN 'yearly' THEN 30", "IS DISTINCT FROM (CASE calc.plan WHEN 'yearly' THEN 31")),
          'reward CASE texts differ', 'second CASE');
      _redWith(_with(mig, (s) => s.replaceFirst("referrer_reward_days = CASE calc.plan WHEN 'yearly' THEN 30", "referrer_reward_days = CASE calc.plan WHEN 'yearly' THEN 31")),
          'reward CASE texts differ', 'first CASE');
      _redWith(_with(mig, (s) => s.replaceFirst("IS DISTINCT FROM (CASE calc.plan WHEN 'yearly' THEN 30 WHEN 'monthly' THEN 7 END)", "IS DISTINCT FROM (CASE WHEN calc.plan = 'yearly' THEN 31 ELSE 7 END)")),
          '1 reward CASEs read', 'second CASE reshaped');
      _redWith(_with('lib/core/copy/referral_copy.dart', (s) => '$s\nconst zz = "Invite a friend: 30 days of PRO";\n'),
          'states 30 days', 'a new referral string holding a server number that is not the grant');
      _redWith(_with('lib/features/profile/screens/invite_friends_sheet.dart', (s) => s.replaceFirst('within 7 days → 7 days of PRO', 'within 30 days → 30 days of PRO')),
          'invite_friends_sheet.dart: "', 'a widget line 7 -> 30');
      _redWith(_with('lib/core/copy/referral_copy.dart', (s) => '$s\nconst zz = "Invite a friend: 7 days of PRO";\n'),
          'S-ref lib/core/copy/referral_copy.dart: hits', 'a new referral string with an allowed number');
      // The server's uses of its constants.
      _redWith(_with(kReferral, (s) => s.replaceFirst('refereeSignupAge > SIGNUP_WINDOW_MS)', 'refereeSignupAge > SIGNUP_WINDOW_MS * 2)')),
          'window compare', 'window use doubled');
      _redWith(_with(kReferral, (s) => s.replaceFirst('p_days: DAYS_GRANTED,', 'p_days: 30,')), 'window compare', 'grant use replaced');
      _redWith(_with(mig, (s) => s.replaceFirst('c.created_at + c_window', "c.created_at + interval '30 days'")),
          'c_window use', 'c_window use replaced');
      _redWith(_with(mig, (s) => s.replaceFirst('rr.converted_at <= now() - c_vest', "rr.converted_at <= now() - interval '1 day'")),
          'c_window use', 'c_vest use replaced');
      // The row-scan bound, the stall alert and the boundary operators.
      _redWith(_with(mig, (s) => s.replaceFirst("c_scan               CONSTANT interval := interval '97 days'", "c_scan               CONSTANT interval := interval '30 days'")),
          'c_scan 30 days', 'c_scan');
      _redWith(_with(mig, (s) => s.replaceFirst("c_stall              CONSTANT interval := interval '10 days'", "c_stall              CONSTANT interval := interval '11 days'")),
          'c_stall 11 days', 'c_stall');
      _redWith(_with(mig, (s) => s.replaceFirst('s.start_date <= c.created_at + c_window', 's.start_date < c.created_at + c_window')),
          'c_window use', 'window boundary moved');
      for (final (from, to, label) in [
        ('c.created_at + c_window', 'c.created_at + c_window * 2', 'c_window doubled'),
        ('rr.converted_at <= now() - c_vest', 'rr.converted_at <= now() - c_vest * 2', 'c_vest doubled'),
        ('rr.created_at > now() - c_scan', 'rr.created_at > now() - c_scan / 2', 'c_scan halved'),
        ('rr.converted_at <= now() - c_stall', 'rr.converted_at <= now() - c_stall * 2', 'c_stall doubled'),
      ]) {
        _redWith(_with(mig, (s) => s.replaceFirst(from, to)), 'c_window use', label);
      }
      _redWith(_with(mig, (s) => s.replaceFirst('rr.converted_at <= now() - c_vest', 'rr.converted_at < now() - c_vest')),
          'c_window use', 'vest boundary moved');
      _redWith(_with(mig, (s) => s.replaceFirst('rr.created_at > now() - c_scan', "rr.created_at > now() - interval '30 days'")),
          'c_window use', 'c_scan use replaced');
      _redWith(_with(kReferral, (s) => s.replaceFirst('new Date(referee.created_at)', 'new Date(referee.last_sign_in_at)')),
          'window compare', 'window start column');
      _redWith({..._repo, 'supabase/migrations/182_zz_same_number.sql': sqlFunction(_repo, 'process_referral_conversions')},
          'two migrations numbered 182', 'same-number redefinition');
      // A later migration, lowercase and quoted, redefines the function.
      final body = sqlFunction(_repo, 'process_referral_conversions');
      final later = 'create or replace function "private"."process_referral_conversions"${body.substring(body.indexOf('('))}'
          .replaceFirst("interval '90 days'", "interval '60 days'")
          .replaceFirst("interval '97 days'", "interval '67 days'");
      _redWith({..._repo, 'supabase/migrations/990_zz_later.sql': '$later;\n'}, 'conversion window states 90 (want 60)',
          'later lowercase definition');
    });
  });

  group('body composition mutants', () {
    test('the daily limit: the database, the message and the three copies', () {
      final sql = _repo.keys.singleWhere((k) => k.endsWith('body_fat_scans_pro_daily.sql'));
      _redWith(_with(sql, (s) => s.replaceFirst('integer := 3;', 'integer := 4;')), 'the database 4', 'the SQL limit');
      _redWith(_with(kScanGate, (s) => s.replaceFirst('all 3 estimates', 'all 2 estimates')), 'states 2 a day', 'message');
      _redWith(_with(kEditProfile, (s) => s.replaceFirst('up to 3 a day', 'up to 5 a day')), 'states 5 a day', 'caption');
      _redWith(_with(kPaywallSheet, (s) => s.replaceFirst('up to 3 body fat', 'up to 6 body fat')), 'states 6 a day', 'paywall');
      _redWith(_with(kManual, (s) => s.replaceFirst('PRO: up to 3 a day; free', 'PRO: up to 7 a day; free')), 'states 7 a day', 'manual');
    });
  });

  group('use-line mutants: every edit to a line that mentions a pinned number reddens', () {
    const changed = 'a line mentioning a pinned number is new or changed';
    const body = 'the function body changed';
    const sql161 = 'supabase/migrations/161_record_paid_subscription.sql';
    const sql182 = 'supabase/migrations/182_play_subscriptions.sql';
    void line(String path, String from, String to, String label, [String expected = changed]) {
      _redWith(_with(path, (s) => s.replaceFirst(from, to)), expected, label);
    }

    test('prices (J-F1 to J-F4 and the harness)', () {
      line(kOrder, 'plan === "monthly" ? MONTHLY_PAISE : YEARLY_PAISE;', 'plan === "monthly" ? MONTHLY_PAISE : YEARLY_PAISE + 100;', 'order ternary + 100');
      line(kWebhook, 'const fullPrice = plan === "monthly" ? MONTHLY_PAISE : YEARLY_PAISE;', 'const fullPrice = plan === "monthly" ? MONTHLY_PAISE : YEARLY_PAISE * 2;', 'webhook ternary * 2');
      line(kWebhook, 'originalPaise: MONTHLY_PAISE, discountPct: 0', 'originalPaise: MONTHLY_PAISE * 2, discountPct: 0', 'originalPaise * 2');
      line(kVerify, 'if (amountPaise === MONTHLY_PAISE)', 'if (amountPaise + 1 === MONTHLY_PAISE)', 'compare left side');
      line(kWebhook, 'discountedPaise(MONTHLY_PAISE, pct)', 'discountedPaise(YEARLY_PAISE, pct)', 'discountedMonthly from the yearly price');
      _redWith(_with(kPromoPrice, (s) => _once(s, 'return Math.round(basePaise * (100 - pct) / 100);', 'return Math.round(basePaise * (100 - pct) / 50);')), changed, 'the promo-price port divisor (OI-608)');
      line(kOrder, 'amount: amountPaise,', 'amount: amountPaise * 2,', 'the charged amount doubled');
      line(kOrder, 'amountPaise = discountedPaise(amountPaise, discountPct);', 'amountPaise = discountedPaise(amountPaise, discountPct * 2);', 'promo pct doubled');
      line(kHarness, 's.amount ?? MONTHLY_PAISE', 's.amount ?? YEARLY_PAISE', 'harness default price');
      _redWith(_with(kWebhook, (s) => '$s\nconst zz = MONTHLY_PAISE * 3;\n'), changed, 'a new line using a price');
    });

    test('plan days, swaps, body composition, founder prices (J-F5, J-F6, J-F9)', () {
      line(sql161, 'v_days := 30;', 'v_days := 30 + 1;', 'stacked monthly days', body);
      line(sql161, 'v_base + make_interval(days => v_days)', 'v_base + make_interval(days => v_days) * 2', 'stacked end date doubled', body);
      line(kStacking, 'end.getDate() + days', 'end.getDate() + days + 1', 'plainEndDate');
      line(kSwapIndex, 'mapQuotaResult(rpcResult, limit)', 'mapQuotaResult(rpcResult, limit + 1)', 'swap limit echo');
      line(kSwapLogic, 'used: limit, limit }', 'used: limit + 1, limit }', 'swap result echo');
      line(kTelegram, '(YEARLY_PRICE_INR / 12)', '(YEARLY_PRICE_INR / 6)', 'telegram MRR');
    });

    test('round 8: writers, renamed locals, order, the other SQL functions (K-F1 to K-F4)', () {
      const sql128 = 'supabase/migrations/128_usage_counters.sql';
      line(kBodyComp, 'coachingNotes["last_bf_assessed_at"] = assessedAt;', 'coachingNotes["last_bf_assessed"] = assessedAt;', 'the 30-day stamp key renamed (writer)');
      line(kBodyComp, 'assessed_at: new Date().toISOString(),', 'assessed_at: new Date(0).toISOString(),', 'the stamp value');
      line(kWebhook, 'const actualPaise = paymentEntity.amount as number;', 'const actualPaise = (paymentEntity.amount as number) * 2;', 'webhook actual amount doubled');
      line(kWebhook, 'const pct = promo.discount_pct as number;', 'const pct = (promo.discount_pct as number) + 5;', 'webhook promo percent');
      line(kWebhook, 'let endDate = new Date(now);', 'let endDate = new Date(now.getTime() + 86400000);', 'webhook end date start');
      line(kVerify, 'final_amount: finalPaise,', 'final_amount: finalPaise * 2,', 'verify stored final amount');
      line(kStacking, 'p_plan: args.plan,', 'p_plan: args.plan === "monthly" ? "yearly" : "monthly",', 'stacked plan flipped');
      line(kAdmin, 'prices.yearlyInr / 12', 'prices.yearlyInr / 6', 'admin MRR');
      line(kDigest, 'price / 12 : price', 'price / 6 : price', 'digest MRR');
      line(sql182, 'PERFORM private.grant_referral_days(p_referee_id, p_days);', 'PERFORM private.grant_referral_days(p_referee_id, 14);', 'redeem grant passthrough', body);
      line(sql128, 'WHERE uc.used < p_limit', 'WHERE uc.used <= p_limit', 'consume_quota boundary', body);
      // Order and multiplicity, not only membership.
      _redWith(_with(kSwapLogic, (s) => s.replaceFirst('return { allowed: false, used: limit, limit };', '@@A@@')
              .replaceFirst('return { allowed: true, used: rpcResult, limit };', 'return { allowed: false, used: limit, limit };')
              .replaceFirst('@@A@@', 'return { allowed: true, used: rpcResult, limit };')),
          'moved, were duplicated or removed', 'the two returns of mapQuotaResult swapped');
      line(kWebhook, '      amountPaise: actualPaise,\n', '', 'one of three identical lines deleted', 'moved, were duplicated or removed');
    });

    test('round 9: the plan line, and loose number readers (L-F1, L-F2)', () {
      line(kWebhook, 'const plan = derived.plan;', 'const plan = derived.plan === "monthly" ? "yearly" : "monthly";', 'webhook plan flipped');
      line(kVerify, 'const plan = derived.plan;', 'const plan = derived.plan === "monthly" ? "yearly" : "monthly";', 'verify plan flipped');
      line(kOrder, 'const plan = String(body?.plan ?? "");', 'const plan = "monthly";', 'checkout plan forced');
      line(kDigest, 'monthly: 349,', 'monthly: 349 * 100,', 'digest price expression');
      // A figure read as its leading digits is not the figure.
      for (final bad in ['349.5', '349 + 1000', '349_5x']) {
        _redWith(_with(kDigest, (s) => s.replaceFirst('monthly: 349,', 'monthly: $bad,')), 'PLAN_PRICES_RUPEES', 'digest price $bad');
      }
      _redWith(_with(kLegacy, (s) => s.replaceFirst('₹349/month', '₹349.99/month')), 'is not an app price', 'a decimal price');
      _redWith(_with(kLegacy, (s) => s.replaceFirst('₹2,999/year', '₹2,99/year')), 'is not an app price', 'a malformed comma group');
      expect(rupeeScan({'lib/zz.dart': "const a = 'Paid ₹2,999. Then ₹349.'"}).map((e) => e.$2), [2999, 349]);
    });

    test('referral (J-F7, J-F8)', () {
      line(kReferral, 'if (refereeSignupAge > SIGNUP_WINDOW_MS) {', 'if (!(refereeSignupAge > SIGNUP_WINDOW_MS)) {', 'window refusal inverted');
      line(kReferral, 'days_granted: DAYS_GRANTED,', 'days_granted: DAYS_GRANTED + 1,', 'reply echo');
      line(sql182, 'PERFORM private.grant_referral_days(r.referrer_id, r.reward_days);', 'PERFORM private.grant_referral_days(r.referrer_id, 7);', 'reward passthrough', body);
      line(sql182, 'AND s.start_date <= c.created_at + c_window', 'AND s.start_date <= c.created_at + c_window OR true', 'window OR true', body);
      line(sql182, 'AND rr.converted_at <= now() - c_vest', 'AND rr.converted_at <= now() - c_vest\n       AND false', 'a new separate line, no name on it', body);
    });
  });

  test('readers: escapes and // in Dart strings, an identifier product, an object key twice', () {
    expect(dartStrings(r"x = 'don\'t 8 days'; // '9 days'"), ["don't 8 days"]);
    expect(dartStrings("x = 'https://a' + ' 8 days';"), ['https://a', ' 8 days']);
    // A renamed or deleted source says so by name (a problem or a refusal, never a null-check crash).
    for (final gone in [kLegacy, kStacking, kOrder]) {
      final without = {..._repo}..remove(gone);
      String said;
      try {
        said = allProblems(without).join('\n');
      } on StateError catch (e) {
        said = e.message;
      }
      expect(said, contains('file $gone is gone: remove or re-point its pins'), reason: 'removing $gone');
    }
    // tsCommentsBlanked: comments become spaces (newlines kept), literals and offsets stay.
    const ts = 'const a = "x // y"; // plan === "yearly" ? 1 : 2\n/* b */ const c = 3;';
    final blanked = tsCommentsBlanked(ts);
    expect(blanked.length, ts.length);
    expect(blanked, contains('"x // y"'));
    expect(blanked, isNot(contains('yearly')));
    expect(blanked, isNot(contains('b */')));
    expect(blanked.indexOf('const c'), ts.indexOf('const c'));
    expect('\n'.allMatches(blanked).length, 1);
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

/// record_paid_subscription: (v_days words, `v_days :=` assignments,
/// `make_interval(days => v_days)` uses), measured on migration 161.
const (int, int, int) kVDaysShape = (4, 2, 1);

/// process_referral_conversions: (the c_window, c_vest, c_scan and c_stall uses
/// with their operators, the four constants' words, `interval 'N days'`
/// literals), measured on migration 182.
const (int, int, int, int, int, int) kReferralSqlShape = (1, 1, 1, 1, 8, 4);

// The scans' hits per file on the base tree (read once; a change must be read
// and the pin updated).
const Map<String, List<int>> kRefScanFiles = {
  'lib/core/copy/referral_copy.dart': [7, 7, 7, 7],
  'lib/features/auth/screens/sign_in_screen.dart': [7],
  'lib/features/onboarding/screens/welcome_screen.dart': [7],
  'lib/features/profile/screens/apply_referral_sheet.dart': [7],
  'lib/features/profile/screens/invite_friends_sheet.dart': [7, 7],
  'lib/features/profile/screens/profile/profile_content.dart': [7, 7],
  'supabase/functions/redeem-referral/index.ts': [7],
};
const Map<String, List<int>> kSwapScanFiles = {
  'lib/core/services/day_swap/day_swap_copy.dart': [1, 3],
  'supabase/functions/_shared/day_swap_routing.ts': [1],
};

/// The pinned lines (see the use-line pins above). Read each one when it changes.
const Map<String, List<String>> kUseLines = {
  kOrder: [
    r'''const MONTHLY_PAISE = 34900;''',
    r'''const YEARLY_PAISE = 299900;''',
    r'''const latestPaid = latestEnding(rows.filter((r) => r.plan !== REFERRAL_TRIAL_PLAN));''',
    r'''const plan = String(body?.plan ?? "");''',
    r'''if (plan !== "monthly" && plan !== "yearly") {''',
    r'''let amountPaise = plan === "monthly" ? MONTHLY_PAISE : YEARLY_PAISE;''',
    r'''let discountPct = 0;''',
    r'''discountPct = promo!.discount_pct as number;''',
    r'''amountPaise = discountedPaise(amountPaise, discountPct);''',
    r'''discountPct = promo.discount_pct as number;''',
    r'''amountPaise = discountedPaise(amountPaise, discountPct);''',
    r'''amount: amountPaise,''',
    r'''billing_cycle: plan === "monthly" ? "monthly" : "annual",''',
    r'''discount_pct: discountPct,''',
  ],
  kWebhook: [
    r'''plainEndDate,''',
    r'''const MONTHLY_PAISE = 34900;''',
    r'''const YEARLY_PAISE = 299900;''',
    r'''amountPaise: number,''',
    r'''originalPaise: number;''',
    r'''if (amountPaise === MONTHLY_PAISE) {''',
    r'''return { plan: "monthly", promoApplied: false, promoCode: null, originalPaise: MONTHLY_PAISE, discountPct: 0 };''',
    r'''if (amountPaise === YEARLY_PAISE) {''',
    r'''return { plan: "yearly", promoApplied: false, promoCode: null, originalPaise: YEARLY_PAISE, discountPct: 0 };''',
    r'''const pct = promo.discount_pct as number;''',
    r'''const discountedMonthly = discountedPaise(MONTHLY_PAISE, pct);''',
    r'''const discountedYearly = discountedPaise(YEARLY_PAISE, pct);''',
    r'''if (amountPaise === discountedMonthly) {''',
    r'''return { plan: "monthly", promoApplied: true, promoCode, originalPaise: MONTHLY_PAISE, discountPct: pct };''',
    r'''if (amountPaise === discountedYearly) {''',
    r'''return { plan: "yearly", promoApplied: true, promoCode, originalPaise: YEARLY_PAISE, discountPct: pct };''',
    r'''): Promise<{ expectedPaise: number; promoApplied: boolean; discountPct: number }> {''',
    r'''const fullPrice = plan === "monthly" ? MONTHLY_PAISE : YEARLY_PAISE;''',
    r'''return { expectedPaise: fullPrice, promoApplied: false, discountPct: 0 };''',
    r'''return { expectedPaise: fullPrice, promoApplied: false, discountPct: 0 };''',
    r'''const pct = promo.discount_pct as number;''',
    r'''const discountedPrice = discountedPaise(fullPrice, pct);''',
    r'''return { expectedPaise: discountedPrice, promoApplied: true, discountPct: pct };''',
    r'''originalPaise: number,''',
    r'''finalPaise: number,''',
    r'''original_amount: originalPaise,''',
    r'''discount_applied: originalPaise - finalPaise,''',
    r'''final_amount: finalPaise,''',
    r'''const actualPaise = paymentEntity.amount as number;''',
    r'''const derived = await derivePlanFromAmount(actualPaise, promoCode, supabaseClient);''',
    r'''`[razorpay-webhook] amount ${actualPaise} paise does not match any plan payment_id=${razorpayPaymentId}` +''',
    r'''amountPaise: actualPaise,''',
    r'''const plan = derived.plan;''',
    r'''`[razorpay-webhook] notes.plan mismatch: client claimed ${boundedText(clientClaimedPlan)}, derived '${plan}' from amount ${actualPaise} — using derived`,''',
    r'''const { expectedPaise } =''',
    r'''if (actualPaise !== expectedPaise) {''',
    r'''`but computeExpectedAmount gives ${expectedPaise} paise, got ${actualPaise}`,''',
    r'''amountPaise: actualPaise,''',
    r'''let endDate = new Date(now);''',
    r'''if (plan === "monthly") {''',
    r'''endDate.setDate(endDate.getDate() + 30);''',
    r'''endDate.setDate(endDate.getDate() + 365);''',
    r'''`payment_id=${razorpayPaymentId} user_id=${userId} plan=${plan} amount_paise=${actualPaise} code=${codeToken(rec.code)}`,''',
    r'''amountPaise: actualPaise,''',
    r'''endDate = rec.endDate;''',
    r'''endDate = plainEndDate(now, plan === "monthly" ? 30 : 365);''',
    r'''end_date: endDate.toISOString(),''',
    r'''offInserted = { start: now.toISOString(), end: endDate.toISOString() };''',
    r'''`user_id=${userId} plan=${plan} amount_paise=${actualPaise} code=${pgErrorCode(insertError)}`,''',
    r'''derived.originalPaise,''',
    r'''actualPaise,''',
    r'''expires_at: endDate.toISOString(),''',
  ],
  kVerify: [
    r'''plainEndDate,''',
    r'''const MONTHLY_PAISE = 34900;''',
    r'''const YEARLY_PAISE = 299900;''',
    r'''amountPaise: number,''',
    r'''originalPaise: number;''',
    r'''if (amountPaise === MONTHLY_PAISE) {''',
    r'''return { plan: "monthly", promoApplied: false, promoCode: null, originalPaise: MONTHLY_PAISE, discountPct: 0 };''',
    r'''if (amountPaise === YEARLY_PAISE) {''',
    r'''return { plan: "yearly", promoApplied: false, promoCode: null, originalPaise: YEARLY_PAISE, discountPct: 0 };''',
    r'''const pct = promo.discount_pct as number;''',
    r'''const discountedMonthly = discountedPaise(MONTHLY_PAISE, pct);''',
    r'''const discountedYearly = discountedPaise(YEARLY_PAISE, pct);''',
    r'''if (amountPaise === discountedMonthly) {''',
    r'''return { plan: "monthly", promoApplied: true, promoCode, originalPaise: MONTHLY_PAISE, discountPct: pct };''',
    r'''if (amountPaise === discountedYearly) {''',
    r'''return { plan: "yearly", promoApplied: true, promoCode, originalPaise: YEARLY_PAISE, discountPct: pct };''',
    r'''originalPaise: number,''',
    r'''finalPaise: number,''',
    r'''original_amount: originalPaise,''',
    r'''discount_applied: originalPaise - finalPaise,''',
    r'''final_amount: finalPaise,''',
    r'''const actualPaise = payment.amount as number;''',
    r'''const derived = await derivePlanFromAmount(actualPaise, promoCode, supabase);''',
    r'''`Amount mismatch: ${actualPaise} paise does not match any plan payment_id=${paymentId}` +''',
    r'''amountPaise: actualPaise,''',
    r'''const plan = derived.plan;''',
    r'''`Plan mismatch: client claimed ${boundedText(clientClaimedPlan)}, derived '${plan}' from amount ${actualPaise}`,''',
    r'''const endDate = new Date(now);''',
    r'''if (plan === "yearly") {''',
    r'''endDate.setDate(endDate.getDate() + 365);''',
    r'''endDate.setDate(endDate.getDate() + 30);''',
    r'''let canonicalEndDateIso = endDate.toISOString();''',
    r'''`payment_id=${paymentId} user_id=${userId} plan=${plan} amount_paise=${actualPaise} code=${codeToken(rec.code)}`,''',
    r'''amountPaise: actualPaise,''',
    r'''canonicalEndDateIso = rec.endDate.toISOString();''',
    r'''const storedEnd = plainEndDate(now, plan === "yearly" ? 365 : 30);''',
    r'''`payment_id=${paymentId} user_id=${userId} plan=${plan} amount_paise=${actualPaise} ` +''',
    r'''derived.originalPaise,''',
    r'''actualPaise,''',
  ],
  kPromoPrice: [
    r'''export function discountedPaise(basePaise: number, pct: number): number {''',
    r'''return Math.round(basePaise * (100 - pct) / 100);''',
  ],
  kHarness: [
    r'''export const MONTHLY_PAISE = 34900;''',
    r'''export const YEARLY_PAISE = 299900;''',
    r'''amount: s.amount ?? MONTHLY_PAISE,''',
    r'''amount: s.amount ?? MONTHLY_PAISE,''',
  ],
  kStacking: [
    r'''const end = new Date(now);''',
    r'''end.setDate(end.getDate() + days);''',
    r'''return end;''',
    r'''p_plan: args.plan,''',
  ],
  kAdmin: [
    r'''const MONTHLY_PRICE_INR = 349;''',
    r'''const YEARLY_PRICE_INR = 2999;''',
    r'''prices: { monthlyInr: number; yearlyInr: number },''',
    r'''return counts.monthlyActive * prices.monthlyInr +''',
    r'''counts.yearlyActive * (prices.yearlyInr / 12);''',
    r'''monthlyInr: MONTHLY_PRICE_INR,''',
    r'''yearlyInr: YEARLY_PRICE_INR,''',
    r'''current_monthly_price_inr: MONTHLY_PRICE_INR,''',
    r'''current_yearly_price_inr: YEARLY_PRICE_INR,''',
  ],
  kTelegram: [
    r'''const MONTHLY_PRICE_INR = 349;''',
    r'''const YEARLY_PRICE_INR = 2999;''',
    r'''const mrr = monthly * MONTHLY_PRICE_INR + yearly * (YEARLY_PRICE_INR / 12);''',
  ],
  kDigest: [
    r'''export const PLAN_PRICES_RUPEES: Readonly<Record<string, number>> = {''',
    r'''monthly: 349,''',
    r'''yearly: 2999,''',
    r'''let rupeesExact = 0;''',
    r'''const price = PLAN_PRICES_RUPEES[r.plan];''',
    r'''if (price === undefined) {''',
    r'''rupeesExact += r.plan === "yearly" ? price / 12 : price;''',
    r'''return { rupees: Math.round(rupeesExact), unknownPlanCount, playCount, playTesterCount };''',
    r'''`⚠ ${mrr.unknownPlanCount} subscription(s) with an unpriced plan value excluded from MRR — add to PLAN_PRICES_RUPEES`,''',
  ],
  kSwapIndex: [
    r'''import { isProUser } from "../_shared/subscription.ts";''',
    r'''mapQuotaResult,''',
    r'''const FREE_LIMIT = 1;''',
    r'''const PRO_LIMIT = 3;''',
    r'''return jsonError(400, "method_not_allowed", requestId);''',
    r'''const isPro = await isProUser(supabase, userId);''',
    r'''const limit = isPro ? PRO_LIMIT : FREE_LIMIT;''',
    r'''const { data: rpcResult, error: rpcErr } = await supabase.rpc("consume_quota", {''',
    r'''p_limit: limit,''',
    r'''if (rpcErr || typeof rpcResult !== "number") {''',
    r'''rpcErr ? rpcErr.message : `consume_quota returned ${JSON.stringify(rpcResult)}`,''',
    r'''const outcome = mapQuotaResult(rpcResult, limit);''',
    // OI-287 (1e852c): the reply also names the tier its limit belongs to. The tier is
    // read back from `outcome.limit` in read_mode.ts (`limitForTier`, the one rule), so
    // no tier line above changed and P4's use counts hold.
    r'''JSON.stringify(replyWithTier(outcome)),''',
  ],
  kSwapLogic: [
    r'''export const FREE_DAY_SWAP_LIMIT = 1;''',
    r'''export const PRO_DAY_SWAP_LIMIT = 3;''',
    r'''export function limitForTier(isPro: boolean): number {''',
    r'''return isPro ? PRO_DAY_SWAP_LIMIT : FREE_DAY_SWAP_LIMIT;''',
    r'''allowed: boolean;''',
    r'''limit: number;''',
    r'''rpcResult: number,''',
    r'''limit: number,''',
    r'''if (rpcResult === -1) {''',
    r'''return { allowed: false, used: limit, limit };''',
    r'''return { allowed: true, used: rpcResult, limit };''',
  ],
  kReferral: [
    r'''const SIGNUP_WINDOW_MS = 7 * 24 * 60 * 60 * 1000;''',
    r'''const DAYS_GRANTED = 7;''',
    r'''const refereeSignupAge = Date.now() - new Date(referee.created_at).getTime();''',
    r'''if (refereeSignupAge > SIGNUP_WINDOW_MS) {''',
    r'''p_days: DAYS_GRANTED,''',
    r'''JSON.stringify({ success: true, days_granted: DAYS_GRANTED, request_id: requestId }),''',
  ],
  kBodyComp: [
    r'''.select("coaching_notes")''',
    r'''if (prefRow?.coaching_notes) {''',
    r'''coachingNotes = JSON.parse(prefRow.coaching_notes as string);''',
    r'''assessed_at: new Date().toISOString(),''',
    r'''const assessedAt = outcome.result["assessed_at"] as string;''',
    r'''coachingNotes["last_bf_assessed_at"] = assessedAt;''',
    r'''{ user_id: userId, coaching_notes: JSON.stringify(coachingNotes) },''',
  ],
  'sql:record_paid_subscription': [
    r'''v_days integer;''',
    r'''v_days := 30;''',
    r'''v_days := 365;''',
    r'''p_user_id, p_plan, 'active', v_now, v_base + make_interval(days => v_days),''',
  ],
  'sql:process_referral_conversions': [
    r'''c_window CONSTANT interval := interval '90 days';''',
    r'''c_vest CONSTANT interval := interval '7 days';''',
    r'''c_scan CONSTANT interval := interval '97 days';''',
    r'''c_stall CONSTANT interval := interval '10 days';''',
    r'''AND rr.converted_at <= now() - c_stall''',
    r'''AND (rr.created_at > now() - c_scan OR rr.converted_at IS NOT NULL)''',
    r'''AND s.start_date <= c.created_at + c_window''',
    r'''referrer_reward_days = CASE calc.plan WHEN 'yearly' THEN 30 WHEN 'monthly' THEN 7 END''',
    r'''OR rr.referrer_reward_days IS DISTINCT FROM (CASE calc.plan WHEN 'yearly' THEN 30 WHEN 'monthly' THEN 7 END))''',
    r'''SELECT rr.id, rr.referrer_id, rr.referrer_reward_days AS reward_days''',
    r'''AND rr.converted_at <= now() - c_vest''',
    r'''PERFORM private.grant_referral_days(r.referrer_id, r.reward_days);''',
  ],
  'sql:grant_referral_days': [
    r'''CREATE OR REPLACE FUNCTION private.grant_referral_days(p_user_id uuid, p_days integer)''',
    r'''IF p_user_id IS NULL OR p_days IS NULL OR p_days < 1 OR p_days > 30 THEN''',
    r'''RAISE EXCEPTION 'grant_referral_days: a user and 1..30 days are required (got %, %)', p_user_id, p_days''',
    r'''INSERT INTO store_reward_deferrals (user_id, store, days) VALUES (p_user_id, 'play', p_days);''',
    r'''PERFORM private.grant_referral_days_direct(p_user_id, p_days);''',
  ],
  'sql:grant_referral_days_direct': [
    r'''CREATE FUNCTION private.grant_referral_days_direct(p_user_id uuid, p_days integer)''',
    r'''IF p_user_id IS NULL OR p_days IS NULL OR p_days < 1 OR p_days > 30 THEN''',
    r'''RAISE EXCEPTION 'grant_referral_days_direct: a user and 1..30 days are required (got %, %)', p_user_id, p_days''',
    r'''VALUES (p_user_id, 'referral_trial', 'active', now(), now() + (p_days || ' days')::interval);''',
    r'''SET end_date = end_date + (p_days || ' days')::interval''',
  ],
  'sql:redeem_referral_atomic': [
    r'''p_days integer''',
    r'''code, referrer_id, referee_id, days_granted_each, referrer_rewarded, referee_rewarded''',
    r'''p_code, p_referrer_id, p_referee_id, p_days, false, true''',
    r'''PERFORM private.grant_referral_days(p_referee_id, p_days);''',
  ],
  'sql:consume_quota': [
    r'''p_limit integer''',
    r'''IF p_limit IS NULL OR p_limit < 0 THEN''',
    r'''RAISE EXCEPTION 'consume_quota: invalid limit %', p_limit;''',
    r'''IF p_limit = 0 THEN''',
    r'''INSERT INTO public.usage_counters AS uc (user_id, quota_key, window_start, used, updated_at)''',
    r'''SET used = uc.used + 1, updated_at = now()''',
    r'''WHERE uc.used < p_limit''',
    r'''RETURNING uc.used INTO v_used;''',
  ],
};

/// Whole-body fingerprints of the SQL functions that state a pinned number.
const Map<String, int> kSqlFingerprints = {
  'sql:record_paid_subscription': -8348894563337049133,
  'sql:process_referral_conversions': 468317583597960297,
  'sql:grant_referral_days': 1596462338958950679,
  'sql:grant_referral_days_direct': -7245212747965166389,
  'sql:redeem_referral_atomic': -4883459526995967601,
  'sql:consume_quota': 2515654568463899400,
};
