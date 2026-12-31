// Weight photo timeline, slice 3c (docs/plans/weight-photo-report-rings.md,
// founder decision D16: "Photos OFF by default in exported or shared files").
//
// Today no file the app exports or shares contains a progress photo. This
// test keeps it so: every Dart file under lib/ that names a progress-photo
// symbol must be on the list below, and the exporters and sharers must name
// none. A new reader fails here with the rule in the message.
//
// PRESENCE ONLY (a source scan). What it cannot see: the JSON export dumps
// the health box and the profile map wholesale, so a future writer that put a
// photo id or path INSIDE a health row or the profile would be exported
// without naming any symbol. The photo list lives in its own user-box key,
// which the export does not read (pinned below).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_source_scan.dart';

/// Identifiers that start with a photo name, and the three stored names.
final _symbol = RegExp(
    r'''(?<![A-Za-z0-9_])(ProgressPhoto[A-Za-z0-9_]*|photoTimeline[A-Za-z0-9_]*|photoCheckIn[A-Za-z0-9_]*|weightTrendPhotosOf|progressPhoto[A-Za-z0-9_]*)|['"](progress_photo_index|progress_photos|progress-photos)['"]''');

const _rule = 'a new reader of progress photos: if it exports or shares, '
    'photos must be off unless the user turns them on (founder D16); then '
    'add the file to _readers with its reason';

/// Every lib file that may name a progress-photo symbol, with why.
const _readers = <String, String>{
  'lib/core/constants/app_constants.dart':
      'the feature-gate name (a string, no photo data)',
  'lib/core/copy/progress_photo_copy.dart':
      'copy lines only',
  'lib/core/router/app_router.dart':
      'the route to the Photos screen',
  'lib/core/services/day_rollover_service.dart':
      'rebuilds the check-in state at midnight',
  'lib/core/services/progress_photo_files/progress_photo_file_store.dart':
      'the on-device cache (app-private files)',
  'lib/core/services/progress_photo_files/progress_photo_file_sweep.dart':
      'removes cached files at sign-out',
  'lib/core/services/supabase_service.dart':
      'attaches the sign-out sweep',
  'lib/features/home/widgets/goal_reached_slot.dart':
      'the Home target-reached card (two in-app thumbnails, nothing shared)',
  'lib/features/home/widgets/home_weight_trend_card.dart':
      'Home graph rings; opens the viewer',
  'lib/features/home/widgets/weight_log_sheet.dart':
      'hosts the weekly photo check-in row',
  'lib/features/home/widgets/weight_photo_check_in_row.dart':
      'the weekly photo check-in row',
  'lib/features/profile/providers/goal_reached_provider.dart':
      'the target-reached state (weigh-ins only; a weigh-in helper by name)',
  'lib/features/profile/providers/photo_check_in_provider.dart':
      'check-in state (in-app)',
  'lib/features/profile/providers/photo_timeline_provider.dart':
      'the photo list (in-app)',
  'lib/features/profile/repositories/progress_photo_repository.dart':
      'the one repository (own bucket, own rows)',
  'lib/features/profile/screens/photo_then_vs_now_screen.dart':
      'then vs now (in-app, nothing shared)',
  'lib/features/profile/screens/photo_timeline_viewer.dart':
      'the photo viewer (in-app)',
  'lib/features/profile/screens/progress_photos_screen.dart':
      'the Photos screen (in-app)',
  'lib/features/profile/screens/user_photos_screen.dart':
      'the Photos hub (routes only)',
  'lib/features/profile/services/photo_check_in_flow.dart':
      'the add-photo flow',
  'lib/features/profile/services/photo_crop.dart':
      'the crop step after a pick (in-app; copy lines only)',
  'lib/features/profile/services/photo_then_vs_now.dart':
      'then vs now rules (pure)',
  'lib/features/profile/services/photo_timeline_graph.dart':
      'viewer graph rules (pure)',
  'lib/features/profile/services/photo_timeline_stats.dart':
      'viewer stats rules (pure)',
  'lib/features/profile/services/photo_timeline_view.dart':
      'viewer rules (pure)',
  'lib/features/profile/services/progress_photo_bytes.dart':
      'the bytes source (in-app)',
  'lib/features/profile/services/progress_photo_file_bytes.dart':
      'the bytes source over the device cache',
  'lib/features/profile/services/progress_photo_index.dart':
      'the local photo list (never pushed or restored)',
  'lib/features/profile/widgets/photo_timeline_graph_view.dart':
      'the viewer graph',
  // OI-793: the first and the latest photo in the review, on the screen only.
  'lib/features/profile/providers/progress_review_inputs_provider.dart':
      'the photo dates of the review (in-app)',
  'lib/features/profile/widgets/progress_review/review_sections_view.dart':
      'the review shows two photos (in-app)',
  'lib/shared/widgets/paywall_sheet.dart':
      'copy lines only',
};

/// Files that write data out of the app. None may name a photo symbol.
const _exporters = <String>[
  'lib/features/profile/screens/profile/export_data.dart',
  'lib/features/profile/services/user_data_export.dart',
  'lib/features/profile/services/share_user_data_export.dart',
  'lib/shared/utils/card_share_service.dart',
  'lib/shared/widgets/shareable_card.dart',
  'lib/shared/widgets/video_share_button.dart',
  'lib/features/nutrition/screens/diet_plan_screen.dart',
  'lib/features/nutrition/services/diet_plan_pdf.dart',
  'lib/features/ai_coach/services/ai_snapshot_builder.dart',
];

Set<String> _mentioning() {
  final out = <String>{};
  for (final f in Directory('lib').listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.dart')) continue;
    if (_symbol.hasMatch(stripDartComments(f.readAsStringSync()))) {
      out.add(f.path.replaceAll(r'\', '/'));
    }
  }
  return out;
}

void main() {
  final found = _mentioning();

  test('every reader of progress photos is listed', () {
    final unlisted = found.difference(_readers.keys.toSet()).toList()..sort();
    expect(unlisted, isEmpty, reason: '$_rule: $unlisted');
  });

  test('the list has no entry that names nothing any more', () {
    final stale = _readers.keys.toSet().difference(found).toList()..sort();
    expect(stale, isEmpty, reason: 'remove from _readers: $stale');
  });

  test('the exporters and sharers exist and name no photo symbol', () {
    for (final path in _exporters) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path moved: repoint it');
      expect(found.contains(path), isFalse, reason: '$path: $_rule');
      expect(_readers.containsKey(path), isFalse, reason: path);
    }
  });

  test('the JSON export reads no whole user box', () {
    for (final path in const [
      'lib/features/profile/screens/profile/export_data.dart',
      'lib/features/profile/services/user_data_export.dart',
    ]) {
      final src = stripDartComments(File(path).readAsStringSync());
      expect(src, contains('userBox'), reason: '$path moved: repoint it');
      expect(RegExp(r'userBox\s*\.\s*(values|toMap|keys)').hasMatch(src), isFalse,
          reason: 'the photo list is a user-box key: read keys by name');
    }
  });

  test('the matcher: what it must and must not hit', () {
    bool hit(String s) => _symbol.hasMatch(stripDartComments(s));
    expect(hit('ProgressPhotoIndex.read();'), isTrue);
    expect(hit('ref.watch(photoTimelineProvider);'), isTrue);
    expect(hit('ref.watch(photoCheckInProvider);'), isTrue);
    expect(hit('weightTrendPhotosOf(x);'), isTrue);
    expect(hit('progressPhotoBytesProvider(p)'), isTrue);
    expect(hit("from('progress_photos')"), isTrue);
    expect(hit('box.get("progress_photo_index")'), isTrue);
    expect(hit("storage.from('progress-photos')"), isTrue);
    // A comment is not a reader; nor is the feature constant or the entry type.
    expect(hit('// ProgressPhotoIndex.read();\nfinal x = 1;'), isFalse);
    expect(hit('AppConstants.featureProgressPhotos'), isFalse);
    expect(hit('PhotoTimelineEntry e;'), isFalse);
  });
}
