import 'package:flutter/painting.dart';

import 'enums.dart';

class TscRenderedTextOptions {
  const TscRenderedTextOptions({
    required this.style,
    this.maxWidth,
    this.textAlign = TextAlign.left,
    this.textDirection = TextDirection.ltr,
    this.padding = 0,
    this.pixelRatio = 3,
    this.threshold = 180,
    this.mode = TscBitmapMode.overwrite,
    this.invert = false,
    this.backgroundColor = const Color(0xFFFFFFFF),
  });

  final TextStyle style;
  final double? maxWidth;
  final TextAlign textAlign;
  final TextDirection textDirection;
  final double padding;
  final double pixelRatio;
  final int threshold;
  final TscBitmapMode mode;

  /// Complements raster payload bytes for printers with reversed polarity.
  final bool invert;
  final Color backgroundColor;
}
