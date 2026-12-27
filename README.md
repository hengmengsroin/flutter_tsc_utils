# flutter_tsc_utils

Utilities for generating TSC `TSPL` / `TSPL2` printer commands from Flutter and Dart.

This package is shaped after `flutter_esc_pos_utils`, but targets TSC label printers and produces TSPL command bytes instead of ESC/POS receipt data.

## Features

- Setup commands like `SIZE`, `GAP`, `DENSITY`, `DIRECTION`, `REFERENCE`, and `CLS`
- Drawing commands like `TEXT`, `BARCODE`, `QRCODE`, `BAR`, and `BOX`
- Richer label commands like `BLOCK`, `PDF417`, `DMATRIX`, `REVERSE`, `ERASE`, and `PUTBMP`
- The same drawing commands on the declarative `TscLabelGenerator`, including live preview
- Printer control commands like `SET PEEL`, `SET TEAR`, `SET CUTTER`, `SET PARTIAL_CUTTER`, `SET REWIND`, and `SET RIBBON`
- File and device commands like `DOWNLOAD`, `FILES`, `KILL`, `MOVE`, `FORMFEED`, `SELFTEST`, and immediate status/query bytes
- Bitmap rasterization for the `BITMAP` command
- Flutter-rendered `khmerText()` support for Khmer and other Unicode text that printer fonts do not handle well
- Layout helpers for sections, rows, anchors, and padding
- Image/logo fitting helpers for scaling and centering into label regions
- Input validation for common parameter ranges
- Chainable API plus raw command and raw byte hooks for unsupported TSPL features

## Usage

```dart
import 'package:flutter_tsc_utils/flutter_tsc_utils.dart';

Future<void> main() async {
  final generator = TscGenerator();

  generator
    ..size(const TscLabelSize(60, 40))
    ..gap(2, 0)
    ..density(8)
    ..direction(TscDirection.forward)
    ..setPeel(TscToggle.off)
    ..cls()
    ..text(20, 20, 'Hello TSC')
    ..block(
      20,
      50,
      300,
      80,
      'Multi-line text block',
      alignment: TscBlockAlignment.center,
    )
    ..barcode(20, 80, '123456789012')
    ..qrCode(20, 180, 'https://example.com')
    ..pdf417(20, 260, 300, 140, 'payload')
    ..print();

  final bytes = generator.build();
  // Send bytes over Bluetooth, USB, or TCP to the printer.
}
```

## Declarative Generator

If you prefer a `config + commands + await build()` flow, use `TscLabelGenerator`:

```dart
import 'package:flutter_tsc_utils/flutter_tsc_utils.dart';

final generator = TscLabelGenerator(
  config: const TscLabelConfiguration(
    printWidth: 406, // 2 inches at 203 DPI
    labelLength: 203, // 1 inch at 203 DPI
    printDensity: TscPrintDensity.d8,
  ),
  commands: const [
    TscText(x: 20, y: 20, text: 'Hello World!'),
    TscBarcode(
      x: 20,
      y: 60,
      height: 50,
      data: '12345',
      type: TscBarcodeType.code128,
      printInterpretationLine: true,
    ),
  ],
);

final tspl = await generator.build();
final bytes = await generator.buildBytes();
```

Printer setup and the remaining drawing commands use the same generator:

```dart
final generator = TscLabelGenerator(
  config: const TscLabelConfiguration(
    printWidth: 406,
    labelLength: 240,
    speed: 4,
    tear: TscToggle.on,
    cutter: TscCutterSetting.every(1),
  ),
  commands: const [
    TscBox(x: 8, y: 8, width: 390, height: 224, thickness: 2),
    TscBlock(
      x: 20,
      y: 20,
      width: 360,
      height: 48,
      text: 'Wrapped label text',
      alignment: TscBlockAlignment.center,
    ),
    TscPdf417(x: 20, y: 80, width: 220, height: 70, data: 'PDF417'),
    TscDataMatrix(x: 280, y: 80, width: 80, height: 80, data: 'DM'),
  ],
);
```

`media` defaults to gap sensing. Use `TscMedia.blackMark` for black-mark stock, which emits `BLINE`, or `TscMedia.continuous` for continuous media.

## Live Preview Widget

For a fast local preview in Flutter, wrap the same declarative generator in `TscPreview`:

```dart
class LabelPreviewScreen extends StatelessWidget {
  LabelPreviewScreen({super.key});

  final generator = TscLabelGenerator(
    config: const TscLabelConfiguration(
      printWidth: 406,
      labelLength: 203,
    ),
    commands: const [
      TscText(x: 20, y: 20, text: 'Hello World!'),
      TscBarcode(x: 20, y: 60, data: '12345'),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: TscPreview(generator: generator),
      ),
    );
  }
}
```

`TscPreview` rebuilds from the same `TscLabelGenerator`, renders an approximate local label view for common commands, and also shows the generated TSPL command text below it.

## Rich Layout API

For receipt-style labels, you can compose higher-level layout commands:

```dart
final generator = TscLabelGenerator(
  config: const TscLabelConfiguration(
    printWidth: 576,
    labelLength: 1200,
    printDensity: TscPrintDensity.d8,
  ),
  commands: const [
    TscText(x: 0, y: 30, text: 'RECEIPT', fontHeight: 50, fontWidth: 45),
    TscText(x: 0, y: 100, text: 'Receipt number: 117 - 44332'),
    TscText(x: 0, y: 130, text: 'Date of purchase: December 8, 2023'),
    TscGridRow(
      y: 200,
      children: [
        TscGridCol(
          width: 6,
          child: TscColumn(
            children: [
              TscText(text: 'Big Machinery, LLC', fontHeight: 25, fontWidth: 22),
              TscText(
                text: '3345, Diamond St, Orange City, ST 9987',
                fontHeight: 18,
                fontWidth: 16,
              ),
            ],
          ),
        ),
        TscGridCol(
          width: 6,
          child: TscColumn(
            children: [
              TscText(text: 'Bill To', fontHeight: 25, fontWidth: 22),
              TscText(text: 'Doe John', fontHeight: 18, fontWidth: 16),
            ],
          ),
        ),
      ],
    ),
    TscTable(
      y: 360,
      columnWidths: [6, 2, 2, 2],
      borderThickness: 2,
      cellPadding: 6,
      headers: [
        TscTableHeader('Item'),
        TscTableHeader('Qty', alignment: TscAlignment.center),
        TscTableHeader('Unit', alignment: TscAlignment.center),
        TscTableHeader('Total', alignment: TscAlignment.center),
      ],
      data: [
        ['Fuel Plastic Jug (10 gal)', '01', '\$34.00', '\$34.00'],
        ['Gas Hose (5 feet)', '01', '\$15.00', '\$15.00'],
        ['Aluminum Screw (4 in)', '100', '\$0.87', '\$87.00'],
      ],
      dataFontHeight: 18,
      dataFontWidth: 16,
    ),
    TscSeparator(y: 685, thickness: 2, paddingLeft: 50, paddingRight: 50),
    TscText(x: 50, y: 710, text: 'Total: \$152.32', fontHeight: 26, fontWidth: 24),
    TscText(
      y: 785,
      text: 'Scan for digital receipt:',
      alignment: TscAlignment.center,
    ),
    TscQrCode(
      y: 815,
      data: 'https://receipt.example.com/117-44332',
      alignment: TscAlignment.center,
    ),
  ],
);

final tspl = await generator.build();
```

You can also use the higher-level receipt helpers when you want a cleaner totals or address section API:

```dart
final generator = TscLabelGenerator(
  config: const TscLabelConfiguration(
    printWidth: 400,
    labelLength: 700,
  ),
  commands: const [
    TscReceiptSection(
      y: 40,
      title: 'Bill To',
      lines: ['Doe John', '3345 Diamond St'],
    ),
    TscReceiptTotals(
      y: 300,
      x: 40,
      width: 320,
      lines: [
        TscReceiptTotalLine(label: 'Subtotal', value: '\$136.00'),
        TscReceiptTotalLine(label: 'Tax (12%)', value: '\$16.32'),
        TscReceiptTotalLine(
          label: 'Total',
          value: '\$152.32',
          fontHeight: 24,
          fontWidth: 22,
          emphasis: true,
        ),
      ],
    ),
  ],
);
```

## Preview Service Note

`Labelary` is a ZPL renderer, so it cannot render this package's TSC `TSPL/TSPL2` output directly. This package therefore provides a local `TscPreview` widget instead of a misleading `LabelaryService` wrapper for TSPL.

## Khmer Text

For Khmer, the safest path is rendering text with Flutter and printing it as a bitmap:

```dart
import 'package:flutter/painting.dart';
import 'package:flutter_tsc_utils/flutter_tsc_utils.dart';

Future<void> printKhmer() async {
  final generator = TscGenerator()
    ..size(const TscLabelSize(60, 40))
    ..gap(2, 0)
    ..cls();

  await generator.khmerText(
    20,
    20,
    'សួស្តី​ពិភពលោក',
    options: const TscRenderedTextOptions(
      style: TextStyle(
        fontSize: 24,
        color: Color(0xFF000000),
        fontFamily: 'NotoSansKhmer',
      ),
      pixelRatio: 2,
      padding: 4,
    ),
  );

  generator.print();
}
```

## Publishing

Tags named `vX.Y.Z` publish that package version to pub.dev after CI passes. The tag must match the `version` in `pubspec.yaml`. For version `0.2.4`, push `v0.2.4`.

Turn this on once in the pub.dev package admin page, under Automated publishing from GitHub Actions:

- Repository: `hengmengsroin/flutter_tsc_utils`
- Tag pattern: `v{{version}}`

A brand-new package still needs its first version published with `flutter pub publish`. Later versions are published by the tag workflow. No long-lived pub.dev secret is stored in GitHub.

## Example App

A Flutter example app is included in [example/lib/main.dart](/Users/hengmengsroin/Documents/projects/flutter-plugins/flutter_tsc_utils/example/lib/main.dart). It provides:

- A declarative `TscLabelGenerator` demo
- A live `TscPreview` widget
- Receipt-style layout composition with text, barcode, QR, and rendered Khmer text

Run it with:

```bash
cd example
flutter pub get
flutter run
```

## Layout And Image Helpers

You can define label regions without hard-coding every coordinate:

```dart
final layout = TscLabelLayout(
  width: 600,
  height: 400,
  padding: const TscPadding.all(20),
);

final rows = layout.rows([60, 120, 140], spacing: 12);
final logoBox = layout.section(340, 20, 220, 220);
final centered = logoBox.anchor(120, 80, anchor: TscAnchor.center);
```

For logos or product images, fit them automatically into a target region:

```dart
generator.bitmapFitted(
  const TscRect(340, 20, 220, 220),
  logoImage,
  fit: TscImageFit.contain,
  anchor: TscAnchor.center,
);
```

## Notes

- TSC models vary a bit in supported commands, fonts, and barcode types.
- Layout commands like `SIZE` and `GAP` accept units, while object placement uses printer dots.
- `khmerText()` depends on a Khmer-capable Flutter font such as `NotoSansKhmer`.
- If you need a command that is not wrapped yet, use `rawCommand()` or `rawBytes()`.


### Calibrated physical labels and binary payloads

```dart
final label = TscLabelGenerator(
  config: const TscLabelConfiguration(
    printWidth: 80,
    labelLength: 140,
    unit: TscUnit.mm,
    dotsPerMillimeter: 8, // typical 203 dpi; use 12 for typical 300 dpi
  ),
  commands: const [TscText(x: 20, y: 20, text: 'Delivery')],
);
final bytes = await label.buildBytes(); // send bytes, not a decoded string
```

SIZE/GAP units are physical; drawing positions and declarative layout are printer dots.
Dot-based configurations are unchanged. Firmware/media tolerances require a physical calibration;
the preview is approximate for device-resident fonts, barcodes, rotation and printer-specific settings.
Binary `BITMAP` output uses the historical polarity by default. For a printer explicitly calibrated
to need the opposite polarity, pass `invert: true` to `bitmap`, `bitmapFitted`, `TscBitmap`
or `TscRenderedTextOptions`. This complements entire payload bytes, including stride padding.
Do not enable it globally without checking the target printer. `buildBytes()` is authoritative;
`build()` decodes using the selected codec and cannot represent arbitrary binary under UTF-8.
The command preview shows binary lengths, not executable commands hidden inside bitmap bytes.
Rendered text supports up to 16 million pixels to avoid unsafe allocations; invalid inputs throw
before appending commands. `rawCommand` remains an explicit escape hatch for trusted firmware commands.

### TSPL protocol corrections (0.3.0)

The [TSC TSPL/TSPL2 Programming Manual](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf) specifies TEXT/BARCODE center=2, right=3 (default left=0), and BLOCK alignment uses numeric tokens, not words. The fluent syntax now emits those values. Existing enum `value` fields remain unchanged for callers, while `wireValue` exposes corrected TSPL encoding; QR justification retains J1/J2/J3. BLOCK justified alignment throws instead of producing an unsupported command. Barcode human-readable values 1/2/3 refer to left/center/right, not above/below/both; use the new aliases. The legacy names still encode the same bytes. Explicit DRAM KILL omits the optional memory token. Standard `moveDownloadedFilesToFlash()` emits bare MOVE, a persistent-memory operation; legacy filename MOVE syntax remains available only for vendor-specific firmware and is not claimed to be standard. Do not automatically move printer memory or run diagnostic commands.

The command catalog reviewed includes media, size/spacing, speed/darkness, reference/shift, code page, feed/home, sound/cut, file/program operations, SET options, text/block, drawing/erase/reverse, barcode/QR/PDF417/Data Matrix, stored BMP, raster/fitted/rendered text, print and status queries. Syntax and ranges are firmware-dependent; the library does not claim every printer supports every optional feature. The virtual label canvas is illustrative (barcode/QR patterns are not scannable) and is not a hardware certification.
