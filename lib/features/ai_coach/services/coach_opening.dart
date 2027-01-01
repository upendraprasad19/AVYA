/// The coach's own first line of the day, and the one after a workout (plan
/// docs/plans/coach-speaks-first.md). Pure: what Home knows goes in, the words
/// and the buttons come out.
library;

import 'package:icanbefitter/core/copy/missed_question_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/part_of_day.dart';
import 'package:icanbefitter/features/home/services/rest_day_line.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';

/// What a button of the opening does; its words.
enum CoachOpeningAction {
  start('Start workout'),
  shorten('Make it $kCoachShortMinutes min'),
  carryOut('Aye, today'),
  leave('Not now'),
  logMeal('Log a meal'),
  askFood('What should I eat now?');

  const CoachOpeningAction(this.words);
  final String words;
}

/// What "Make it 30 min" makes of a day, and from where it is worth asking.
const int kCoachShortMinutes = 30;
const int _longDayMinutes = 40;

typedef CoachOpening = ({String text, List<CoachOpeningAction> actions});

/// A missed workout that can be done today.
typedef MissedToday = ({String day, bool yesterday, String workout});

/// What the coach says first, null when Home already speaks of it
/// ([homeSpeaks]) or there is nothing to say. [row]: today's stored day.
/// [minutes]: as Home's card, null when it cannot be told. [protein]: grams
/// eaten and the target, null when food is not to be spoken of. [putAway]:
/// "Not now" was said to a missed workout today.
CoachOpening? coachOpeningOf({
  required bool homeSpeaks,
  required Map<String, dynamic>? row,
  required String workout,
  required String rank,
  required DateTime now,
  required int? minutes,
  required MissedToday? missed,
  required bool putAway,
  required bool hasTrained,
  required NextSession? next,
  required ({int eaten, int target})? protein,
  required bool aiOpen,
}) {
  if (homeSpeaks) return null;
  if (row?['status'] == 'completed') {
    return (
      text: '$workout carried out. Well done, $rank.',
      actions: [if (protein != null && aiOpen) CoachOpeningAction.askFood],
    );
  }
  if (putAway) return null;
  if (missed != null) {
    final whose = missed.yesterday
        ? 'Yesterday'
        : MissedQuestionCopy.weekday(DaySwapRules.utcDate(missed.day));
    return (
      text:
          "$whose's ${missed.workout} is still on the orders. Carry it out today?",
      actions: const [CoachOpeningAction.carryOut, CoachOpeningAction.leave],
    );
  }
  final type = row?['type'] as String? ?? 'rest';
  if (!PlanEngineFlags.isRestDayConsideringLogged(type)) {
    if (!DaySwapRules.isWorkoutHost(row)) {
      // Skipped, or a legacy rest row with a workout's type.
      return null;
    }
    return (
      text:
          '${partOfDayWord(now.toLocal().hour)}, $rank. $workout is on today\'s orders.'
          '${minutes == null ? '' : ' About $minutes minutes.'}',
      actions: [
        CoachOpeningAction.start,
        if (minutes != null && minutes > _longDayMinutes)
          CoachOpeningAction.shorten,
      ],
    );
  }
  final today = istMidnight(now);
  if (type == 'rest' && row != null && hasTrained) {
    return (
      text: [
        'Shore leave today, $rank.',
        if (protein != null)
          'Protein stands at ${protein.eaten} of ${protein.target} g.',
        if (next != null)
          '${next.name} is next, ${whenWords(today, next.date)}.',
      ].join(' '),
      actions: [if (protein != null) CoachOpeningAction.logMeal],
    );
  }
  return (
    text: restDayLine(
      today: today,
      hasTrained: hasTrained,
      planned: row != null && type == 'rest',
      next: next,
    ),
    actions: const [],
  );
}

/// One message of the thread that is somebody's.
typedef CoachTurn = ({DateTime at, bool user, String text});

/// How long the coach says nothing first after talk of pain or illness.
const Duration kCoachQuietFor = Duration(hours: 72);

/// An answer that sends somebody to a doctor or a helpline. The server adds
/// such a line to an answer about an emergency, a crisis, or a health condition
/// it was told of (`_shared/emergency_line.ts`, `crisis_line.ts`,
/// `health_first.ts`).
final RegExp _sendsToHelp = RegExp(
  r'\b(?:doctors?|physicians?|physio\w*|therapists?|counsell?ors?'
  r'|psychiatrists?|psycholog\w+|14416|9152987821|tele-?manas|112)\b'
  '|डॉक्टर',
  caseSensitive: false,
);

/// The user's own words for it, whole words only ("will", "drill", "chote" are
/// none). Hindi letters have no `\b`.
final RegExp _hurts = RegExp(
  r'\b(?:pain|pains|painful|hurts?|hurting|injur(?:ed|y|ies)|sprain(?:ed)?'
  r'|strain(?:ed)?|torn|swollen|sick|ill|unwell|not feeling well|fever|dizzy'
  r'|dizziness|faint(?:ed)?|nausea|vomit(?:ed|ing)?|headaches?|surgery'
  r'|operation|pregnant|asthma|diabet(?:es|ic)|depress(?:ed|ion)|anxious'
  r'|anxiety|(?:back|stomach|tummy|tooth|belly)?aches?|aching|numb(?:ness)?|dard|chot|moch|bimar|bimaar|beemar|bukhar|bukhaar|chakkar)\b'
  // dard, chot, moch, bimar, bukhar, chakkar
  // Of hurting oneself. When the answer came through it names a helpline
  // (`crisis_line.ts` is the judge of it); this is for the one that failed, so
  // it is wide: a wrong hit costs one greeting.
  r'|\b(?:suicid\w*|self[- ]?harm\w*|kill(?:ing)? my ?self|end(?:ing)? my life'
  r'|(?:want to|wanna) (?:die|disappear|end it)|(?:hurt|harm|cut)(?:ing)? my ?self'
  r'|(?:do not|don.?t) want to live|overdos\w*|hopeless|khud ?kh?ushi'
  r'|aa?tma ?hatt?ya|khud ?ko (?:khatam|nu[kq]saa?n|maar)|mar(?:na| ?jaa?na)'
  r'|j(?:ee?|i)na nahi+n?|apni jaan)\b'
  '|आत्महत्या|खुदकुशी|ख़ुदकुशी|सुसाइड|मरना|मर जाना|जीना नहीं'
  '|दर्द|चोट|मोच'
  '|बीमार|बुखार'
  '|चक्कर',
  caseSensitive: false,
);

/// Whether the coach may speak first now: nobody has said anything today yet,
/// or a workout was finished since ([finishedAt]). [turns]: the thread as it is
/// shown, newest last. [talk]: what was said, a cleared thread's too.
bool openingStands({
  required List<CoachTurn> turns,
  required List<CoachTurn> talk,
  required DateTime now,
  required DateTime? finishedAt,
}) {
  for (final t in talk) {
    if (now.difference(t.at) >= kCoachQuietFor) continue;
    if ((t.user ? _hurts : _sendsToHelp).hasMatch(t.text)) return false;
  }
  if (turns.isEmpty) return true;
  final last = turns.last.at;
  if (istDateStr(last) != istDateStr(now)) return true;
  return finishedAt != null && last.isBefore(finishedAt);
}

/// What the chat itself marks a day with: the coach has just said so.
const Set<String> _doneInChat = {'auto', 'tap', 'chat_card'};

/// When today's workout was finished outside the chat: the latest time its
/// rows hold ([row] the schedule day, [log] the `wlog_` of it).
DateTime? workoutFinishedAt(
  Map<dynamic, dynamic>? row,
  Map<dynamic, dynamic>? log,
) {
  if (row?['status'] != 'completed') return null;
  if (_doneInChat.contains(row?['completed_via'])) return null;
  DateTime? latest;
  void see(DateTime? at) {
    if (at != null && (latest == null || at.isAfter(latest!))) latest = at;
  }

  for (final m in [row, log]) {
    final ms = m?['completed_at_ms'];
    if (ms is int) see(DateTime.fromMillisecondsSinceEpoch(ms));
    // With no zone it is this device's own time.
    see(DateTime.tryParse('${m?['completed_at'] ?? ''}'));
  }
  return latest;
}
