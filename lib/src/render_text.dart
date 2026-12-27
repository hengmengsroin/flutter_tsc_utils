import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

import 'commands.dart';
import 'rendered_text_options.dart';

/// Shared text geometry used by both the real raster and the preview layout.
class RenderedTscTextLayout {
  const RenderedTscTextLayout(
    this.width,
    this.height,
    this.pixelWidth,
    this.pixelHeight,
  );
  final int width;
  final int height;
  final int pixelWidth;
  final int pixelHeight;
}

TextPainter _layoutPainter(String value, TscRenderedTextOptions options) {
  if (value.isEmpty) {
    throw ArgumentError.value(value, 'value', 'Must not be empty');
  }
  requirePositive(options.pixelRatio, 'options.pixelRatio');
  requireNonNegative(options.padding, 'options.padding');
  requireRange(options.threshold, 0, 255, 'options.threshold');
  if (options.maxWidth != null &&
      (options.maxWidth!.isNaN || options.maxWidth! <= 0)) {
    throw ArgumentError.value(
      options.maxWidth,
      'options.maxWidth',
      'Must be positive',
    );
  }
  final painter = TextPainter(
    text: TextSpan(text: value, style: options.style),
    textAlign: options.textAlign,
    textDirection: options.textDirection,
  );
  try {
    painter.layout(maxWidth: options.maxWidth ?? double.infinity);
    return painter;
  } catch (_) {
    painter.dispose();
    rethrow;
  }
}

RenderedTscTextLayout _geometry(
  TextPainter painter,
  TscRenderedTextOptions options,
) {
  final padding = options.padding.ceil();
  final width = (painter.width.ceil() + padding * 2).clamp(1, 65535);
  final height = (painter.height.ceil() + padding * 2).clamp(1, 65535);
  final scaledWidth = width * options.pixelRatio;
  final scaledHeight = height * options.pixelRatio;
  if (!scaledWidth.isFinite || !scaledHeight.isFinite) {
    throw ArgumentError('Rendered text dimensions must be finite.');
  }
  final pixelWidth = scaledWidth.ceil();
  final pixelHeight = scaledHeight.ceil();
  // Bound native raster allocations: reject rather than silently crop.
  if (pixelWidth > 65535 ||
      pixelHeight > 65535 ||
      pixelWidth * pixelHeight > 16000000 ||
      painter.width.ceil() + padding * 2 > 65535 ||
      painter.height.ceil() + padding * 2 > 65535) {
    throw ArgumentError(
      'Rendered text exceeds the supported raster dimensions.',
    );
  }
  return RenderedTscTextLayout(width, height, pixelWidth, pixelHeight);
}

RenderedTscTextLayout measureTscRenderedText(
  String value,
  TscRenderedTextOptions options,
) {
  final painter = _layoutPainter(value, options);
  try {
    return _geometry(painter, options);
  } finally {
    painter.dispose();
  }
}

Future<img.Image> renderTscText(
  String value, {
  required TscRenderedTextOptions options,
}) async {
  final painter = _layoutPainter(value, options);
  try {
    final layout = _geometry(painter, options);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(options.pixelRatio);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, layout.width.toDouble(), layout.height.toDouble()),
      Paint()..color = options.backgroundColor,
    );
    painter.paint(canvas, Offset(options.padding, options.padding));
    final picture = recorder.endRecording();
    try {
      final rendered = await picture.toImage(
        layout.pixelWidth,
        layout.pixelHeight,
      );
      try {
        final byteData = await rendered.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        if (byteData == null) {
          throw StateError('Failed to convert rendered text to bytes.');
        }
        return img.Image.fromBytes(
          width: rendered.width,
          height: rendered.height,
          bytes: byteData.buffer,
          bytesOffset: byteData.offsetInBytes,
          numChannels: 4,
          order: img.ChannelOrder.rgba,
        );
      } finally {
        rendered.dispose();
      }
    } finally {
      picture.dispose();
    }
  } finally {
    painter.dispose();
  }
}
