// AS2b1 (OI-299): one entry of the Captain's Log as text. Pure.

import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';

import 'captains_log.dart';

/// [chip] is null for an entry that could not be read.
typedef CaptainsLogText = ({
  String title,
  List<String> lines,
  String? detail,
  String? chip,
});

CaptainsLogText captainsLogTextOf(CaptainsLogEntry entry) {
  final title = switch (entry.kind) {
    CaptainsLogKind.trainingDays => CaptainsLogCopy.trainingTitle,
    CaptainsLogKind.loggingDays => CaptainsLogCopy.loggingTitle,
    CaptainsLogKind.proteinMeal => CaptainsLogCopy.proteinTitle,
    CaptainsLogKind.favouriteFoods => CaptainsLogCopy.foodsTitle,
  };
  final (List<String> lines, String? detail) = switch (entry.state) {
    CaptainsLogState.failed => ([CaptainsLogCopy.failed], null),
    CaptainsLogState.needsMore => ([_needsMore(entry)], null),
    CaptainsLogState.noPattern => ([_noPattern(entry)], null),
    CaptainsLogState.known => _known(entry.reading!),
  };
  return (title: title, lines: lines, detail: detail, chip: _chip(entry));
}

String? _chip(CaptainsLogEntry entry) => switch (entry.state) {
      CaptainsLogState.failed => null,
      CaptainsLogState.needsMore => CaptainsLogCopy.chipNeedsMore,
      _ => entry.confidence == FactConfidence.high
          ? CaptainsLogCopy.chipStrong
          : CaptainsLogCopy.chipGood,
    };

String _needsMore(CaptainsLogEntry entry) => switch (entry.kind) {
      CaptainsLogKind.trainingDays => entry.idle
          ? CaptainsLogCopy.trainingIdle
          : CaptainsLogCopy.trainingNeedsMore,
      CaptainsLogKind.loggingDays => CaptainsLogCopy.loggingNeedsMore,
      CaptainsLogKind.proteinMeal => CaptainsLogCopy.proteinNeedsMore,
      CaptainsLogKind.favouriteFoods => CaptainsLogCopy.foodsNeedsMore,
    };

String _noPattern(CaptainsLogEntry entry) => switch (entry.reading) {
      LoggingDaysReading(:final windowDays) =>
        CaptainsLogCopy.loggingNone(windowDays),
      _ => entry.kind == CaptainsLogKind.trainingDays
          ? CaptainsLogCopy.trainingNoPattern
          : CaptainsLogCopy.foodsNoPattern,
    };

(List<String>, String?) _known(CaptainsLogReading reading) => switch (reading) {
      TrainingDaysReading(:final weekdays, :final hour) => (
          [CaptainsLogCopy.trainingDays(weekdays)],
          hour == null ? null : CaptainsLogCopy.trainingHour(hour),
        ),
      LoggingDaysReading(:final goodDays, :final windowDays) => (
          [CaptainsLogCopy.loggingDays(goodDays, windowDays)],
          CaptainsLogCopy.loggingDetail,
        ),
      ProteinMealReading(:final sentence) => (
          [sentence ?? CaptainsLogCopy.proteinNoneShort],
          CaptainsLogCopy.proteinDetail,
        ),
      FavouriteFoodsReading(:final meals, :final windowDays) => (
          [for (final m in meals) CaptainsLogCopy.foodsMeal(m.slot, m.foods)],
          CaptainsLogCopy.foodsDetail(windowDays),
        ),
    };
