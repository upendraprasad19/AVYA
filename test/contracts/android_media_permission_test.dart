/// Google Play's photo and video permissions policy refused 1.0.0+52 for
/// declaring `READ_MEDIA_IMAGES` (diagnose b3e8a5). Every photo door in the app
/// uses the system chooser (`image_picker`), which needs no media permission.
///
/// Presence-only for the manifests (no manifest merger runs here); the real
/// check is the merged release manifest and Play's pre-review check.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/read_screen_source.dart';

const _media = [
  'READ_MEDIA_IMAGES',
  'READ_MEDIA_VIDEO',
  'READ_MEDIA_VISUAL_USER_SELECTED',
];

String _stripXmlComments(String xml) =>
    xml.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

void main() {
  // Flavor and build-type manifests outrank `main`, so every one is read.
  final manifests = <String, String>{
    for (final dir in Directory('android/app/src').listSync().whereType<Directory>())
      if (File('${dir.path}/AndroidManifest.xml').existsSync())
        dir.path: _stripXmlComments(
          File('${dir.path}/AndroidManifest.xml').readAsStringSync(),
        ),
  };
  final main = manifests.entries
      .singleWhere((e) => e.key.replaceAll('\\', '/').endsWith('/main'))
      .value;

  test('no source manifest asks for photo or video access', () {
    for (final entry in manifests.entries) {
      final tags = RegExp(r'<uses-permission(-sdk-23)?\b[^>]*>')
          .allMatches(entry.value)
          .map((m) => m.group(0)!);
      for (final tag in tags) {
        // Either quote style is valid XML.
        if (!_media.any(
          (p) => RegExp('android\\.permission\\.$p["\']').hasMatch(tag),
        )) {
          continue;
        }
        expect(tag.contains('tools:node="remove"'), isTrue,
            reason: '${entry.key}: $tag would ship a media permission');
      }
    }
  });

  test('main strips the media permissions a library might add', () {
    expect(main, contains('xmlns:tools="http://schemas.android.com/tools"'));
    for (final p in _media) {
      expect(
        RegExp('<uses-permission android:name="android\\.permission\\.$p"'
                r'\s+tools:node="remove"\s*/>')
            .hasMatch(main),
        isTrue,
        reason: 'the removal line for $p is missing',
      );
    }
  });

  test('the camera permission stays', () {
    final camera = RegExp(
      r'<uses-permission\b[^>]*android\.permission\.CAMERA["\x27][^>]*>',
    );
    expect(camera.hasMatch(main), isTrue, reason: 'main must declare CAMERA');
    for (final entry in manifests.entries) {
      for (final tag in camera.allMatches(entry.value)) {
        expect(tag.group(0)!.contains('tools:node="remove"'), isFalse,
            reason: '${entry.key} strips the camera permission');
      }
    }
  });

  // Source check: pickImage needs a platform channel.
  test('cancelling the avatar or banner picker shows no message', () {
    final source = readSourceFileStripped(
      'lib/features/profile/providers/profile_provider.dart',
    );
    final blocks = RegExp(r'if \(picked == null\) \{(.*?)\n\s*\}', dotAll: true)
        .allMatches(source)
        .map((m) => m.group(1)!)
        .toList();
    expect(blocks, hasLength(2));
    for (final block in blocks) {
      expect(block, contains('return const UploadOutcome(UploadResult.cancelled);'));
    }
  });
}
