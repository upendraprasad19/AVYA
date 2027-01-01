// OI-737: the hours of the morning message. It goes out at the quarter hour at
// or before the wake-up time, by two crons (migration 046):
// `*/15 22-23 * * *` and `*/15 0-6 * * *` UTC, 03:30 to 12:29 IST.
// `test/contracts/morning_message_hours_test.dart` reads them there.

/// The first and the last minute of the day a wake-up time gets a message for.
const int kMorningMessageFrom = 3 * 60 + 30;
const int kMorningMessageTo = 12 * 60 + 29;

/// The wake-up time the server takes for a profile without one.
const String kDefaultWakeUp = '07:00';

bool morningMessageReaches(int wakeMinute) =>
    wakeMinute >= kMorningMessageFrom && wakeMinute <= kMorningMessageTo;
