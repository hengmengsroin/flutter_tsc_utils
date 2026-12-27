import 'package:flutter_tsc_utils/flutter_tsc_utils.dart';
import 'package:image/image.dart' as img;

enum TscLabSample { invoice, delivery, prescription, product, calibration }

extension TscLabSampleGeometry on TscLabSample {
  (double, double) get dimensions => switch (this) {
    TscLabSample.invoice => (80, 100),
    TscLabSample.delivery => (80, 140),
    TscLabSample.prescription => (60, 40),
    TscLabSample.product => (50, 30),
    TscLabSample.calibration => (80, 80),
  };
}

/// Synthetic sample data only. No network, printer IO or real customer data.
TscGenerator buildLabSample(TscLabSample sample, TscPrinterProfile profile) {
  int d(num mm) => profile.mmToDots(mm);
  final g = profile.generator()
    ..box(
      d(1),
      d(1),
      profile.widthDots - d(1) - 1,
      profile.heightDots - d(1) - 1,
      thickness: 1,
    );
  void text(num x, num y, String text) =>
      g.text(d(x), d(y), text, style: const TscTextStyle(font: TscFont.font2));
  void barcode(num x, num y, String content, {num height = 10}) => g.barcode(
    d(x),
    d(y),
    content,
    height: d(height),
    narrow: d(.25).clamp(1, 10),
    wide: d(.25).clamp(1, 10),
    readable: TscReadable.hidden,
  );
  void qr(num x, num y, String content) {
    final cell = d(.5).clamp(1, 10);
    g.qrCode(
      d(x),
      d(y),
      content,
      cellWidth: TscQrCellWidth.values.firstWhere((v) => v.value == cell),
    );
  }

  switch (sample) {
    case TscLabSample.invoice:
      text(4, 4, 'THNAM DEMO PHARMACY');
      text(4, 10, 'INVOICE #INV-TEST');
      g.bar(d(4), d(17), d(72), 1);
      text(4, 20, 'Item       Qty   Amount');
      text(4, 27, 'Sample A    2    USD 4.00');
      text(4, 34, 'Sample B    1    USD 3.00');
      g.bar(d(4), d(42), d(72), 1);
      text(4, 46, 'TOTAL USD 7.00');
      barcode(4, 58, 'INV-TEST');
      qr(45, 58, 'INV-TEST');
      text(4, 86, 'Synthetic data only');
    case TscLabSample.delivery:
      text(4, 4, 'DELIVERY LABEL');
      text(4, 12, 'ORDER #DL-TEST');
      text(4, 24, 'To: Demo Customer');
      text(4, 32, 'Phone: 000 000 000');
      text(4, 40, 'Address: Sample Street');
      g.bar(d(4), d(50), d(72), 1);
      text(4, 55, 'Package: 1 of 1');
      qr(4, 70, 'DL-TEST');
      barcode(4, 100, 'DL-TEST', height: 14);
      text(4, 125, 'NOT A REAL SHIPMENT');
    case TscLabSample.prescription:
      text(3, 3, 'PRESCRIPTION SAMPLE');
      text(3, 9, 'Demo item only');
      text(3, 15, 'NOT FOR DISPENSING');
      barcode(3, 24, 'RX-TEST', height: 9);
    case TscLabSample.product:
      text(3, 3, 'DEMO PRODUCT');
      text(3, 10, 'SKU TEST-01');
      barcode(3, 17, 'TEST-01', height: 9);
    case TscLabSample.calibration:
      text(4, 3, 'CALIBRATION SAMPLE');
      g.bar(d(5), d(12), d(20), d(1));
      g.bar(d(5), d(12), d(1), d(20));
      g.box(d(30), d(12), d(50) - 1, d(32) - 1, thickness: 1);
      final raster = img.Image(width: d(15), height: d(20));
      img.fill(raster, color: img.ColorRgb8(255, 255, 255));
      for (var y = 0; y < raster.height; y++) {
        for (var x = 0; x < raster.width; x++) {
          if (x < d(5) ||
              y < d(3) ||
              ((x ~/ d(2) + y ~/ d(2)) % 2 == 0 && x > d(9))) {
            raster.setPixelRgb(x, y, 0, 0, 0);
          }
        }
      }
      g.bitmap(d(55), d(12), raster); // asymmetric visual polarity fixture
      text(5, 34, '20 mm reference');
      qr(4, 43, 'CAL-QR');
      barcode(30, 48, 'CAL-128');
      text(4, 68, 'Check scale and polarity');
  }
  return g..print();
}
