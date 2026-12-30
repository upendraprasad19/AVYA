// The words of Home's question about a missed workout (first month 3a, agreed
// by the founder 2026-12-28).

abstract final class MissedQuestionCopy {
  static const question = 'What got in the way?';
  static const noTime = 'No time';
  static const tooTired = 'Too tired, or not in the mood';
  static const forgot = 'Forgot';
  static const another = 'Another reason';
  static const closed = "Closed. I won't ask again this week.";

  static const partQuestion = 'When do you train?';
  static const mornings = 'Mornings';
  static const evenings = 'Evenings';

  static const whichTime = 'What time suits you?';
  static const keepTime = 'Keep it';
  static const changeTime = 'Change';
  static const pickTime = 'Pick a time';
  static const timeNotSaved = 'Could not save the time.';

  static const noGym = 'No gym';
  static const sickOrHurt = 'Sick or hurt';
  static const whatWasIt = 'What was it?';
  static const tellUs = 'Something else? Tell us';
  static const send = 'Send';

  static const moveToTomorrow = 'Move to tomorrow';
  static const moveToToday = 'Move to today';
  static const tonight = "I'll do it tonight";
  static const notThisTime = 'Not this time';
  static const ok = 'OK';
  static const notMoved = 'Could not move it. Please try again.';

  static const _weekdays = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
    'Sunday',
  ];
  static String weekday(DateTime day) => _weekdays[day.weekday - 1];

  /// A missed day before yesterday, opened from the welcome-back card.
  static String eyebrowOlder(String weekday, String workout) =>
      "${weekday.toUpperCase()}'S ${workout.toUpperCase()}";

  static String eyebrow(String workout, {required bool evening}) =>
      "${evening ? "TODAY'S" : "YESTERDAY'S"} ${workout.toUpperCase()}";

  static String stillRight(String clock) => '$clock. Still right?';

  static String offerTomorrow(String workout) =>
      'Tomorrow is your rest day. Do $workout then?';
  static String offerToday(String weekday, String workout,
          {required bool morningPerson}) =>
      "Today is your rest day. Do $weekday's $workout "
      '${morningPerson ? 'today' : 'this evening'}?';
  static String moved(String workout, {required bool toToday}) =>
      '$workout is on ${toToday ? 'today' : 'tomorrow'}.';

  static String _name(String name) => name.isEmpty ? '' : ', $name';

  /// [days] until the next workout ([on] its day), null when none is planned.
  static String lifeHappens(String name, int? days, DateTime? on) =>
      "It's okay, life happens${_name(name)}."
      '${days == null || on == null ? '' : " Let's get back to it ${_when(days, on)}."}';

  static String stayStrong(String name, int? days, DateTime? on) =>
      'Stay strong${_name(name)}.'
      '${days == null || on == null ? '' : switch (days) {
          0 => ' Come back today stronger.',
          1 => ' Come back tomorrow stronger.',
          _ => ' Come back stronger on ${weekday(on)}.',
        }}';

  static String _when(int days, DateTime on) => switch (days) {
        0 => 'today',
        1 => 'tomorrow',
        _ => 'on ${weekday(on)}',
      };

  static String reminder(String clock) =>
      "I'll remind you at $clock on workout days.";
}
