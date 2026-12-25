part of 'screen.dart';

extension _ExportData on _ProfileScreenState {

  // ── #10 Export Data ─────────────────────────────────────────────

  Future<void> _exportData() async {
    final hive = HiveService.instance;
    final data = <String, dynamic>{
      'exported_at': DateTime.now().toIso8601String(),
      'profile': Map<String, dynamic>.from(hive.userBox.get('profile') as Map? ?? {}),
    };

    // Collect workout logs
    // Every Map value, the stored session changes included (OI-717).
    final workouts =
        data['workout_logs'] = exportedWorkoutRows(hive.workoutBox.values);

    // Collect nutrition logs. OI-348 Landing 1a-ii (§5): only meal rows
    // (`nlog_` keys); the box also holds sync bookkeeping maps (the skip
    // indexes, the slot ledger, cursor and meta), which are not user data.
    final nutrition = <Map<String, dynamic>>[];
    for (final key in hive.nutritionBox.keys) {
      if (key is! String || !key.startsWith('nlog_')) continue;
      final raw = hive.nutritionBox.get(key);
      if (raw is Map) nutrition.add(Map<String, dynamic>.from(raw));
    }
    data['nutrition_logs'] = nutrition;
    data['nutrition_logs_count'] = nutrition.length;

    // Collect health logs
    final health = <Map<String, dynamic>>[];
    for (final raw in hive.healthBox.values) {
      if (raw is Map) health.add(Map<String, dynamic>.from(raw));
    }
    data['health_logs'] = health;
    // Each count is of the rows exported, not of the box: a box also holds
    // bookkeeping keys (OI-493, OI-744).
    data.addAll({
      'workout_logs_count': workouts.length,
      'health_logs_count': health.length,
    });

    final jsonStr = const JsonEncoder.withIndent('  ').convert(data);
    // Write to a temp file to avoid OOM on large exports
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/avya_export_${DateTime.now().millisecondsSinceEpoch}.json');
    await file.writeAsString(jsonStr);
    await Share.shareXFiles([XFile(file.path)], subject: 'AVYA Fit Data Export');
  }
}
