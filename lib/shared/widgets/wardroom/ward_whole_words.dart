import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A title in a narrow box whose words are never broken: "RECOVERY" stood as
/// "RECOVER" and "Y" on a phone 360 wide. When the longest word is wider than
/// the box the whole text shrinks until it fits, at most to half its size, and
/// not at all otherwise. It breaks between words as before.
///
/// For one [Text]. Works inside an IntrinsicHeight, where a LayoutBuilder
/// (`WardShrinkToBox`) may not stand.
class WardWholeWords extends SingleChildRenderObjectWidget {
  const WardWholeWords({super.key, required Text super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderWholeWords();
}

class _RenderWholeWords extends RenderProxyBox {
  /// The smallest width of a text is that of its longest word.
  double _scaleFor(double width) {
    final longest = child!.getMinIntrinsicWidth(double.infinity);
    if (longest <= width || longest <= 0 || width <= 0) return 1;
    return math.max(width / longest, 0.5);
  }

  /// A box of a fixed width stays one for the text, so that a centred title is
  /// centred in it.
  BoxConstraints _inner(BoxConstraints box, double scale) => scale == 1
      ? BoxConstraints(minWidth: box.minWidth, maxWidth: box.maxWidth)
      : BoxConstraints(maxWidth: box.maxWidth / scale);

  Size _sizeOf(BoxConstraints box, Size inner, double scale) => box
      .constrain(Size(math.min(inner.width * scale, box.maxWidth), inner.height * scale));

  double _scale = 1;

  @override
  void performLayout() {
    _scale = _scaleFor(constraints.maxWidth);
    child!.layout(_inner(constraints, _scale), parentUsesSize: true);
    size = _sizeOf(constraints, child!.size, _scale);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final scale = _scaleFor(constraints.maxWidth);
    return _sizeOf(constraints,
        child!.getDryLayout(_inner(constraints, scale)), scale);
  }

  @override
  double? computeDryBaseline(BoxConstraints constraints, TextBaseline baseline) {
    final scale = _scaleFor(constraints.maxWidth);
    final y = child!.getDryBaseline(_inner(constraints, scale), baseline);
    return y == null ? null : y * scale;
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final y = child!.getDistanceToActualBaseline(baseline);
    return y == null ? null : y * _scale;
  }

  double _heightAt(double width, double Function(double) ofChild) {
    final scale = _scaleFor(width);
    return ofChild(scale == 1 ? width : width / scale) * scale;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _heightAt(width, child!.getMinIntrinsicHeight);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _heightAt(width, child!.getMaxIntrinsicHeight);

  Matrix4 get _transform => Matrix4.diagonal3Values(_scale, _scale, 1);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_scale == 1) {
      layer = null;
      context.paintChild(child!, offset);
      return;
    }
    layer = context.pushTransform(
        needsCompositing, offset, _transform, super.paint,
        oldLayer: layer as TransformLayer?);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(_transform);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintTransform(
        transform: _transform,
        position: position,
        hitTest: (result, position) =>
            child!.hitTest(result, position: position),
      );
}
