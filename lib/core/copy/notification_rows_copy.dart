// OI-737: when the messages of the Notifications screen come. Each line is true
// whether or not the server sends the workout reminder early (AS7).

class NotificationRowsCopy {
  NotificationRowsCopy._();

  static const String morning = 'Around your wake-up time';

  /// The hours are `kMorningMessageFrom` and `kMorningMessageTo`.
  static const String morningOutside =
      'No message for this wake-up time. It comes for one from 3:30 AM to '
      '12:29 PM.';
  static const String workout =
      'On training days, when your workout is not finished yet';
  static const String recap = 'Sunday evening, with PRO';
  /// What the chip does, for a screen reader and on a long press.
  static const String wakeUpMenu = 'Change your wake-up time';
  static const String wakeUpNotSaved =
      'That went wrong. Your wake-up time stays as it was.';
}
