import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

import '../providers/train_provider.dart';

/// True when one more template of the user's own may be made. A free user holds
/// [AppConstants.freeTemplateLimit]; at that number the PRO sheet opens and the
/// answer is false. Counted on the list Train shows. The coach has no such
/// check: its template tool is PRO's (`createCustomTemplate.ts`, tier "pro").
Future<bool> mayCreateTemplate(BuildContext context, WidgetRef ref) async {
  if (ref.read(templatesProvider).length < AppConstants.freeTemplateLimit) {
    return true;
  }
  var may = false;
  await ref.read(subscriptionServiceProvider).gateAndVerify(
        AppConstants.featureTemplatesPro,
        onPro: () => may = true,
        onFree: () {
          if (context.mounted) showPaywallSheet(context, feature: 'More Templates');
        },
      );
  return may;
}

/// The Template Builder for a new template, from any of its doors.
Future<void> openNewTemplate(BuildContext context, WidgetRef ref) async {
  if (!await mayCreateTemplate(context, ref)) return;
  if (context.mounted) context.go('/train/template-builder');
}
