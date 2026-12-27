## 0.3.0

- Add a byte-derived virtual print preview and calibrated 203/300 DPI or custom head profiles, using Portakal 1.4.0 for bounded TSPL framing and real supported barcode/QR rendering. Structured preflight reports clipping, quiet-zone risks, unsupported/invalid commands, actual bytes and estimated transfer time.
- Add exact-dot PNG and calibrated physical-size PDF preview export, and a standalone Print Lab example with synthetic invoice, delivery, prescription, product and calibration templates. Legacy declarative preview remains available.

- Correct TSPL TEXT/BARCODE center/right wire values and BLOCK numeric alignment according to the TSC programming manual. Preserve legacy enum values as display/QR ordinals, reject unsupported justified BLOCK alignment, add correct readable-text aliases and explicit standard MOVE-to-flash. Fix explicit DRAM KILL framing. Native alignment output changes intentionally; calibrate on the target printer before upgrading.

- Fix declarative physical sizes: millimeter and inch labels now use calibrated printer dots for layout and preview, with configurable `dotsPerMillimeter` (default 8). Dot-based labels retain their dimensions.
- Fix rendered text overlap in column layouts: advance by the actual raster height, including wrapping, padding and pixel ratio. Release native painting resources and reject unreasonable raster allocations before creating them.
- Normalize higher bit-depth images and grayscale-plus-alpha onto 8-bit luminance and use the same threshold in the bitmap preview.
- Add opt-in `invert` to bitmap, fitted bitmap and rendered text commands for explicitly calibrated printers; retain existing byte polarity by default.
- Make virtual command preview byte-framed for BITMAP and DOWNLOAD payloads, including embedded line endings, without decoding binary as UTF-8 or displaying it as commands.
- Reject non-finite dimensions and invalid raw byte values, malformed code-page tokens and unsafe quoted command-control characters before appending a command.

## 0.2.7

- Corrected UPC-E and checksummed MSI barcode tokens to the TSPL names `UPCE`, `UPCE+2`, `UPCE+5`, and `MSIC`.
- Data Matrix row and column counts are now sent only as a pair. A lone column count is no longer emitted as the row count.
- Bitmap conversion blends transparent pixels onto white before thresholding, so a transparent logo background does not print as black.
- `khmerText` and `TscRenderedText` scale the rendered glyphs by `pixelRatio` instead of leaving them in the corner of a larger bitmap.
- Table cells keep explicit line breaks instead of joining those lines into one wrapped paragraph.

## 0.2.6

- Fixed table generation and preview when a data row has fewer cells than columns. Missing cells stay blank instead of throwing.
- Fixed image fitting when a `cover` image cannot be enlarged to fill the box, and when `none` places an image past the box edge.
- Escaped backslashes and replaced line breaks in quoted TSPL values so a label string cannot break the command stream.

## 0.2.5

- Added `TscMedia` so declarative labels can use gap, black-mark, or continuous sensing. Black-mark stock emits `BLINE` instead of `GAP`.

## 0.2.4

- Fixed declarative center and right alignment for `TscText`, `TscBarcode`, and `TscQrCode`. The generated x coordinate is now the printer anchor instead of a pre-shifted left edge that the printer aligns again.
- Table body cells now use each column header's alignment in both TSPL output and `TscPreview`.
- `TscPreview` treats an explicit x coordinate as that same alignment anchor.

## 0.2.3

- Added optional printer setup on `TscLabelConfiguration` for speed, offset, peel, tear, backfeed, ribbon, rewind, and cutter behavior.
- Added declarative drawing commands `TscBar`, `TscBox`, `TscBlock`, `TscErase`, `TscReverse`, `TscPdf417`, and `TscDataMatrix`.
- `TscPreview` now renders those drawing commands alongside the generated TSPL.

## 0.2.2

- Improved public API documentation coverage with Dartdoc comments across generator, declarative, enum, and options APIs.

## 0.2.1

- Improved `TscPreview` rendering on narrow layouts by keeping the label preview readable and allowing horizontal inspection for wider labels.
- Improved `TscPreview` text measurement and table wrapping so aligned text and wrapped content more closely match the Flutter-rendered preview.
- Added regression coverage for narrow preview layouts.

## 0.2.0

- Added a declarative `TscLabelGenerator` API with async `build()` and `buildBytes()` helpers.
- Added `TscLabelConfiguration` and `TscPrintDensity` for readable label setup in the declarative flow.
- Added reusable command objects including `TscText`, `TscBarcode`, `TscQrCode`, `TscBitmap`, `TscRenderedText`, and `TscRawCommand`.
- Added richer layout primitives including `TscColumn`, `TscGridRow`, `TscGridCol`, `TscTable`, `TscTableHeader`, and `TscSeparator`.
- Added receipt-oriented helpers `TscReceiptSection`, `TscReceiptTotals`, and `TscReceiptTotalLine`.
- Added automatic table cell wrapping with row height expansion for longer content.
- Added a local `TscPreview` widget that renders an approximate live label preview and TSPL command output for declarative generators, including richer layout commands.
- Updated the example app and package documentation to cover the new declarative, preview, and receipt-style APIs.

## 0.1.0

- Initial public release of `flutter_tsc_utils`.
- Added a chainable `TscGenerator` for generating TSPL/TSPL2 commands.
- Added label setup and printer control commands such as `SIZE`, `GAP`, `DENSITY`, `DIRECTION`, `SET PEEL`, `SET TEAR`, `SET CUTTER`, and `SET PARTIAL_CUTTER`.
- Added drawing and barcode commands including `TEXT`, `BLOCK`, `BARCODE`, `QRCODE`, `PDF417`, `DMATRIX`, `BAR`, `BOX`, `ERASE`, and `REVERSE`.
- Added bitmap printing support and Flutter-rendered `khmerText()` for Khmer and other unsupported printer-font text.
- Added tests and publish-ready package documentation.
