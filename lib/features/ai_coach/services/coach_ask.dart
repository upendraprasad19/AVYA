/// The words of the coach's own questions in the chat: what it asks, and what
/// the two buttons say. Every yes begins with "Aye", every no is [kCoachNo],
/// so a sentence of the coach that names a button can be made true by words
/// alone ([coachButtonWords]).
library;

/// The name a yes button has inside a sentence ("Tap Aye to log it.").
const String kCoachYes = 'Aye';

/// Every no button. The one exception is the workout draft ([kCoachDiscard]):
/// its no throws away sets the user may have edited.
const String kCoachNo = 'Not now';
const String kCoachDiscard = 'Discard';

/// The quiet line after a no, and after a question nobody answered in time.
const String kCoachLeftLine = 'Left as it was.';
const String kCoachTooOldLine = 'Too old now. Ask me again.';

/// What the coach asks and what yes says.
typedef CoachAsk = ({String question, String yes});

const CoachAsk _logIt = (question: 'Log it?', yes: 'Aye, log it');

/// The coach shows the whole change first (`ToolConfirmSheet`).
const CoachAsk kCoachAskShow = (
  question: 'Shall I make this change? You see all of it first.',
  yes: 'Aye, show me',
);

const Map<String, CoachAsk> _asks = {
  'log_set': _logIt,
  'log_meal_by_text': _logIt,
  'swap_exercise': (question: 'Swap it?', yes: 'Aye, swap it'),
  'swap_workout_days': (question: 'Swap them?', yes: 'Aye, swap them'),
  'shorten_workout': (question: 'Shorten it?', yes: 'Aye, shorten it'),
  'create_custom_exercise': (
    question: 'Add this exercise?',
    yes: 'Aye, add it',
  ),
  'modify_workout_for_injury': kCoachAskShow,
  'reschedule_week': kCoachAskShow,
  'generate_hotel_workout': kCoachAskShow,
  'regenerate_plan_block': kCoachAskShow,
  'switch_goal': kCoachAskShow,
  'create_custom_template': kCoachAskShow,
  'schedule_template': kCoachAskShow,
};

/// The question of a typed card in the chat. A type this app does not know
/// yet still gets an honest one.
CoachAsk coachAskOf(String type) =>
    _asks[type] ?? (question: 'Shall I?', yes: 'Aye, do it');

/// Yes on the sheet that shows the whole change: this one does it.
String coachSheetYes(String type) => switch (type) {
  'modify_workout_for_injury' || 'switch_goal' => 'Aye, change it',
  'reschedule_week' => 'Aye, move them',
  'generate_hotel_workout' => 'Aye, use it',
  'regenerate_plan_block' => 'Aye, rebuild it',
  'create_custom_template' => 'Aye, save it',
  'schedule_template' => 'Aye, schedule it',
  _ => coachAskOf(type).yes,
};

const String _mark = '["\'“”‘’*_`]*';
const String _caps =
    'APPLY(?:\\s+or\\s+|\\s*/\\s*)CONFIRM|APPLY|CONFIRM|SKIP|DISMISS|DISCARD';

/// Where a phrase ends after a name; a word that goes on is advice
/// ("Tap APPLY or SKIP the warm-up").
const String _phraseEnd =
    '(?=$_mark(?:[.,;:!?)]|\\s*\$|\\s+'
    '(?:to|or|and|below|above|now|again|button)\\b))';
const String _tapOrPress = '[Tt]ap(?:s|ped|ping)?|[Pp]ress(?:es|ed|ing)?';
const String _on = '\\s+(?:on\\s+)?(?:the\\s+)?(?:card[\'’]s\\s+)?$_mark';

/// "Tap APPLY", "hit the **SKIP**": capitals, after any verb of tapping.
final RegExp _capsAfterVerb = RegExp(
  '\\b((?:$_tapOrPress|[Hh]it(?:s|ting)?|[Cc]lick(?:s|ed|ing)?'
  '|[Cc]hoos(?:e|ing)|[Ss]elect(?:s|ed|ing)?)$_on)($_caps)\\b',
);

/// "Tap Apply", "press confirm to ...": small letters are also plain English
/// ("Select skip rope"), so only after tap and press, and only where the name
/// ends the phrase.
final RegExp _wordAfterTap = RegExp(
  '\\b((?:$_tapOrPress)$_on)'
  '([Aa]pply(?:\\s+or\\s+|\\s*/\\s*)[Cc]onfirm'
  '|[Aa]pply|[Cc]onfirm|[Ss]kip|[Dd]ismiss|[Dd]iscard)'
  '$_phraseEnd',
);

/// "the APPLY button", "APPLY dabao", "APPLY par tap karo", and the same in
/// Hindi letters, which have no `\\b`.
final RegExp _capsFirst = RegExp(
  '\\b($_caps)($_mark\\s+'
  '(?:(?:button|dab\\w*|(?:par|pe|ko)\\s+(?:tap|click|press|dab)\\w*)\\b'
  '|(?:(?:पर|को)\\s+)?(?:टैप|क्लिक|दबा)))',
);

/// "Tap Aye or SKIP.": the second name, once the first is renamed.
final RegExp _secondName = RegExp(
  '\\b((?:$_tapOrPress)$_on(?:$kCoachYes|$kCoachNo)$_mark'
  '(?:\\s+or\\s+|\\s*/\\s*)$_mark)($_caps)$_phraseEnd',
);

/// Two capitals after the name: it is the name of something else
/// ("tap APPLY CODE", "tap CONFIRM SIGN OUT").
final RegExp _longerName = RegExp('^ [A-Z]{2}');

final RegExp _queuedTap = RegExp('Queued[.!,]\\s+([Tt])(?=ap )');
final RegExp _queuedLogs = RegExp('Queued[.!,]\\s+(?=It logs )');

String _nameNow(String old) {
  final o = old.toLowerCase();
  if (o == 'skip' || o == 'dismiss') return kCoachNo;
  return o == 'discard' ? kCoachDiscard : kCoachYes;
}

/// A coach sentence with the names the buttons have NOW. The server, older
/// replies and the coach's own history go on saying APPLY, CONFIRM, SKIP.
/// Only a name inside a tap phrase changes, never a word of advice
/// ("Do NOT SKIP your warm-up") and never the rest of the sentence.
String coachButtonWords(String text) {
  String renamed(Match m, String Function() to) =>
      _longerName.hasMatch(text.substring(m.end)) ? m[0]! : to();
  text = text.replaceAllMapped(
    _capsAfterVerb,
    (m) => renamed(m, () => '${m[1]}${_nameNow(m[2]!)}'),
  );
  text = text.replaceAllMapped(
    _wordAfterTap,
    (m) => '${m[1]}${_nameNow(m[2]!)}',
  );
  text = text.replaceAllMapped(_secondName, (m) => '${m[1]}${_nameNow(m[2]!)}');
  text = text.replaceAllMapped(_capsFirst, (m) => '${_nameNow(m[1]!)}${m[2]}');
  return text
      .replaceAllMapped(_queuedTap, (_) => 'T')
      .replaceAll(_queuedLogs, '');
}
