import 'package:flutter/material.dart';

/// A rounded box with a hairline all round and a thicker rail in another colour
/// down its left side: the at-risk, expiry and error banners, an important
/// notification.
///
/// The rail is a child, not a border side: Flutter paints a border with a corner
/// radius only when all its sides have one colour, and reports an error on every
/// paint of a debug build otherwise (OI-720). The content stands where a left
/// border of [railWidth] would put it. A rail covers at least the 1 px line.
class WardRailBox extends StatelessWidget {
  const WardRailBox({
    super.key,
    required this.color,
    required this.lineColor,
    required this.railColor,
    required this.radius,
    this.railWidth = 3,
    this.padding = EdgeInsets.zero,
    required this.child,
  }) : assert(railWidth >= 1);

  final Color color;
  final Color lineColor;
  final Color railColor;
  final double radius;
  final double railWidth;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: corners,
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none, // the ClipRRect clips
        children: [
          Container(
            // The hairline takes 1 px on each side; the rail the rest.
            padding: padding + EdgeInsets.only(left: railWidth - 1),
            decoration: BoxDecoration(
              color: color,
              border: Border.all(color: lineColor),
              borderRadius: corners,
            ),
            child: child,
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: railWidth,
            child: ColoredBox(color: railColor),
          ),
        ],
      ),
    );
  }
}
