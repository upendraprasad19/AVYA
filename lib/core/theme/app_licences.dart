import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The licences of what the app brings with it, for Flutter's own licence page
/// (the Profile tab opens it). `main` registers them.
///
/// CC BY-SA 4.0 requires attribution to reach the RECIPIENT of the work. The
/// exercise plate artwork is adapted from workout-guide (Bryl Lim), itself
/// traced from Everkinetic. A repo-side ATTRIBUTION.md ships nothing to a
/// user. The OFL asks for its text beside the fonts.
Stream<LicenseEntry> appLicences() async* {
  yield LicenseEntryWithLineBreaks(
    const ['Exercise plate artwork'],
    await rootBundle
        .loadString('assets/exercise_plates/LICENSE-CC-BY-SA-4.0.txt'),
  );
  for (final (family, file) in const [
    ('DM Sans', 'DMSans'),
    ('Fraunces', 'Fraunces'),
    ('JetBrains Mono', 'JetBrainsMono'),
  ]) {
    yield LicenseEntryWithLineBreaks(
      ['$family (font)'],
      await rootBundle.loadString('assets/fonts/OFL-$file.txt'),
    );
  }
}
