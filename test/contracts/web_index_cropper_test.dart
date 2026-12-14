// The web app loads Cropper.js, which image_cropper_for_web needs (plan
// docs/plans/photo-crop.md, PR 2a; diagnose
// docs/diagnoses/2026-12-14-web-crop-settings-abbc2d.md). PRESENCE: the
// vendored files exist and are linked same-origin by web/index.html with a
// plain synchronous script BEFORE the async Flutter bootstrap; no CDN copy.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final html = File('web/index.html').readAsStringSync();

  test('the vendored Cropper.js files exist and are the MIT 1.6.2 build', () {
    final js = File('web/vendor/cropperjs/cropper.min.js');
    final css = File('web/vendor/cropperjs/cropper.min.css');
    final license = File('web/vendor/cropperjs/LICENSE');
    expect(js.lengthSync(), greaterThan(10000));
    expect(css.lengthSync(), greaterThan(1000));
    expect(js.readAsStringSync(), contains('Cropper.js v1.6.2'));
    expect(license.readAsStringSync(), contains('MIT License'));
  });

  test('index.html links the script synchronously and the style', () {
    final tag = RegExp(r'<script[^>]*src="vendor/cropperjs/cropper\.min\.js"[^>]*>')
        .firstMatch(html);
    expect(tag, isNotNull);
    expect(tag!.group(0), isNot(contains('defer')));
    expect(tag.group(0), isNot(contains('async')));
    expect(html, contains('href="vendor/cropperjs/cropper.min.css"'));
    expect(tag.start, lessThan(html.indexOf('flutter_bootstrap.js')),
        reason: 'the script must be in place before the app starts');
  });

  test('no CDN copy of the cropper', () {
    expect(RegExp(r'https?://[^"]*cropper', caseSensitive: false)
        .hasMatch(html), isFalse);
  });
}
