import 'dart:typed_data';
import 'package:image/image.dart' as img;

import 'commands.dart';

class TscRaster {
  const TscRaster(this.widthBytes, this.height, this.bytes);
  final int widthBytes;
  final int height;
  final Uint8List bytes;
}

/// Threshold in 8-bit luminance space, irrespective of source color depth.
TscRaster rasterizeTsc(img.Image source, {required int threshold}) {
  requireRange(threshold, 0, 255, 'threshold');
  final rgb =
      source.format == img.Format.uint8 &&
          !source.hasPalette &&
          source.numChannels >= 3
      ? img.Image.from(source)
      : source.convert(
          format: img.Format.uint8,
          numChannels: source.hasAlpha ? 4 : 3,
          noAnimation: true,
        );
  final img.Image flattened;
  if (rgb.hasAlpha) {
    flattened = img.Image(width: rgb.width, height: rgb.height);
    img.fill(flattened, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(flattened, rgb);
  } else {
    flattened = rgb;
  }
  final grayscale = img.grayscale(flattened);
  final widthBytes = (grayscale.width + 7) ~/ 8;
  final bytes = Uint8List(widthBytes * grayscale.height);
  for (var y = 0; y < grayscale.height; y++) {
    for (var x = 0; x < grayscale.width; x++) {
      if (grayscale.getPixel(x, y).r <= threshold) {
        bytes[y * widthBytes + x ~/ 8] |= 0x80 >> (x % 8);
      }
    }
  }
  return TscRaster(widthBytes, grayscale.height, bytes);
}

/// Visualize the logical black pixels. The inverted wire polarity setting
/// compensates printer hardware and does not invert the intended preview.
img.Image previewTscRaster(img.Image source, {required int threshold}) {
  final raster = rasterizeTsc(source, threshold: threshold);
  final output = img.Image(width: source.width, height: source.height);
  for (var y = 0; y < source.height; y++) {
    for (var x = 0; x < source.width; x++) {
      final black =
          raster.bytes[y * raster.widthBytes + x ~/ 8] & (0x80 >> (x % 8)) != 0;
      final value = black ? 0 : 255;
      output.setPixelRgb(x, y, value, value, value);
    }
  }
  return output;
}
