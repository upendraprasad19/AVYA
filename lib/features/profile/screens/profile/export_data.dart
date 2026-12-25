part of 'screen.dart';

extension _ExportData on _ProfileScreenState {

  // ── #10 Export Data ─────────────────────────────────────────────

  Future<void> _exportData() async {
    final hive = HiveService.instance;
    final data = userDataExport(
      at: DateTime.now(),
      userBox: hive.userBox,
      workoutBox: hive.workoutBox,
      nutritionBox: hive.nutritionBox,
      healthBox: hive.healthBox,
    );

    final jsonStr = const JsonEncoder.withIndent('  ').convert(data);
    // Write to a temp file to avoid OOM on large exports
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/avya_export_${DateTime.now().millisecondsSinceEpoch}.json');
    await file.writeAsString(jsonStr);
    await Share.shareXFiles([XFile(file.path)], subject: 'AVYA Fit Data Export');
  }
}
