import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'virtual_printer.dart';
import 'virtual_preview.dart';

/// Export the mounted, byte-derived preview. No printer or platform save
/// plugin is used; host applications receive bytes for their existing file UI.
class TscPreviewExport {
  static Future<Uint8List> png(
    TscVirtualPrint result,
    GlobalKey canvasKey,
  ) async {
    final scene = result.scene;
    if (!result.canExport || scene == null) {
      throw StateError('Resolve preflight errors before export.');
    }
    bool samePreview() => identical(
      canvasKey.currentContext
          ?.findAncestorWidgetOfExactType<TscVirtualPreview>()
          ?.result,
      result,
    );
    final render = canvasKey.currentContext?.findRenderObject();
    if (!samePreview() ||
        render is! RenderRepaintBoundary ||
        !render.attached ||
        render.size.width != scene.widthDots ||
        render.size.height != scene.heightDots) {
      throw StateError(
        'Capture the same mounted TscVirtualPreview at native dot dimensions.',
      );
    }
    final image = await render.toImage(pixelRatio: 1);
    try {
      if (image.width != scene.widthDots || image.height != scene.heightDots) {
        throw StateError('Unexpected capture dimensions.');
      }
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('PNG encoding failed.');
      if (!samePreview()) throw StateError('Preview changed while capturing.');
      return Uint8List.fromList(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  }

  /// Build a one-page PDF at calibrated physical dimensions, not screen DPI.
  /// Supply PNG captured from this same result; dimensions are checked, but a
  /// caller-provided image of matching size cannot be authenticated here.
  static Future<Uint8List> pdf(TscVirtualPrint result, Uint8List png) async {
    final scene = result.scene;
    if (!result.canExport || scene == null) {
      throw StateError('Resolve preflight errors before export.');
    }
    final decoded = img.decodePng(png);
    if (decoded == null ||
        decoded.width != scene.widthDots ||
        decoded.height != scene.heightDots) {
      throw ArgumentError('PNG dimensions do not match this virtual print.');
    }
    final pitch = result.profile.dotsPerMillimeter;
    final pageFormat = PdfPageFormat(
      scene.widthDots / pitch * PdfPageFormat.mm,
      scene.heightDots / pitch * PdfPageFormat.mm,
      marginAll: 0,
    );
    final document = pw.Document();
    final image = pw.MemoryImage(png);
    document.addPage(
      pw.Page(
        pageFormat: pageFormat,
        build: (_) => pw.FullPage(
          ignoreMargins: true,
          child: pw.Image(image, fit: pw.BoxFit.fill),
        ),
      ),
    );
    return document.save();
  }
}
