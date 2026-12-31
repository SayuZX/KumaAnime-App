import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Fits the clock and receipts into the last line without changing line breaks
/// or replacing the paragraph (its spans retain their gesture recognizers).
class ReplyContentLayout extends MultiChildRenderObjectWidget {
  ReplyContentLayout({
    super.key,
    required Widget body,
    required Widget metadata,
  }) : super(children: [body, metadata]);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReplyContent(Directionality.of(context));

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderReplyContent renderObject,
  ) {
    renderObject.textDirection = Directionality.of(context);
  }
}

class _ReplyParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderReplyContent extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ReplyParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ReplyParentData> {
  _RenderReplyContent(this._textDirection);

  static const _spacing = 8.0;
  static const _runSpacing = 2.0;
  TextDirection _textDirection;

  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  RenderBox get _body => firstChild!;
  RenderBox get _metadata => lastChild!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ReplyParentData) {
      child.parentData = _ReplyParentData();
    }
  }

  double _inlineWidth(double bodyWidth, double metadataWidth) =>
      bodyWidth + (metadataWidth > 0 ? _spacing + metadataWidth : 0);

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _body.getMinIntrinsicWidth(height),
    _metadata.getMinIntrinsicWidth(height),
  );

  @override
  double computeMaxIntrinsicWidth(double height) => _inlineWidth(
    _body.getMaxIntrinsicWidth(height),
    _metadata.getMaxIntrinsicWidth(height),
  );

  // A bidi line may contain several runs. Only the boxes that share vertical
  // space with the clock matter; a caret at the last code unit is not enough.
  double _lastLineExtent(
    Size body,
    Size metadata,
    RenderParagraph paragraph,
    TextPainter? dry,
  ) {
    var length = 0;
    paragraph.text.visitChildren((span) {
      if (span is TextSpan) length += span.text?.length ?? 0;
      return true;
    });
    final selection = TextSelection(baseOffset: 0, extentOffset: length);
    final boxes = dry == null
        ? paragraph.getBoxesForSelection(selection)
        : dry.getBoxesForSelection(selection);
    final top = body.height - metadata.height;
    var extent = 0.0;
    for (final box in boxes) {
      if (box.bottom <= top) continue;
      final end = _textDirection == TextDirection.ltr
          ? box.right
          : body.width - box.left;
      extent = math.max(extent, end);
    }
    return extent;
  }

  ({Size size, bool inline}) _fit(
    BoxConstraints constraints,
    Size body,
    Size metadata, [
    TextPainter? dry,
  ]) {
    var combined = _inlineWidth(body.width, metadata.width);
    final paragraph = _body;
    if (combined > constraints.maxWidth &&
        metadata.width + _spacing <= constraints.maxWidth &&
        metadata.height <= body.height &&
        paragraph is RenderParagraph &&
        paragraph.childCount == 0) {
      final extent = _lastLineExtent(body, metadata, paragraph, dry);
      combined = math.max(body.width, _inlineWidth(extent, metadata.width));
    }
    final inline =
        combined <= constraints.maxWidth && metadata.height <= body.height;
    final width = inline ? combined : math.max(body.width, metadata.width);
    final height = inline
        ? body.height
        : body.height + _runSpacing + metadata.height;
    return (size: constraints.constrain(Size(width, height)), inline: inline);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final loose = constraints.loosen();
    final metadata = _metadata.getDryLayout(loose);
    final paragraph = _body;
    if (paragraph is! RenderParagraph || paragraph.childCount != 0) {
      return _fit(constraints, paragraph.getDryLayout(loose), metadata).size;
    }
    // Short text needs no line boxes. Reuse the paragraph's own cached dry
    // metrics instead of creating a second painter for every sender header.
    final body = paragraph.getDryLayout(loose);
    if (_inlineWidth(body.width, metadata.width) <= constraints.maxWidth ||
        metadata.width + _spacing > constraints.maxWidth || metadata.height > body.height) {
      return _fit(constraints, body, metadata).size;
    }
    // Dry measurements cannot read the live paragraph's laid-out boxes.
    final painter = TextPainter(
      text: paragraph.text,
      textDirection: paragraph.textDirection,
      textAlign: paragraph.textAlign,
      textScaler: paragraph.textScaler,
      textWidthBasis: paragraph.textWidthBasis,
      textHeightBehavior: paragraph.textHeightBehavior,
      locale: paragraph.locale,
      strutStyle: paragraph.strutStyle,
      maxLines: paragraph.maxLines,
    )..layout(maxWidth: loose.maxWidth);
    try {
      return _fit(
        constraints,
        loose.constrain(painter.size),
        metadata,
        painter,
      ).size;
    } finally {
      painter.dispose();
    }
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      getDryLayout(BoxConstraints(maxWidth: width)).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  void performLayout() {
    final loose = constraints.loosen();
    _body.layout(loose, parentUsesSize: true);
    _metadata.layout(loose, parentUsesSize: true);
    final fit = _fit(constraints, _body.size, _metadata.size);
    size = fit.size;
    final rtl = _textDirection == TextDirection.rtl;
    (_body.parentData! as _ReplyParentData).offset = Offset(
      rtl ? size.width - _body.size.width : 0,
      0,
    );
    (_metadata.parentData! as _ReplyParentData).offset = Offset(
      rtl ? 0 : size.width - _metadata.size.width,
      fit.inline
          ? size.height - _metadata.size.height
          : _body.size.height + _runSpacing,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
