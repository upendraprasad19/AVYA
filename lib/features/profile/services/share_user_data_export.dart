import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';

/// Hands the user their own data as one JSON file, and says so when it could
/// not: in a browser there is no folder for a temporary file, so the tap did
/// nothing at all.
/// [web], [share] and [folder] are test seams.
Future<void> shareUserDataExport(
  BuildContext context, {
  required Map<String, dynamic> Function() data,
  required DateTime at,
  bool web = kIsWeb,
  Future<void> Function(XFile file) share = _share,
  Future<Directory> Function() folder = getTemporaryDirectory,
}) async {
  try {
    final json = const JsonEncoder.withIndent('  ').convert(data());
    final name = 'avya_export_${at.millisecondsSinceEpoch}.json';
    if (web) {
      // Shared, or downloaded where the browser cannot share a file.
      await share(XFile.fromData(utf8.encode(json),
          name: name, mimeType: 'application/json'));
      return;
    }
    // Write to a temp file to avoid OOM on large exports
    final dir = await folder();
    final file = File('${dir.path}/$name');
    await file.writeAsString(json);
    await share(XFile(file.path));
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'export_data'));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        'Could not export your data. Please try again.',
        style: AppTypography.bodySm.copyWith(color: AppColors.textPrimary),
      ),
      backgroundColor: AppColors.bad,
    ));
  }
}

Future<void> _share(XFile file) async {
  await Share.shareXFiles([file], subject: 'AVYA Fit Data Export');
}
