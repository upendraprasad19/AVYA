import 'wardroom_copy.dart';

/// `Friday's workout wasn't completed, so it wasn't saved.`; [today] and
/// [missedDay] are IST days (`yyyy-MM-dd`).
String missedWorkoutLine(String missedDay, {required String today}) {
  final day = DateTime.parse('${missedDay}T00:00:00Z');
  final ago = DateTime.parse('${today}T00:00:00Z').difference(day).inDays;
  const names = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
    'Sunday',
  ];
  return WardroomCopy.missedWorkoutTemplate
      .replaceAll('{day}', ago == 1 ? 'Yesterday' : names[day.weekday - 1]);
}
