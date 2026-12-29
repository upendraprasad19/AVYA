import 'dart:async';

import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';

import '../user_repository.dart';
import 'finisher_safety.dart';

/// Unit 3C (OI-396, d78): the ONE I/O reader of the finisher display rule's input. Every screen and service that
/// shows or prices a stored finisher (both Train constructors, Home, the locked-week preview, `shortenDay`) calls
/// [read] ONCE per build and passes the result to `FinisherSafety.shownOfRow`; none reads the profile
/// for this itself. Kept apart from the pure `finisher_safety.dart` so the predicate tests need no Hive.
class FinisherShowContextReader {
  const FinisherShowContextReader._();

  /// The profile's injuries. Total: a read failure (no user session, a corrupt box) or NO profile (a
  /// device before its restore lands; B-pass seat A F1) reads as every injury, the safe side (only the bike finisher
  /// and the warm-up moves that load nothing can show). Generation does not use this.
  static FinisherShowContext read() {
    try {
      final profile = UserRepository.instance.getProfile();
      return FinisherShowContext(
          profile == null ? InjuryVocab.canonicalTokens : FinisherSafety.injuriesOf(profile['injuries']));
    } catch (e, st) {
      // Once per process: this runs on every build, and a persistent failure must not flood telemetry.
      if (!_failureReported) {
        _failureReported = true;
        unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'finisher_show_context_read_failed'));
      }
      return const FinisherShowContext(InjuryVocab.canonicalTokens);
    }
  }

  /// [read], or null where it falls back to every injury: no profile yet, or
  /// one that cannot be read. For a caller that would rather say nothing.
  static FinisherShowContext? tryRead() {
    try {
      final profile = UserRepository.instance.getProfile();
      return profile == null
          ? null
          : FinisherShowContext(FinisherSafety.injuriesOf(profile['injuries']));
    } catch (_) {
      return null;
    }
  }

  static bool _failureReported = false;
}
