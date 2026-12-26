import '../utils/exercise_name_identity.dart';
import 'custom_exercise_rules.dart';
import 'hive_service.dart';

/// The one name rule for a workout template: a name is held once in the
/// library, whoever creates the template (the Template Builder, the coach's
/// `createCustomTemplate`).
///
/// "The same name" is the app's rule for a created name,
/// [exerciseDuplicateKey] (case, spacing, curly apostrophes). That is stricter
/// than the cloud's `UNIQUE (user_id, name)`, which compares exact text, on
/// purpose: two names a person reads as one are one.
///
/// It reads THIS device's library. A template with the same name made on
/// another device and not yet restored here is not seen.
class TemplateNames {
  TemplateNames._();

  /// The id of a template that holds [name], or null. [exceptId] is the
  /// template being edited (its own name is not "taken" by itself).
  static String? takenBy(String name, {String? exceptId}) {
    final wanted = exerciseDuplicateKey(name);
    final box = HiveService.instance.workoutBox;
    for (final key in box.keys) {
      final row = box.get(key);
      if (row is! Map || row['type'] != 'template') continue;
      final id = (row['id'] ?? key).toString();
      if (exceptId != null && (id == exceptId || key.toString() == exceptId)) {
        continue;
      }
      final held = row['name'];
      if (held is String && exerciseDuplicateKey(held) == wanted) return id;
    }
    return null;
  }

  /// The sentence both doors show for a taken [name].
  static String alreadyExistsMessage(String name) =>
      'A template called "$name" already exists in your library.';

  /// Whether a Template Builder save must be refused for its name. A create is
  /// always checked. An edit is checked only when its name key changed: an
  /// edit that keeps its name always saves, also when a duplicate of it exists
  /// from before the rule. [isTaken] is [takenBy] for the new name (passed in
  /// so this stays pure).
  static bool blocksSave({
    required String newName,
    required String? originalName,
    required bool isTaken,
  }) {
    if (!isTaken) return false;
    if (originalName == null) return true;
    return exerciseDuplicateKey(newName) != exerciseDuplicateKey(originalName);
  }

  /// The Template Builder's save check: the sentence to show, or null to save.
  /// [editingId] is the template being edited (null for a new one) and
  /// [originalName] the name it had when the screen opened.
  static String? saveRefusal({
    required String name,
    required String? editingId,
    required String? originalName,
  }) {
    final refused = blocksSave(
      newName: name,
      originalName: editingId == null ? null : originalName,
      isTaken: takenBy(name, exceptId: editingId) != null,
    );
    return refused ? alreadyExistsMessage(name) : null;
  }
}

/// The library's one order, for Train's MY TEMPLATES and for the
/// `saved_templates` list the coach reads: ASCENDING by `created_at` (the
/// oldest first, a new template at the end), then by name, then by id.
///
/// A coach split's days are created with stamps one millisecond apart, so they
/// sit together in the coach's order. A row whose `created_at` does not parse
/// sorts last. Rows of a split made before this rule share ONE stamp, so they
/// stay together but in name order.
List<Map<String, dynamic>> templatesInLibraryOrder(
    Iterable<Map<String, dynamic>> rows) {
  int? stampOf(Map<String, dynamic> row) {
    final raw = row['created_at'];
    if (raw is! String) return null;
    return DateTime.tryParse(raw)?.microsecondsSinceEpoch;
  }

  String textOf(Map<String, dynamic> row, String field) =>
      (row[field] ?? '').toString();

  final sorted = rows.toList();
  sorted.sort((a, b) {
    final sa = stampOf(a);
    final sb = stampOf(b);
    if (sa != sb) {
      if (sa == null) return 1;
      if (sb == null) return -1;
      return sa.compareTo(sb);
    }
    final byName = textOf(a, 'name').compareTo(textOf(b, 'name'));
    if (byName != 0) return byName;
    return textOf(a, 'id').compareTo(textOf(b, 'id'));
  });
  return sorted;
}

/// OI-604: the Template Builder's name check, pure. Blank after `trim()` is
/// always refused. The length is checked on a create ([originalName] null)
/// and on an edit whose trimmed name differs from the trimmed stored one: an
/// edit that keeps its name always saves (the `TemplateNames.blocksSave`
/// precedent), since a coach-made row is stored as `<stem> - <day name>` and
/// can be longer than the rule. The Builder passes a null [originalName] for
/// every create, also one opened with a name (OI-604, the one name rule).
String? templateBuilderNameError(
    {required String text, required String? originalName}) {
  final error = customNameError(text, what: 'Template');
  if (error == null) return null;
  final trimmed = text.trim();
  if (trimmed.isEmpty) return error;
  if (originalName != null && trimmed == originalName.trim()) return null;
  return error;
}

/// OI-604: the name field's `maxLength`, or null when the screen opened with
/// a stored name longer than the rule (Flutter would cut it at a keystroke).
int? templateBuilderNameMaxLength(String? originalName) =>
    (originalName == null || shownLength(originalName) <= kCustomNameMax)
        ? kCustomNameMax
        : null;
