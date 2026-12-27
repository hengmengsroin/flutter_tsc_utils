import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tsc_utils/flutter_tsc_utils.dart';
import 'package:image/image.dart' as img;
import 'package:portakal_core/portakal_core.dart' as pk;

// ignore: avoid_relative_lib_imports
import '../example/lib/lab_samples.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('203/300 and custom head profiles emit exact physical settings', () {
    final p203 = TscPrinterProfile.standard203(widthMm: 80, heightMm: 140);
    final p300 = TscPrinterProfile.standard300(
      widthMm: 80,
      heightMm: 140,
      media: TscMedia.blackMark,
    );
    final custom = TscPrinterProfile(
      name: 'Custom',
      widthMm: 50,
      heightMm: 40,
      dpi: 300,
      dotsPerMillimeter: 11.8,
      media: TscMedia.continuous,
      gapMm: 0,
      speed: 3,
      density: TscPrintDensity.d6,
    );
    expect((p203.widthDots, p203.heightDots), (640, 1120));
    expect((p300.widthDots, p300.heightDots), (960, 1680));
    expect((custom.widthDots, custom.heightDots), (590, 472));
    expect(
      p203.generator().preview(),
      contains('SIZE 80 mm,140 mm\r\nGAP 2 mm,0 mm'),
    );
    expect(p300.generator().preview(), contains('BLINE 2 mm,0 mm'));
    expect(
      custom.generator().preview(),
      contains('GAP 0 mm,0 mm\r\nSPEED 3\r\nDENSITY 6'),
    );
    expect(
      () =>
          TscPrinterProfile(name: 'Invalid', widthMm: double.nan, heightMm: 30),
      throwsArgumentError,
    );
    expect(
      () => TscPrinterProfile(
        name: 'Invalid',
        widthMm: 80,
        heightMm: 30,
        media: TscMedia.continuous,
      ),
      throwsArgumentError,
    );
  });

  test(
    'profile polarity applies consistently to fluent/declarative bytes and virtual bitmap',
    () async {
      final p = TscPrinterProfile.standard203(
        widthMm: 50,
        heightMm: 30,
        bitmapInverted: true,
      );
      final image = img.Image(width: 9, height: 1);
      img.fill(image, color: img.ColorRgb8(255, 255, 255));
      image.setPixelRgb(0, 0, 0, 0, 0);
      final bytes =
          (p.generator()
                ..bitmap(10, 10, image)
                ..print())
              .build();
      final parsed = pk.parseTSPLFromBytes(bytes);
      expect(
        parsed.commands.where((c) => c.cmd == 'BITMAP').single.bitmapPayload,
        [0x7f, 0xff],
      );
      final label = TscLabelGenerator(
        config: p.configuration(),
        commands: [TscBitmap(x: 10, y: 10, image: image)],
      );
      expect(await label.buildBytes(), bytes);
      final result = TscVirtualPrinter.inspect(bytes, profile: p);
      expect(
        result.hasErrors,
        isFalse,
        reason: result.issues.map((e) => e.message).join('; '),
      );
      final item = result.scene!.items.whereType<pk.PreviewBitmapItem>().single;
      expect(item.spans.length, 1);
      expect(item.spans.single.xStart, 0);
      expect(item.spans.single.pixelCount, 1);
      // A caller can explicitly override an inverted default on a single raster.
      final override =
          (p.generator()
                ..bitmap(10, 10, image, invert: false)
                ..print())
              .build();
      expect(
        pk
            .parseTSPLFromBytes(override)
            .commands
            .where((c) => c.cmd == 'BITMAP')
            .single
            .bitmapPayload,
        [0x80, 0],
      );
    },
  );

  test(
    'virtual interpreter uses real scannable symbol geometry and anchors from exact bytes',
    () {
      final p = TscPrinterProfile.standard203(widthMm: 80, heightMm: 140);
      final bytes =
          (p.generator()
                ..barcode(
                  320,
                  100,
                  'DL-TEST',
                  height: 80,
                  readable: TscReadable.hidden,
                  alignment: TscTextAlignment.center,
                )
                ..qrCode(
                  600,
                  220,
                  'DL-TEST',
                  cellWidth: TscQrCellWidth.size4,
                  justification: TscTextAlignment.right,
                )
                ..bar(20, 20, 50, 5)
                ..print())
              .build();
      final result = TscVirtualPrinter.inspect(
        bytes,
        profile: p,
        assumedBytesPerSecond: 2048,
      );
      expect(
        result.hasErrors,
        isFalse,
        reason: result.issues.map((e) => e.message).join('; '),
      );
      final barcode = result.scene!.items
          .whereType<pk.PreviewBarcodeItem>()
          .single;
      expect(barcode.payload, 'DL-TEST');
      expect(barcode.bars, isNotEmpty);
      expect(barcode.x + barcode.width / 2, 320);
      final qr = result.scene!.items.whereType<pk.PreviewQrItem>().single;
      expect(qr.payload, 'DL-TEST');
      expect(qr.modules, isNotEmpty);
      expect(qr.quietZone, 4);
      expect(qr.x + qr.width, 600);
      final bar = result.scene!.items.whereType<pk.PreviewRectItem>().single;
      expect((bar.x, bar.y, bar.width, bar.height), (20.0, 20.0, 50.0, 5.0));
      expect(result.byteLength, bytes.length);
      expect(result.estimatedTransmissionSeconds, bytes.length / 2048);
      bytes[0] = 0;
      expect(result.bytes[0], ascii.encode('S').single);
      expect(() => result.bytes[0] = 0, throwsUnsupportedError);
    },
  );

  test(
    'preflight rejects clipped symbols, unsupported state, binary framing and multiple jobs',
    () {
      final p = TscPrinterProfile.standard203(widthMm: 50, heightMm: 30);
      TscVirtualPrint check(TscGenerator g) =>
          TscVirtualPrinter.inspect(g.build(), profile: p);
      final clipped = check(
        p.generator()
          ..qrCode(390, 230, 'TEST')
          ..print(),
      );
      expect(clipped.hasErrors, isTrue);
      expect(clipped.issues.any((d) => d.code == 'quiet_zone_clipped'), isTrue);
      for (final generator in [
        p.generator()
          ..shift(5)
          ..print(),
        p.generator()
          ..reference(5, 0)
          ..print(),
        p.generator()
          ..direction(TscDirection.backward)
          ..print(),
        p.generator()
          ..reverse(0, 0, 4, 4)
          ..print(),
        p.generator()
          ..print()
          ..print(),
        p.generator()
          ..downloadData('A.BIN', ascii.encode('CLS\r\nPRINT 2,2'))
          ..print(),
        p.generator()
          ..rawCommand('BITMAP 0,0,4,2,0,')
          ..print(),
      ]) {
        final result = check(generator);
        expect(result.hasErrors, isTrue, reason: generator.preview());
        expect(result.canExport, isFalse);
      }
      final unsupported = check(
        p.generator()
          ..pdf417(0, 0, 100, 80, 'data')
          ..print(),
      );
      expect(unsupported.issues.any((d) => d.command == 'PDF417'), isTrue);
      expect(unsupported.canExport, isFalse);
    },
  );

  test(
    'all synthetic lab samples fit at both calibrated densities, three media modes and both polarities',
    () {
      for (final sample in TscLabSample.values) {
        final (w, h) = sample.dimensions;
        for (final dpi in [203, 300]) {
          for (final media in TscMedia.values) {
            for (final invert in [false, true]) {
              final profile = dpi == 203
                  ? TscPrinterProfile.standard203(
                      widthMm: w,
                      heightMm: h,
                      media: media,
                      bitmapInverted: invert,
                    )
                  : TscPrinterProfile.standard300(
                      widthMm: w,
                      heightMm: h,
                      media: media,
                      bitmapInverted: invert,
                    );
              final bytes = buildLabSample(sample, profile).build();
              final result = TscVirtualPrinter.inspect(bytes, profile: profile);
              expect(
                result.canExport,
                isTrue,
                reason:
                    '${sample.name} $dpi $media $invert: ${result.issues.map((e) => '${e.code}:${e.message}').join('; ')}',
              );
              expect(
                (result.scene!.widthDots, result.scene!.heightDots),
                (profile.widthDots, profile.heightDots),
              );
            }
          }
        }
      }
    },
  );

  test(
    'native anchors and allocation limits are diagnosed without guessing',
    () {
      final p = TscPrinterProfile(
        name: '300 DPI',
        widthMm: 80,
        heightMm: 60,
        dpi: 300,
      );
      expect(p.dotsPerMillimeter, 12);
      final bytes =
          (p.generator()
                ..text(
                  300,
                  20,
                  'ABC',
                  style: const TscTextStyle(
                    font: TscFont.font3,
                    alignment: TscTextAlignment.center,
                  ),
                )
                ..print())
              .build();
      final result = TscVirtualPrinter.inspect(bytes, profile: p);
      final text = result.scene!.items.whereType<pk.PreviewTextItem>().single;
      expect(text.x, 276); // three fixed-pitch 16-dot glyphs around x=300
      expect(result.issues.any((d) => d.code == 'native_font'), isTrue);
      final unsupported = TscVirtualPrinter.inspect(
        (p.generator()
              ..text(
                300,
                20,
                'ABC',
                style: const TscTextStyle(
                  font: TscFont.roman,
                  alignment: TscTextAlignment.right,
                ),
              )
              ..print())
            .build(),
        profile: p,
      );
      expect(unsupported.hasErrors, isTrue);
      expect(unsupported.scene, isNull);
      final oversized = TscVirtualPrinter.inspect(
        (TscGenerator()
              ..rawCommand('SIZE 65535 dot,65535 dot')
              ..cls()
              ..print())
            .build(),
        profile: p,
      );
      expect(oversized.scene, isNull);
      expect(oversized.issues.any((d) => d.code == 'invalid_canvas'), isTrue);
    },
  );

  test('malformed coordinates and escaped code payloads fail closed', () {
    final p = TscPrinterProfile.standard203(widthMm: 80, heightMm: 60);
    for (final line in [
      'BAR not-a-number,20,50,5',
      'BAR 10,20,0,5',
      'TEXT 1,2,"3",0,0,1,"invalid"',
      'BARCODE 0,0,"128",0,0,0,2,2,"invalid"',
      'QRCODE 0,0,L,4,A,0,"path\\foo"',
      r'QRCODE 0,0,L,4,A,0,"a\"b,c"',
      'QRCODE 0,0,L,4,A,0,"a"b,c"',
    ]) {
      final bytes =
          (p.generator()
                ..rawCommand(line)
                ..print())
              .build();
      final result = TscVirtualPrinter.inspect(bytes, profile: p);
      expect(result.hasErrors, isTrue, reason: line);
      expect(result.canExport, isFalse, reason: line);
    }
  });

  testWidgets(
    'actual PNG capture and PDF export preserve printer dots and calibrated physical size',
    (tester) async {
      final profile = TscPrinterProfile.standard203(widthMm: 80, heightMm: 60);
      final bytes =
          (profile.generator()
                ..barcode(
                  24,
                  24,
                  'CODE-128-A',
                  height: 90,
                  readable: TscReadable.hidden,
                )
                ..qrCode(
                  24,
                  160,
                  'QR-TEST-2026',
                  cellWidth: TscQrCellWidth.size6,
                )
                ..print())
              .build();
      final result = TscVirtualPrinter.inspect(bytes, profile: profile);
      expect(
        result.canExport,
        isTrue,
        reason: result.issues.map((e) => e.message).join('; '),
      );
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TscVirtualPreview(result: result, canvasKey: key),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final different = TscVirtualPrinter.inspect(
        (profile.generator()
              ..bar(24, 24, 40, 20)
              ..print())
            .build(),
        profile: profile,
      );
      await expectLater(TscPreviewExport.png(different, key), throwsStateError);
      final exported = await tester.runAsync(() async {
        final png = await TscPreviewExport.png(result, key);
        final pdf = await TscPreviewExport.pdf(result, png);
        const path = String.fromEnvironment('TSC_TEST_ARTIFACTS');
        if (path.isNotEmpty) {
          await Directory(path).create(recursive: true);
          await File('$path/tsc-virtual-codes.png').writeAsBytes(png);
          await File('$path/tsc-virtual-codes.pdf').writeAsBytes(pdf);
        }
        return (png, pdf);
      });
      expect(exported, isNotNull);
      final image = img.decodePng(exported!.$1)!;
      expect((image.width, image.height), (640, 480));
      expect(latin1.decode(exported.$2.take(5).toList()), '%PDF-');
      expect(tester.takeException(), isNull);
    },
  );
}
