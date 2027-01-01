import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';

/// The night sea behind the coach chat (founder 2027-01-01), drawn for this
/// app. It stands still while the messages move over it. When the thread is
/// longer than the room ([soft]) a dark, blurred copy takes its place, so the
/// words stay easy to read.
///
/// As high as the WINDOW, not as the room left: the keyboard never moves it.
class CoachBackdrop extends StatelessWidget {
  const CoachBackdrop({super.key, required this.soft});

  final bool soft;

  static const String picture = 'assets/coach/night_sea.webp';
  static const String softPicture = 'assets/coach/night_sea_soft.webp';

  /// Width to height of the picture.
  static const double ratio = 1080 / 2100;

  /// The dark over the whole window: behind the header, and from the middle
  /// down to solid ground under the text box.
  static final LinearGradient veil = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: const [0, 0.11, 0.2, 0.42, 0.66, 0.9],
    colors: [
      // The header's own words stand on the first two.
      for (final dark in const [0.7, 0.6, 0.1, 0.1, 0.6, 1.0])
        AppColors.bg.withValues(alpha: dark),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final pixels = // In steps, so a window being resized does not decode each width.
              (box.maxWidth * MediaQuery.devicePixelRatioOf(context) / 64)
                  .ceil() *
              64;
          Widget image(String asset, {int? cacheWidth}) => Image.asset(
            asset,
            width: box.maxWidth,
            height: box.maxWidth / ratio,
            fit: BoxFit.fill,
            cacheWidth: cacheWidth,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            // A picture that does not load leaves the plain dark ground.
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          );
          return ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              minHeight: height,
              maxHeight: height,
              child: RepaintBoundary(
                child: DecoratedBox(
                  decoration: const BoxDecoration(color: AppColors.bg),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Align(
                        alignment: Alignment.topCenter,
                        child: OverflowBox(
                          alignment: Alignment.topCenter,
                          maxHeight: double.infinity,
                          child: Stack(
                            children: [
                              AnimatedOpacity(
                                opacity: soft ? 0 : 1,
                                duration: const Duration(milliseconds: 400),
                                child: image(
                                  picture,
                                  cacheWidth: pixels.clamp(1, 1080),
                                ),
                              ),
                              AnimatedOpacity(
                                opacity: soft ? 1 : 0,
                                duration: const Duration(milliseconds: 400),
                                child: image(softPicture),
                              ),
                              // The picture's own end, for a tall phone.
                              Positioned.fill(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      stops: const [0.7, 1],
                                      colors: [
                                        AppColors.bg.withValues(alpha: 0),
                                        AppColors.bg,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      DecoratedBox(decoration: BoxDecoration(gradient: veil)),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Dark ground under something small that stands on the picture.
class CoachGround extends StatelessWidget {
  const CoachGround({super.key, required this.radius, required this.child});

  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.bg.withValues(alpha: 0.8),
      borderRadius: BorderRadius.circular(radius),
    ),
    child: child,
  );
}
