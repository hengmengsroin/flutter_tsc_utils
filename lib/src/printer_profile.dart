import 'dart:convert';

import 'package:portakal_core/portakal_core.dart' as pk;

import 'commands.dart';
import 'declarative_generator.dart';
import 'enums.dart';
import 'generator.dart';

/// Explicit, caller-calibrated printer geometry and label settings.
///
/// This is not a device capability probe. Applying a profile does not connect
/// to hardware or transmit commands. Defaults suit common printers, but the
/// owner should verify media, pitch, speed, density and polarity per device.
class TscPrinterProfile {
  TscPrinterProfile({
    required this.name,
    required this.widthMm,
    required this.heightMm,
    this.dpi = 203,
    double? dotsPerMillimeter,
    int? printheadWidthDots,
    this.media = TscMedia.gap,
    this.gapMm = 2,
    this.gapOffsetMm = 0,
    this.speed = 4,
    this.density = TscPrintDensity.d8,
    this.bitmapInverted = false,
  }) : dotsPerMillimeter = dotsPerMillimeter ?? _nominalPitch(dpi),
       printheadWidthDots =
           printheadWidthDots ??
           _dotDimension(
             widthMm,
             dotsPerMillimeter ?? _nominalPitch(dpi),
             'widthMm',
           ) {
    if (name.trim().isEmpty) throw ArgumentError.value(name, 'name');
    requireRange(dpi, 1, 9600, 'dpi');
    requirePositive(this.dotsPerMillimeter, 'dotsPerMillimeter');
    if (this.dotsPerMillimeter > 400) {
      throw ArgumentError('Head pitch exceeds preview limits');
    }
    _dotDimension(widthMm, this.dotsPerMillimeter, 'widthMm');
    _dotDimension(heightMm, this.dotsPerMillimeter, 'heightMm');
    requireRange(this.printheadWidthDots, 1, 65535, 'printheadWidthDots');
    requireNonNegative(gapMm, 'gapMm');
    requireNonNegative(gapOffsetMm, 'gapOffsetMm');
    requirePositive(speed, 'speed');
    if (media == TscMedia.continuous && (gapMm != 0 || gapOffsetMm != 0)) {
      throw ArgumentError('Continuous media requires zero gap and offset.');
    }
  }

  factory TscPrinterProfile.standard203({
    required double widthMm,
    required double heightMm,
    TscMedia media = TscMedia.gap,
    bool bitmapInverted = false,
  }) => TscPrinterProfile(
    name: '203 DPI (8 dots/mm)',
    widthMm: widthMm,
    heightMm: heightMm,
    media: media,
    gapMm: media == TscMedia.continuous ? 0 : 2,
    bitmapInverted: bitmapInverted,
  );

  factory TscPrinterProfile.standard300({
    required double widthMm,
    required double heightMm,
    TscMedia media = TscMedia.gap,
    bool bitmapInverted = false,
  }) => TscPrinterProfile(
    name: '300 DPI (12 dots/mm)',
    widthMm: widthMm,
    heightMm: heightMm,
    dpi: 300,
    dotsPerMillimeter: 12,
    media: media,
    gapMm: media == TscMedia.continuous ? 0 : 2,
    bitmapInverted: bitmapInverted,
  );

  final String name;
  final double widthMm;
  final double heightMm;
  final int dpi;

  /// Exact calibrated head pitch when supplied; nominal 203/300 defaults to 8/12 dots/mm.
  final double dotsPerMillimeter;
  final int printheadWidthDots;
  final TscMedia media;
  final double gapMm;
  final double gapOffsetMm;
  final double speed;
  final TscPrintDensity density;
  final bool bitmapInverted;

  int get widthDots => _dotDimension(widthMm, dotsPerMillimeter, 'widthMm');
  int get heightDots => _dotDimension(heightMm, dotsPerMillimeter, 'heightMm');

  int mmToDots(num mm) {
    requireNonNegative(mm, 'mm');
    final result = mm * dotsPerMillimeter;
    if (!result.isFinite || result > 65535) throw ArgumentError.value(mm, 'mm');
    return result.round();
  }

  /// Build identical settings for fluent and declarative jobs. Cutter and
  /// persistent device settings remain opt-in at the call site.
  TscLabelConfiguration configuration({int copies = 1, int sets = 1}) =>
      TscLabelConfiguration(
        printWidth: widthMm,
        labelLength: heightMm,
        unit: TscUnit.mm,
        dotsPerMillimeter: dotsPerMillimeter,
        bitmapInverted: bitmapInverted,
        media: media,
        gap: gapMm,
        gapOffset: gapOffsetMm,
        speed: speed,
        printDensity: density,
        copies: copies,
        sets: sets,
      );

  /// Start a new local command buffer; no automatic PRINT or transmission.
  TscGenerator generator({Encoding codec = latin1}) {
    final builder = TscGenerator(codec: codec, bitmapInverted: bitmapInverted);
    configuration().apply(builder);
    return builder;
  }

  /// Adapter for the shared Portakal interpreter; no hardware is contacted.
  pk.PrinterProfile toPortakalProfile() => pk.PrinterProfile(
    name: name,
    vendor: 'User calibrated',
    language: 'tsc',
    paperWidth: widthMm.round().clamp(1, 65535),
    dotsPerLine: printheadWidthDots,
    dpi: dpi,
    dotsPerMm: dotsPerMillimeter,
    paperHeightMm: media == TscMedia.continuous ? null : heightMm,
    tsplBitmapInverted: bitmapInverted,
    features: const pk.PrinterFeatures(),
  );

  static double _nominalPitch(int dpi) => switch (dpi) {
    203 => 8,
    300 => 12,
    _ => dpi / 25.4,
  };

  static int _dotDimension(num mm, num pitch, String field) {
    requirePositive(mm, field);
    requirePositive(pitch, 'dotsPerMillimeter');
    final result = mm * pitch;
    if (!result.isFinite || result < .5 || result > 65535) {
      throw ArgumentError.value(mm, field, 'Outside supported dot dimensions');
    }
    return result.round();
  }
}
