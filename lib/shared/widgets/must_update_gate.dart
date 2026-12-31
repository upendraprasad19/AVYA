import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/copy/must_update_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/version_floor.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:url_launcher/url_launcher.dart';

/// Lies over the whole app, outside its navigator, when this build is too old
/// for our servers. A workout that is running is not cut off.
class MustUpdateGate extends ConsumerStatefulWidget {
  const MustUpdateGate({super.key, required this.child, this.floor});

  final Widget child;

  /// Tests pass their own.
  final VersionFloor? floor;

  @override
  ConsumerState<MustUpdateGate> createState() => _MustUpdateGateState();
}

class _MustUpdateGateState extends ConsumerState<MustUpdateGate>
    with WidgetsBindingObserver {
  late final VersionFloor _floor = widget.floor ?? VersionFloor.instance;
  bool _shown = false;
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    // Before the router below does: Back asks in this order, and otherwise it
    // would turn pages under the screen.
    WidgetsBinding.instance.addObserver(this);
    _floor
      ..addListener(_look)
      ..start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _floor
      ..removeListener(_look)
      ..stop();
    super.dispose();
  }

  void _look() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_floor.check());
  }

  @override
  Future<bool> didPopRoute() async {
    if (!_shown) return false;
    await SystemNavigator.pop();
    return true;
  }

  /// Never the one who creates the provider: made before the user's boxes are
  /// open, it would stay empty. A workout running in this process has made it.
  bool _workoutRuns() {
    if (!ref.exists(activeWorkoutProvider)) return false;
    return ref.watch(activeWorkoutProvider).hasInProgressSession &&
        !ref.read(activeWorkoutProvider.notifier).isPaused;
  }

  void _appeared(Duration _) {
    // The keyboard of a field below would stay up.
    FocusManager.instance.primaryFocus?.unfocus();
    if (_reported) return;
    _reported = true;
    unawaited(ErrorTelemetry.logEvent('version_floor_shown',
        message: 'own=${AppConstants.appVersion}'));
  }

  @override
  Widget build(BuildContext context) {
    final show = _floor.tooOld && !_workoutRuns();
    if (show && !_shown) {
      WidgetsBinding.instance.addPostFrameCallback(_appeared);
    }
    _shown = show;
    // The app is always the first child of the same tree, so it is not built
    // anew when the screen comes or goes.
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: show,
          child: ExcludeFocus(
            excluding: show,
            child: AbsorbPointer(absorbing: show, child: widget.child),
          ),
        ),
        if (show) const MustUpdateScreen(),
      ],
    );
  }
}

Future<bool> _open(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

class MustUpdateScreen extends StatefulWidget {
  const MustUpdateScreen({super.key, this.open = _open});

  final Future<bool> Function(Uri uri) open;

  @override
  State<MustUpdateScreen> createState() => _MustUpdateScreenState();
}

class _MustUpdateScreenState extends State<MustUpdateScreen> {
  bool _byHand = false;

  static final List<Uri> _pages = [
    Uri.parse(AppConstants.playListingUrl)
        .replace(scheme: 'market', host: 'details', path: ''),
    Uri.parse(AppConstants.playListingUrl),
  ];

  Future<void> _update() async {
    for (final page in _pages) {
      try {
        if (await widget.open(page)) return;
      } catch (_) {
        // Nothing on this phone opens it: the next one.
      }
    }
    if (mounted) setState(() => _byHand = true);
  }

  @override
  Widget build(BuildContext context) {
    final body = AppTypography.bodyL.copyWith(color: AppColors.textDim);
    return Material(
      color: AppColors.bg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AnchorGlyph(size: 44),
                  const SizedBox(height: 28),
                  Semantics(
                    header: true,
                    child: Text(MustUpdateCopy.title,
                        style: AppTypography.h2, textAlign: TextAlign.center),
                  ),
                  const SizedBox(height: 14),
                  Text(MustUpdateCopy.body,
                      style: body, textAlign: TextAlign.center),
                  const SizedBox(height: 14),
                  Text(MustUpdateCopy.safe,
                      style: body.copyWith(color: AppColors.textPrimary),
                      textAlign: TextAlign.center),
                  const SizedBox(height: 28),
                  WardButton(label: MustUpdateCopy.update, onPressed: _update),
                  if (_byHand) ...[
                    const SizedBox(height: 14),
                    Text(MustUpdateCopy.byHand,
                        style: body, textAlign: TextAlign.center),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
