import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_tsc_utils/flutter_tsc_utils.dart';
import 'package:flutter_tsc_utils/src/command_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'embedded text style alignment uses the matching declarative anchor',
    () async {
      final label = TscLabelGenerator(
        config: const TscLabelConfiguration(printWidth: 640, labelLength: 300),
        commands: const [
          TscText(
            text: 'Center',
            style: TscTextStyle(alignment: TscTextAlignment.center),
          ),
          TscText(
            text: 'Right',
            style: TscTextStyle(alignment: TscTextAlignment.right),
          ),
        ],
      );
      expect(await label.build(), contains('TEXT 320,0,"3",0,1,1,2,"Center"'));
      expect(await label.build(), contains('TEXT 640,0,"3",0,1,1,3,"Right"'));
    },
  );

  test(
    'reject malformed inputs atomically and preserve valid legacy bytes',
    () {
      final generator = TscGenerator()..cls();
      final before = generator.build();
      for (final invalid in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        expect(() => generator.speed(invalid), throwsArgumentError);
        expect(() => generator.gap(invalid, 0), throwsArgumentError);
        expect(
          () => generator.size(TscLabelSize(invalid, 10)),
          throwsArgumentError,
        );
      }
      expect(
        () => generator.codePage('UTF-8\r\nPRINT 99'),
        throwsArgumentError,
      );
      expect(() => generator.codePage('UTF-8\n'), throwsArgumentError);
      expect(() => generator.text(0, 0, 'X\x1bY'), throwsArgumentError);
      expect(
        () => generator.downloadData('A.BIN', [65, 256]),
        throwsRangeError,
      );
      expect(() => generator.rawBytes([-1]), throwsRangeError);
      expect(generator.build(), before);
      generator.codePage('UTF-8');
      expect(generator.preview(), 'CLS\r\nCODEPAGE UTF-8\r\n');
    },
  );

  test('vendor-manual alignment and persistent file operation framing', () {
    final generator = TscGenerator()
      ..text(
        0,
        0,
        'center',
        style: const TscTextStyle(alignment: TscTextAlignment.center),
      )
      ..barcode(0, 0, 'right', alignment: TscTextAlignment.right)
      ..block(0, 0, 100, 50, 'center', alignment: TscBlockAlignment.center)
      ..kill('A.BIN', memory: TscMemory.dram)
      ..moveDownloadedFilesToFlash();
    expect(
      generator.preview(),
      'TEXT 0,0,"3",0,1,1,2,"center"\r\n'
      'BARCODE 0,0,"128",100,2,0,2,2,3,"right"\r\n'
      'BLOCK 0,0,100,50,"3",0,1,1,0,2,0,"center"\r\n'
      'KILL "A.BIN"\r\nMOVE\r\n',
    );
    final before = generator.build();
    expect(
      () => generator.block(
        0,
        0,
        100,
        50,
        'invalid',
        alignment: TscBlockAlignment.justified,
      ),
      throwsUnsupportedError,
    );
    expect(generator.build(), before);
    expect(TscTextAlignment.center.value, 1); // legacy public ordinal unchanged
    expect(TscReadable.left.value, 1);
    expect(TscReadable.center.value, 2);
    expect(TscReadable.right.value, 3);
  });

  test('normalizes non-8-bit raster luminance and alpha', () {
    final image = img.Image(width: 8, height: 1, format: img.Format.uint16);
    img.fill(image, color: img.ColorUint16.rgb(65535, 65535, 65535));
    image.setPixelRgb(0, 0, 0x3333, 0x3333, 0x3333);
    image.setPixelRgb(1, 0, 0xcccc, 0xcccc, 0xcccc);
    final bytes = (TscGenerator()..bitmap(0, 0, image)).build();
    expect(bytes['BITMAP 0,0,1,1,0,'.length], 0x80);
    final grayAlpha = img.Image(width: 8, height: 1, numChannels: 2);
    img.fill(grayAlpha, color: img.ColorRgba8(0, 0, 0, 0));
    grayAlpha.getPixel(2, 0).a = 255;
    expect(
      (TscGenerator()..bitmap(0, 0, grayAlpha))
          .build()['BITMAP 0,0,1,1,0,'.length],
      0x20,
    );
  });

  test(
    'physical label dimensions convert to dots, while SIZE and GAP retain units',
    () async {
      final config = const TscLabelConfiguration(
        printWidth: 80,
        labelLength: 140,
        unit: TscUnit.mm,
      );
      expect(config.widthDots, 640);
      expect(config.heightDots, 1120);
      expect(
        const TscLabelConfiguration(
          printWidth: 1,
          labelLength: 2,
          unit: TscUnit.inch,
          dotsPerMillimeter: 12,
        ).widthDots,
        305,
      );
      expect(
        const TscLabelConfiguration(
          printWidth: 80,
          labelLength: 140,
          unit: TscUnit.mm,
          dotsPerMillimeter: 12,
        ).heightDots,
        1680,
      );
      final generator = TscLabelGenerator(
        config: config,
        commands: const [
          TscText(y: 20, text: 'Right', alignment: TscAlignment.right),
          TscSeparator(y: 30),
        ],
      );
      final out = await generator.build();
      expect(out, contains('SIZE 80 mm,140 mm'));
      expect(out, contains('TEXT 640,20,'));
      expect(out, contains('BAR 0,30,640,1'));
      final legacy = await TscLabelGenerator(
        config: const TscLabelConfiguration(printWidth: 640, labelLength: 1120),
        commands: const [TscSeparator(y: 30)],
      ).build();
      expect(legacy, contains('SIZE 640 dot,1120 dot'));
      expect(legacy, contains('BAR 0,30,640,1'));
    },
  );

  test(
    'raster stride, padding and polarity remain explicit for every bitmap mode',
    () {
      final image = img.Image(width: 9, height: 2);
      img.fill(image, color: img.ColorRgb8(255, 255, 255));
      image.setPixelRgb(0, 0, 0, 0, 0);
      image.setPixelRgb(8, 0, 0, 0, 0);
      image.setPixelRgb(1, 1, 0, 0, 0);
      for (final mode in TscBitmapMode.values) {
        final legacy = TscGenerator()..bitmap(3, 4, image, mode: mode);
        final inverse = TscGenerator()
          ..bitmap(3, 4, image, mode: mode, invert: true);
        final header = 'BITMAP 3,4,2,2,${mode.value},';
        final offset = header.length;
        expect(latin1.decode(legacy.build().sublist(0, offset)), header);
        expect(legacy.build().sublist(offset, offset + 4), [
          0x80,
          0x80,
          0x40,
          0,
        ]);
        expect(inverse.build().sublist(offset, offset + 4), [
          0x7f,
          0x7f,
          0xbf,
          0xff,
        ]);
        expect(inverse.build().sublist(offset + 4), [13, 10]);
      }
    },
  );

  test(
    'binary preview handles CRLF inside bitmap and download data, UTF-8 and malformed framing',
    () {
      final bytes = Uint8List.fromList([
        ...ascii.encode('BITMAP 2,3,2,2,0,'),
        128,
        13,
        10,
        255,
        13,
        10,
        ...ascii.encode('DOWNLOAD "A.BIN",4,'),
        13,
        10,
        0,
        255,
        13,
        10,
        ...utf8.encode('TEXT 1,2,"3",0,1,1,"ខ្មែរ"\r\nPRINT 1,1\r\n'),
      ]);
      final preview = formatTscCommandPreview(
        bytes,
        codec: utf8,
        newLine: '\r\n',
      );
      expect(
        preview,
        'BITMAP 2,3,2,2,0,<4 binary bytes>\n'
        'DOWNLOAD "A.BIN",4,<4 binary bytes>\n'
        'TEXT 1,2,"3",0,1,1,"ខ្មែរ"\nPRINT 1,1',
      );
      expect(
        formatTscCommandPreview(
          Uint8List.fromList(
            ascii.encode(
              'BITMAP 0,0,999999999999999999999999,100,0,PRINT 9,9\r\n',
            ),
          ),
          codec: utf8,
          newLine: '\r\n',
        ),
        '<truncated binary command>',
      );
      expect(
        formatTscCommandPreview(
          Uint8List.fromList([
            ...ascii.encode('BITMAP 0,0,1,1,0,'),
            255,
            10,
            ...ascii.encode('PRINT 1,1\n'),
          ]),
          codec: utf8,
          newLine: '\n',
        ),
        'BITMAP 0,0,1,1,0,<1 binary bytes>\nPRINT 1,1',
      );
    },
  );

  test(
    'wrapped and padded rendered text advances by actual emitted bitmap height',
    () async {
      final label = TscLabelGenerator(
        codec: utf8,
        config: const TscLabelConfiguration(printWidth: 640, labelLength: 1120),
        commands: const [
          TscColumn(
            spacing: 5,
            children: [
              TscRenderedText(
                text: 'Khmer test\nWrapped text on another line',
                options: TscRenderedTextOptions(
                  style: TextStyle(fontSize: 24, color: Colors.black),
                  maxWidth: 80,
                  padding: 4,
                  pixelRatio: 2,
                ),
              ),
              TscText(text: 'Next'),
            ],
          ),
        ],
      );
      final bytes = await label.buildBytes();
      final prefix = latin1.decode(bytes);
      final match = RegExp(r'BITMAP 0,0,(\d+),(\d+),0,').firstMatch(prefix)!;
      final stride = int.parse(match.group(1)!);
      final height = int.parse(match.group(2)!);
      expect(height, greaterThan(48));
      final next = latin1.decode(
        bytes.sublist(match.end + stride * height + 2),
      );
      expect(next, startsWith('TEXT 0,${height + 8 + 5},'));
    },
  );

  testWidgets('UTF-8 bitmap preview does not report decoding failure', (
    tester,
  ) async {
    final image = img.Image(width: 8, height: 1);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
    image.setPixelRgb(0, 0, 0, 0, 0);
    final generator = TscLabelGenerator(
      codec: utf8,
      config: const TscLabelConfiguration(printWidth: 100, labelLength: 100),
      commands: [TscBitmap(image: image)],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TscPreview(generator: generator)),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('BITMAP 0,0,1,1,0,<1 binary bytes>'),
      findsOneWidget,
    );
    expect(find.textContaining('Preview build failed'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
