// OI-643 (founder web observation 2, 2026-12-07): the web favicon and app
// icons are made from assets/avya_icon.png, not the Flutter scaffold's own
// images. Presence only: a test cannot see what a picture shows, so it pins
// the size of each PNG and that no file has the scaffold default's byte
// length again (what `flutter create .` or a web re-scaffold would restore).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Width and height from a PNG's IHDR chunk.
({int width, int height}) pngSize(Uint8List bytes) {
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  for (var i = 0; i < signature.length; i++) {
    if (bytes[i] != signature[i]) throw const FormatException('not a PNG');
  }
  final data = ByteData.sublistView(bytes);
  return (width: data.getUint32(16), height: data.getUint32(20));
}

void main() {
  // path -> (edge in pixels, byte length of the Flutter scaffold default).
  const icons = <String, ({int edge, int scaffoldBytes})>{
    'web/favicon.png': (edge: 32, scaffoldBytes: 917),
    'web/icons/Icon-192.png': (edge: 192, scaffoldBytes: 5292),
    'web/icons/Icon-512.png': (edge: 512, scaffoldBytes: 8252),
    'web/icons/Icon-maskable-192.png': (edge: 192, scaffoldBytes: 5594),
    'web/icons/Icon-maskable-512.png': (edge: 512, scaffoldBytes: 20998),
  };

  for (final entry in icons.entries) {
    test('${entry.key} is the AVYA icon at ${entry.value.edge} px', () {
      final bytes = File(entry.key).readAsBytesSync();
      final size = pngSize(bytes);
      expect(size.width, entry.value.edge);
      expect(size.height, entry.value.edge);
      expect(bytes.length, isNot(entry.value.scaffoldBytes),
          reason: 'the Flutter scaffold default is back');
    });
  }

  test('index.html and the manifest name exactly these files', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('<link rel="icon" type="image/png" href="favicon.png">'));
    expect(html, contains('<link rel="apple-touch-icon" href="icons/Icon-192.png">'));
    final manifest = File('web/manifest.json').readAsStringSync();
    for (final path in icons.keys.where((p) => p.startsWith('web/icons/'))) {
      expect(manifest, contains('"src": "${path.substring(4)}"'));
    }
  });
}
