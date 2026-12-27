import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect, Offset;

import 'package:portakal_core/portakal_core.dart' as pk;

import 'command_preview.dart';
import 'printer_profile.dart';

enum TscPreflightSeverity { info, warning, error }

class TscPreflightIssue {
  const TscPreflightIssue(
    this.code,
    this.message,
    this.severity, {
    this.command,
    this.offset,
  });
  final String code;
  final String message;
  final TscPreflightSeverity severity;
  final String? command;
  final int? offset;
}

/// Immutable inspection result for the exact supplied print bytes.
/// Inspection is local software simulation and never sends data to a printer.
class TscVirtualPrint {
  TscVirtualPrint._(
    this.bytes,
    this.profile,
    this.scene,
    List<TscPreflightIssue> issues,
    this.estimatedTransmissionSeconds,
  ) : issues = List.unmodifiable(issues);
  final Uint8List bytes;
  final TscPrinterProfile profile;
  final pk.PreviewScene? scene;
  final List<TscPreflightIssue> issues;
  final double? estimatedTransmissionSeconds;
  int get byteLength => bytes.length;
  bool get hasErrors =>
      issues.any((i) => i.severity == TscPreflightSeverity.error);
  bool get hasWarnings =>
      issues.any((i) => i.severity == TscPreflightSeverity.warning);
  bool get canExport => scene != null && !hasErrors;
}

/// Shared Portakal parser and standards-based symbol renderer, with a small
/// adapter for the TSPL geometry/anchors used by this package. Unsupported
/// state changes fail closed; firmware-resident fonts are explicitly approximate.
class TscVirtualPrinter {
  static const maxJobBytes = 16 * 1024 * 1024;
  static const maxCanvasPixels = 16 * 1000 * 1000;

  static TscVirtualPrint inspect(
    Uint8List input, {
    required TscPrinterProfile profile,
    double? assumedBytesPerSecond,
  }) {
    if (assumedBytesPerSecond != null &&
        (!assumedBytesPerSecond.isFinite || assumedBytesPerSecond <= 0)) {
      throw ArgumentError.value(assumedBytesPerSecond, 'assumedBytesPerSecond');
    }
    final bytes = Uint8List.fromList(input).asUnmodifiableView();
    final issues = <TscPreflightIssue>[];
    TscVirtualPrint result(pk.PreviewScene? scene) => TscVirtualPrint._(
      bytes,
      profile,
      scene,
      issues,
      assumedBytesPerSecond == null
          ? null
          : bytes.length / assumedBytesPerSecond,
    );
    void issue(
      String code,
      String message,
      TscPreflightSeverity severity, {
      String? command,
      int? offset,
    }) => issues.add(
      TscPreflightIssue(
        code,
        message,
        severity,
        command: command,
        offset: offset,
      ),
    );

    if (bytes.isEmpty || bytes.length > maxJobBytes) {
      issue(
        'invalid_job_size',
        'Empty or oversized TSPL job.',
        TscPreflightSeverity.error,
      );
      return result(null);
    }

    // The published Portakal TSPL binary parser frames BITMAP, not DOWNLOAD
    // binary data or BASIC execution. Reuse our length-aware diagnostic view
    // to refuse those commands BEFORE interpreting any payload as commands.
    final firstLf = bytes.indexOf(10);
    if (firstLf < 0) {
      issue(
        'invalid_framing',
        'Missing LF-terminated SIZE header.',
        TscPreflightSeverity.error,
      );
      return result(null);
    }
    final delimiter = firstLf > 0 && bytes[firstLf - 1] == 13 ? '\r\n' : '\n';
    final diagnosticText = formatTscCommandPreview(
      bytes,
      codec: latin1,
      newLine: delimiter,
    );
    final lines = diagnosticText.split('\n');
    final executable = RegExp(
      r'^\s*(DOWNLOAD|RUN|EOP|MOVE|KILL|OPEN|CLOSE|FOR|NEXT|IF|GOTO)(?:\s|$)',
      caseSensitive: false,
    );
    if (lines.any(executable.hasMatch) ||
        lines.any(
          (l) =>
              l.startsWith('<truncated binary') ||
              l.startsWith('<binary command missing') ||
              l.startsWith('<preview truncated>'),
        )) {
      issue(
        'unsupported_stream',
        'Executable/storage commands, truncated framing or non-canonical stream cannot be safely simulated.',
        TscPreflightSeverity.error,
      );
      return result(null);
    }

    for (final line in lines) {
      if (!_validCanonicalVisualLine(line)) {
        issue(
          'invalid_command',
          'Malformed command fields or escaped/native symbol text cannot be safely interpreted.',
          TscPreflightSeverity.error,
          command: line.trim().split(RegExp(r'\s+')).firstOrNull,
        );
        return result(null);
      }
    }

    try {
      final parsed = pk.parseTSPLFromBytes(bytes);
      if (parsed.unrecoverableFramingError) {
        for (final warning in parsed.warnings) {
          issue('invalid_framing', warning, TscPreflightSeverity.error);
        }
        return result(null);
      }
      final commands = parsed.commands;
      final printCommands = commands.where((c) => c.cmd == 'PRINT').toList();
      final sizeCommands = commands.where((c) => c.cmd == 'SIZE').toList();
      if (sizeCommands.length != 1 ||
          printCommands.length != 1 ||
          commands.lastOrNull?.cmd != 'PRINT') {
        issue(
          'job_boundary',
          'Supply one complete SIZE-to-PRINT job, no merged or trailing jobs.',
          TscPreflightSeverity.error,
        );
        return result(null);
      }
      final sizeIndex = commands.indexOf(sizeCommands.single);
      if (sizeIndex != 0) {
        issue(
          'job_boundary',
          'SIZE must be the first command for this virtual printer.',
          TscPreflightSeverity.error,
        );
        return result(null);
      }
      if ((printCommands.single.sets ?? 0) <= 0 ||
          (printCommands.single.copies ?? 1) <= 0) {
        issue(
          'invalid_print',
          'PRINT sets and copies must be positive.',
          TscPreflightSeverity.error,
          command: 'PRINT',
        );
        return result(null);
      }
      // Bound scene dimensions and unpacked raster work before Portakal
      // constructs any spans from a potentially adversarial payload.
      final size = sizeCommands.single;
      final factor = switch (size.unit) {
        'dot' => 1.0,
        'inch' => profile.dotsPerMillimeter * 25.4,
        _ => profile.dotsPerMillimeter,
      };
      final encodedWidth = (size.widthMM ?? 0) * factor;
      final encodedHeight = (size.heightMM ?? 0) * factor;
      if (!encodedWidth.isFinite ||
          !encodedHeight.isFinite ||
          encodedWidth < .5 ||
          encodedHeight < .5 ||
          encodedWidth > 65535 ||
          encodedHeight > 65535 ||
          encodedWidth.round() * encodedHeight.round() > maxCanvasPixels) {
        issue(
          'invalid_canvas',
          'Encoded SIZE exceeds the bounded raster canvas.',
          TscPreflightSeverity.error,
          command: 'SIZE',
        );
        return result(null);
      }
      var rasterPixels = 0;
      for (final raster in commands.where((c) => c.cmd == 'BITMAP')) {
        final widthBytes = raster.widthBytes ?? 0, height = raster.height ?? 0;
        if (widthBytes <= 0 ||
            height <= 0 ||
            widthBytes > maxCanvasPixels ~/ 8 ~/ height) {
          issue(
            'invalid_bitmap',
            'BITMAP exceeds the bounded raster allocation.',
            TscPreflightSeverity.error,
            command: 'BITMAP',
          );
          return result(null);
        }
        rasterPixels += widthBytes * 8 * height;
        if (rasterPixels > maxCanvasPixels) {
          issue(
            'invalid_bitmap',
            'Total BITMAP pixels exceed the bounded raster allocation.',
            TscPreflightSeverity.error,
            command: 'BITMAP',
          );
          return result(null);
        }
      }
      bool visualStarted = false;
      final qrAlignment = <int>[];
      // QR justification is not retained in the published parser. Recover only
      // the optional J token from a length-safe command summary (not binary).
      final qrHeader = RegExp(
        r'^QRCODE\s+[^,]+,[^,]+,[^,]+,[^,]+,[^,]+,[^,]+,(J[1-9]),',
        caseSensitive: false,
      );
      for (final line in lines.where(
        (l) => l.toUpperCase().startsWith('QRCODE '),
      )) {
        final match = qrHeader.firstMatch(line);
        qrAlignment.add(
          match == null ? 1 : int.parse(match.group(1)!.substring(1)),
        );
      }

      for (final c in commands) {
        if (const {
          'TEXT',
          'BLOCK',
          'BAR',
          'BOX',
          'BARCODE',
          'QRCODE',
          'BITMAP',
          'ERASE',
          'REVERSE',
          'PDF417',
          'DMATRIX',
          'PUTBMP',
        }.contains(c.cmd)) {
          visualStarted = true;
        }
        final stateUnsupported =
            (c.cmd == 'DIRECTION' &&
                ((c.direction ?? 0) != 0 || (c.mirror ?? 0) != 0)) ||
            (c.cmd == 'REFERENCE' && ((c.x ?? 0) != 0 || (c.y ?? 0) != 0)) ||
            (c.cmd == 'SHIFT' && ((c.x ?? 0) != 0 || (c.y ?? 0) != 0)) ||
            (c.cmd == 'CLS' && visualStarted) ||
            (c.cmd == 'BITMAP' && c.modeInt != 0) ||
            c.cmd == 'REVERSE';
        if (stateUnsupported) {
          issue(
            'unsupported_state',
            'This state or blending command changes subsequent pixels and is not simulated.',
            TscPreflightSeverity.error,
            command: c.cmd,
          );
        }
        if (const {'BARCODE', 'QRCODE'}.contains(c.cmd) &&
            (c.content == null ||
                c.content!.isEmpty ||
                c.content!.length > 4096 ||
                c.content!.codeUnits.any((v) => v < 32 || v > 126))) {
          issue(
            'unsupported_code_payload',
            'Only bounded printable ASCII symbol payloads are supported by this byte interpreter; use a raster for other encodings.',
            TscPreflightSeverity.error,
            command: c.cmd,
          );
        }
        if (c.cmd == 'TEXT' &&
            ((c.alignment ?? 0) >= 2) &&
            ((c.rotation ?? 0) != 0 ||
                !_nativeFontMetrics.containsKey(c.font) ||
                (c.content?.codeUnits.any((v) => v > 127) ?? false))) {
          issue(
            'unsupported_anchor',
            'Native text alignment for this font/rotation/encoding is not simulated.',
            TscPreflightSeverity.error,
            command: 'TEXT',
          );
        }
        if (c.cmd == 'TEXT') {
          issue(
            'native_font',
            'Device-resident text metrics and font availability are approximate.',
            TscPreflightSeverity.warning,
            command: c.cmd,
          );
          if (c.content?.codeUnits.any((v) => v > 127) ?? false) {
            issue(
              'native_codepage',
              'Non-ASCII native text may use a firmware code page; prefer rendered text bitmap.',
              TscPreflightSeverity.warning,
              command: c.cmd,
            );
          }
        }
        if (c.cmd == 'QRCODE' && (c.mode ?? 'A') != 'A') {
          issue(
            'unsupported_qr_mode',
            'Manual QR data mode is not simulated.',
            TscPreflightSeverity.error,
            command: c.cmd,
          );
        }
        if (c.cmd == 'BARCODE' &&
            ((c.alignment ?? 0) >= 2) &&
            (c.rotation ?? 0) != 0) {
          issue(
            'unsupported_anchor',
            'Rotated barcode anchor is not simulated.',
            TscPreflightSeverity.error,
            command: c.cmd,
          );
        }
        if (c.cmd == 'TEXT' &&
            ((c.xMul ?? 0) < 1 ||
                (c.yMul ?? 0) < 1 ||
                (c.xMul ?? 0) > 10 ||
                (c.yMul ?? 0) > 10 ||
                !const {0, 90, 180, 270}.contains(c.rotation))) {
          issue(
            'invalid_text',
            'Native text rotation or multiplier is invalid.',
            TscPreflightSeverity.error,
            command: c.cmd,
          );
        }
        if (const {'BAR', 'ERASE'}.contains(c.cmd) &&
                ((c.width ?? 0) <= 0 || (c.height ?? 0) <= 0) ||
            c.cmd == 'BOX' &&
                ((c.xEnd ?? 0) <= (c.x ?? 0) ||
                    (c.yEnd ?? 0) <= (c.y ?? 0) ||
                    (c.thickness ?? 0) <= 0)) {
          issue(
            'invalid_shape',
            'Invalid rectangle dimensions or stroke.',
            TscPreflightSeverity.error,
            command: c.cmd,
          );
        }
        if (c.cmd == 'BARCODE' &&
            ((c.narrow ?? 0) <= 0 ||
                (c.wide ?? 0) <= 0 ||
                (c.height ?? 0) <= 0 ||
                !const {0, 90, 180, 270}.contains(c.rotation))) {
          issue(
            'invalid_barcode',
            'Barcode module width must be positive.',
            TscPreflightSeverity.error,
            command: c.cmd,
          );
        }
        if (c.cmd == 'BARCODE' && (c.wide ?? 0) != (c.narrow ?? 0)) {
          issue(
            'barcode_metrics',
            'Wide-to-narrow firmware ratios may differ from software rendering.',
            TscPreflightSeverity.warning,
            command: c.cmd,
          );
        }
      }
      final qrCommands = commands.where((c) => c.cmd == 'QRCODE').toList();
      if (qrAlignment.length != qrCommands.length ||
          List.generate(
            qrAlignment.length,
            (i) =>
                i < qrCommands.length &&
                qrAlignment[i] > 1 &&
                (qrCommands[i].rotation ?? 0) != 0,
          ).any((v) => v)) {
        issue(
          'unsupported_anchor',
          'Rotated or ambiguous QR anchor is not simulated.',
          TscPreflightSeverity.error,
          command: 'QRCODE',
        );
      }
      if (qrAlignment.any((j) => j > 3)) {
        issue(
          'unsupported_anchor',
          'QR vertical justification J4–J9 is not simulated.',
          TscPreflightSeverity.error,
          command: 'QRCODE',
        );
      }
      if (issues.any((i) => i.severity == TscPreflightSeverity.error)) {
        return result(null);
      }

      final core = pk.previewFromBytes(
        bytes,
        protocol: pk.PreviewByteProtocol.tsc,
        printerProfile: profile.toPortakalProfile(),
      );
      for (final d in core.diagnostics) {
        if (d.code == 'unapplied_state' &&
            const {
              'DIRECTION',
              'REFERENCE',
              'SHIFT',
              'CLS',
            }.contains(d.command)) {
          continue; // checked safe no-op states above
        }
        final severity =
            const {
              'malformed',
              'truncated',
              'invalid_profile',
              'unknown_command',
              'unrecoverable_framing',
              'unsupported_visual',
            }.contains(d.code)
            ? TscPreflightSeverity.error
            : TscPreflightSeverity.warning;
        issue(
          d.code,
          d.message,
          severity,
          command: d.command,
          offset: d.offset,
        );
      }
      final original = core.scene;
      if (original == null) return result(null);
      if (original.widthDots <= 0 ||
          original.heightDots <= 0 ||
          original.widthDots * original.heightDots > maxCanvasPixels) {
        issue(
          'invalid_canvas',
          'Preview canvas exceeds the bounded raster size.',
          TscPreflightSeverity.error,
        );
        return result(null);
      }
      if (original.widthDots > profile.printheadWidthDots ||
          original.widthDots > profile.widthDots ||
          (profile.media.name != 'continuous' &&
              original.heightDots > profile.heightDots)) {
        issue(
          'profile_clipping',
          'Encoded canvas exceeds the selected printhead or media dimensions.',
          TscPreflightSeverity.error,
        );
      }

      final adjusted = <pk.PreviewItem>[];
      final bars = commands.where((c) => c.cmd == 'BAR').toList();
      final barcodes = commands.where((c) => c.cmd == 'BARCODE').toList();
      final qrs = commands.where((c) => c.cmd == 'QRCODE').toList();
      final texts = commands
          .where((c) => c.cmd == 'TEXT' && c.content != null)
          .toList();
      var textIndex = 0;
      var barIndex = 0, barcodeIndex = 0, qrIndex = 0;
      for (final item in original.items) {
        if (item is pk.PreviewTextItem && textIndex < texts.length) {
          final command = texts[textIndex++];
          final metrics = _nativeFontMetrics[command.font];
          if (metrics != null && (command.rotation ?? 0) == 0) {
            final textWidth =
                metrics.$1 * (command.xMul ?? 1) * item.text.runes.length;
            final alignment = command.alignment ?? 0;
            final x =
                item.x -
                (alignment == 2
                    ? textWidth / 2
                    : alignment == 3
                    ? textWidth
                    : 0);
            final fontSize = metrics.$2 * (command.yMul ?? 1);
            adjusted.add(
              pk.PreviewTextItem(
                x: x,
                y: item.y,
                text: item.text,
                fontSize: fontSize,
                xScale: command.xMul ?? 1,
                yScale: 1,
                rotation: 0,
                bold: item.bold,
                underline: item.underline,
                isReverse: item.isReverse,
                font: item.font,
                align: null,
                maxWidth: null,
                baselineOffset: fontSize * .82,
                svgY: item.y + fontSize * .82,
                textAnchorX: x,
                svgAnchor: 'start',
              ),
            );
            continue;
          }
        }

        if (item is pk.PreviewLineItem && barIndex < bars.length) {
          final c = bars[barIndex];
          if (item.x1 == c.x &&
              item.y1 == c.y &&
              item.x2 == (c.x ?? 0) + (c.width ?? 0) &&
              item.y2 == c.y) {
            adjusted.add(
              pk.PreviewRectItem(
                x: item.x1,
                y: item.y1,
                width: (c.width ?? 0).toDouble(),
                height: (c.height ?? 0).toDouble(),
                thickness: 0,
                radius: 0,
                isFilled: true,
                color: pk.PreviewColor.black,
              ),
            );
            barIndex++;
            continue;
          }
        }
        if (item is pk.PreviewBarcodeItem && barcodeIndex < barcodes.length) {
          final c = barcodes[barcodeIndex++];
          final alignment = c.alignment ?? 0;
          if (alignment == 2 || alignment == 3) {
            adjusted.add(
              pk.PreviewBarcodeItem(
                x: item.x - item.width / (alignment == 2 ? 2 : 1),
                y: item.y,
                width: item.width,
                height: item.height,
                rotation: item.rotation,
                symbology: item.symbology,
                payload: item.payload,
                readable: item.readable,
                quietZone: item.quietZone,
                bars: item.bars,
              ),
            );
            continue;
          }
        }
        if (item is pk.PreviewQrItem && qrIndex < qrs.length) {
          final alignment = qrIndex < qrAlignment.length
              ? qrAlignment[qrIndex]
              : 1;
          qrIndex++;
          if (alignment == 2 || alignment == 3) {
            adjusted.add(
              pk.PreviewQrItem(
                x: item.x - item.width / (alignment == 2 ? 2 : 1),
                y: item.y,
                width: item.width,
                height: item.height,
                rotation: item.rotation,
                payload: item.payload,
                moduleSize: item.moduleSize,
                matrixSize: item.matrixSize,
                quietZone: item.quietZone,
                modules: item.modules,
              ),
            );
            continue;
          }
        }
        if (item is pk.PreviewPlaceholderItem) {
          issue(
            'unsupported_symbol',
            'A real scannable symbol could not be encoded. Placeholder is not a barcode.',
            TscPreflightSeverity.error,
            command: item.typeName,
          );
          if (item.kind == pk.PreviewPlaceholderKind.barcode) barcodeIndex++;
          if (item.kind == pk.PreviewPlaceholderKind.qrCode) qrIndex++;
        }
        adjusted.add(item);
      }
      final scene = pk.PreviewScene(
        widthDots: original.widthDots,
        heightDots: original.heightDots,
        dpi: original.dpi,
        languageName: original.languageName,
        items: List.unmodifiable(adjusted),
      );
      final canvas = Rect.fromLTWH(
        0,
        0,
        scene.widthDots.toDouble(),
        scene.heightDots.toDouble(),
      );
      for (var i = 0; i < scene.items.length; i++) {
        final item = scene.items[i];
        final bounds = _bounds(item);
        if (bounds == null) continue;
        if (bounds.left < canvas.left ||
            bounds.top < canvas.top ||
            bounds.right > canvas.right ||
            bounds.bottom > canvas.bottom) {
          issue(
            item is pk.PreviewQrItem || item is pk.PreviewBarcodeItem
                ? 'quiet_zone_clipped'
                : 'clipped_item',
            'Item ${i + 1} extends beyond the encoded label canvas (including symbol quiet zones).',
            item is pk.PreviewTextItem
                ? TscPreflightSeverity.warning
                : TscPreflightSeverity.error,
          );
        }
        if (item is pk.PreviewBarcodeItem || item is pk.PreviewQrItem) {
          for (var j = 0; j < scene.items.length; j++) {
            if (j == i) continue;
            final later = scene.items[j];
            if (later is pk.PreviewRectItem && !later.isFilled) {
              final rect = Rect.fromLTWH(
                later.x,
                later.y,
                later.width,
                later.height,
              );
              // Only skip a frame if the symbol is entirely inside its stroke.
              final inset = rect.deflate(math.max(1, later.thickness));
              if (inset.contains(bounds.topLeft) &&
                  inset.contains(bounds.bottomRight)) {
                continue;
              }
            }
            final overlap = _bounds(later);
            if (overlap != null && bounds.overlaps(overlap)) {
              issue(
                'symbol_overlap',
                'Item ${j + 1} may cover symbol ${i + 1} or its quiet zone on the physical printer.',
                TscPreflightSeverity.warning,
              );
            }
          }
        }
      }
      return result(scene);
    } catch (_) {
      issue(
        'invalid_stream',
        'TSPL parsing failed; no speculative preview produced.',
        TscPreflightSeverity.error,
      );
      return result(null);
    }
  }
}

Rect _rotated(double x, double y, double width, double height, int rotation) {
  final rad = rotation * math.pi / 180,
      cos = math.cos(rad),
      sin = math.sin(rad);
  final xs = [
    x,
    x + width * cos,
    x - height * sin,
    x + width * cos - height * sin,
  ];
  final ys = [
    y,
    y + width * sin,
    y + height * cos,
    y + width * sin + height * cos,
  ];
  // Avoid numerical epsilon clipping at right-angle rotations.
  return Rect.fromLTRB(
    xs.reduce(math.min).roundToDouble(),
    ys.reduce(math.min).roundToDouble(),
    xs.reduce(math.max).roundToDouble(),
    ys.reduce(math.max).roundToDouble(),
  );
}

Rect? _bounds(pk.PreviewItem item) => switch (item) {
  pk.PreviewTextItem() => _rotated(
    item.x,
    item.y,
    (item.maxWidth ?? (item.text.runes.length * item.fontSize * .62).ceil())
            .toDouble() *
        item.xScale,
    item.fontSize.toDouble() * item.yScale,
    item.rotation,
  ),
  pk.PreviewRectItem() => Rect.fromLTWH(
    item.x,
    item.y,
    item.width,
    item.height,
  ),
  pk.PreviewLineItem() => Rect.fromLTRB(
    math.min(item.x1, item.x2) - item.thickness / 2,
    math.min(item.y1, item.y2) - item.thickness / 2,
    math.max(item.x1, item.x2) + item.thickness / 2,
    math.max(item.y1, item.y2) + item.thickness / 2,
  ),
  pk.PreviewCircleItem() => Rect.fromCircle(
    center: Offset(item.cx, item.cy),
    radius: item.radius,
  ),
  pk.PreviewOvalItem() => Rect.fromLTWH(
    item.cx - item.rx,
    item.cy - item.ry,
    item.rx * 2,
    item.ry * 2,
  ),
  pk.PreviewBarcodeItem() => _rotated(
    item.x,
    item.y,
    item.width,
    item.height,
    item.rotation,
  ),
  pk.PreviewQrItem() => _rotated(
    item.x,
    item.y,
    item.width,
    item.height,
    item.rotation,
  ),
  pk.PreviewPlaceholderItem() => _rotated(
    item.x,
    item.y,
    item.width,
    item.height,
    item.rotation,
  ),
  pk.PreviewBitmapItem() => Rect.fromLTWH(
    item.x,
    item.y,
    item.width,
    item.height,
  ),
};

// Device-resident fonts 1–5 from TSC's fixed-pitch table. Glyph rendering
// is still a software approximation, but the native alignment origin is not
// guessed from the screen font.
const _nativeFontMetrics = <String, (int, int)>{
  '1': (8, 12),
  '2': (12, 20),
  '3': (16, 24),
  '4': (24, 32),
  '5': (32, 48),
};

/// Deliberately bounded to canonical command forms produced by this package.
/// Portakal 1.4's quoted string parser does not yet unescape TSPL string
/// escapes; reject those here instead of producing a scannable wrong payload.
bool _validCanonicalVisualLine(String line) {
  final trimmed = line.trim();
  if (trimmed.isEmpty) return true;
  final token = trimmed.split(RegExp(r'\s+')).first.toUpperCase();
  const integer = r'[+-]?\d+';
  const separator = r'\s*,\s*';
  const quoted = r'"[^"]*"';
  bool matches(String rest) =>
      RegExp('^$token\\s+$rest\$', caseSensitive: false).hasMatch(trimmed);
  String numbers(int count) => List.filled(count, integer).join(separator);
  switch (token) {
    case 'BAR':
    case 'ERASE':
    case 'REVERSE':
      return matches(numbers(4));
    case 'BOX':
      return matches(numbers(5));
    case 'PRINT':
      return matches(r'\d+(?:\s*,\s*\d+)?');
    case 'REFERENCE':
      return matches(numbers(2));
    case 'SHIFT':
      return matches(numbers(1));
    case 'DIRECTION':
      return matches(r'[01](?:\s*,\s*[01])?');
    case 'CLS':
      return trimmed.toUpperCase() == 'CLS';
    case 'TEXT':
      if (trimmed.contains(r'\')) return false;
      return matches(
        numbers(2) +
            separator +
            quoted +
            separator +
            numbers(3) +
            separator +
            r'(?:[0-3]\s*,\s*)?' +
            quoted,
      );
    case 'BARCODE':
      if (trimmed.contains(r'\')) return false;
      return matches(
        numbers(2) +
            separator +
            quoted +
            separator +
            numbers(5) +
            separator +
            r'(?:[0-3]\s*,\s*)?' +
            quoted,
      );
    case 'QRCODE':
      if (trimmed.contains(r'\')) return false;
      return matches(
        numbers(2) +
            separator +
            r'[LMQH]' +
            separator +
            integer +
            separator +
            r'[AM]' +
            separator +
            integer +
            separator +
            r'(?:J[1-9]\s*,\s*)?' +
            quoted,
      );
    default:
      return true;
  }
}
