part of 'screen.dart';

extension _ExportData on _ProfileScreenState {

  // ── #10 Export Data ─────────────────────────────────────────────

  Future<void> _exportData() {
    final hive = HiveService.instance;
    final at = DateTime.now();
    return shareUserDataExport(
      context,
      at: at,
      data: () => userDataExport(
        at: at,
        userBox: hive.userBox,
        workoutBox: hive.workoutBox,
        nutritionBox: hive.nutritionBox,
        healthBox: hive.healthBox,
      ),
    );
  }
}
