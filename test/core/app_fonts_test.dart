// OI-773: the three families are files of the app. They came from Google at run
// time: a first start without a network showed the system's font, and each style
// had a family of one weight, so a bold set with copyWith was a smeared regular.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:yaml/yaml.dart';

typedef _Face = ({String asset, int weight, bool italic});

Map<String, List<_Face>> _declared() {
  final doc = loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;
  final fonts = ((doc['flutter'] as YamlMap)['fonts'] as YamlList).cast<YamlMap>();
  return {
    for (final f in fonts)
      f['family'] as String: [
        for (final e in (f['fonts'] as YamlList).cast<YamlMap>())
          (
            asset: e['asset'] as String,
            weight: e['weight'] as int,
            italic: e['style'] == 'italic',
          ),
      ],
  };
}

/// What the file says about itself: `usWeightClass` and the italic bit of its
/// `OS/2` table.
({int weight, bool italic}) _selfDescription(File file) {
  final d = ByteData.sublistView(file.readAsBytesSync());
  for (var i = 0; i < d.getUint16(4); i++) {
    final at = 12 + 16 * i;
    if (String.fromCharCodes([for (var k = 0; k < 4; k++) d.getUint8(at + k)]) != 'OS/2') continue;
    final os2 = d.getUint32(at + 8);
    return (weight: d.getUint16(os2 + 4), italic: d.getUint16(os2 + 62) & 1 == 1);
  }
  throw StateError('${file.path}: no OS/2 table');
}

void main() {
  final declared = _declared();
  const families = [
    AppTypography.dmSans,
    AppTypography.fraunces,
    AppTypography.jetBrainsMono,
  ];

  test('each family has a file for each weight the app writes', () {
    expect(declared.keys.toSet(), families.toSet());
    final used = <int>{};
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      for (final m in RegExp(r'FontWeight\.(?:w(\d{3})|(normal|bold))')
          .allMatches(f.readAsStringSync())) {
        used.add(m[1] != null ? int.parse(m[1]!) : (m[2] == 'bold' ? 700 : 400));
      }
    }
    expect(used, {400, 500, 600, 700, 800, 900});
    for (final family in families) {
      final upright = {
        for (final f in declared[family]!)
          if (!f.italic) f.weight,
      };
      // JetBrains Mono is not drawn heavier than 800.
      expect(upright,
          family == AppTypography.jetBrainsMono ? ({...used}..remove(900)) : used,
          reason: family);
    }
  });

  test('each file is what the list says it is', () {
    for (final entry in declared.entries) {
      for (final face in entry.value) {
        final self = _selfDescription(File(face.asset));
        expect(self, (weight: face.weight, italic: face.italic), reason: face.asset);
      }
    }
  });

  test('no file lies there undeclared, and each family brings its licence', () {
    final names = {
      for (final f in Directory('assets/fonts').listSync()) f.path.replaceAll('\\', '/'),
    };
    final licences = {
      for (final n in const ['DMSans', 'Fraunces', 'JetBrainsMono']) 'assets/fonts/OFL-$n.txt',
    };
    expect(names, {
      for (final faces in declared.values)
        for (final f in faces) f.asset,
      ...licences,
    });
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains(r"'assets/fonts/OFL-$file.txt'"));
    // The loop there names the family as the licence page shows it, and the file.
    for (final row in const ["('DM Sans', 'DMSans')", "('Fraunces', 'Fraunces')", "('JetBrains Mono', 'JetBrainsMono')"]) {
      expect(main, contains(row));
    }
    for (final l in licences) {
      expect(File(l).readAsStringSync(), contains('SIL OPEN FONT LICENSE'));
      expect(pubspec, contains('- $l'), reason: 'an asset, or the licence page is empty');
    }
  });

  testWidgets('a weight set with copyWith is the real one', (tester) async {
    await tester.runAsync(() async {
      for (final entry in declared.entries) {
        final loader = FontLoader(entry.key);
        for (final face in entry.value) {
          loader.addFont(File(face.asset).readAsBytes().then(ByteData.sublistView));
        }
        await loader.load();
      }
    });
    double width(TextStyle style) {
      final p = TextPainter(
        text: TextSpan(text: 'Hold the line, recruit', style: style.copyWith(fontSize: 40)),
        textDirection: TextDirection.ltr,
      )..layout();
      return p.width;
    }

    for (final style in [AppTypography.body, AppTypography.h3]) {
      final regular = width(style.copyWith(fontWeight: FontWeight.w400));
      final bold = width(style.copyWith(fontWeight: FontWeight.w700));
      final heavy = width(style.copyWith(fontWeight: FontWeight.w900));
      expect(bold, greaterThan(regular * 1.01), reason: style.fontFamily);
      expect(heavy, greaterThan(bold * 1.01), reason: style.fontFamily);
    }
    // One width for every letter, in every weight.
    expect(width(AppTypography.mono.copyWith(fontWeight: FontWeight.w800)),
        width(AppTypography.mono.copyWith(fontWeight: FontWeight.w400)));
  });
}
