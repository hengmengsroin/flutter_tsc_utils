import 'dart:convert';
import 'dart:typed_data';

/// Formats byte-framed TSPL for diagnostics. Binary payloads must not be split
/// by newline bytes inside raster data or interpreted as printer commands.
String formatTscCommandPreview(
  Uint8List bytes, {
  required Encoding codec,
  required String newLine,
}) {
  final delimiter = codec.encode(newLine);
  if (delimiter.isEmpty) return '<preview requires a non-empty line ending>';
  final output = StringBuffer();
  var cursor = 0;
  while (cursor < bytes.length) {
    if (output.length > 120000) {
      output.writeln('<preview truncated>');
      break;
    }
    final start = cursor;
    var lineEnd = cursor;
    while (lineEnd < bytes.length && !_matches(bytes, lineEnd, delimiter)) {
      lineEnd++;
      // A valid binary header fits this bounded scan; ordinary raw commands may
      // be longer but never need to allocate more than the display cap.
      if (lineEnd - start > 120000) break;
    }
    final prefixLength = (lineEnd - start).clamp(0, 512);
    final prefix = latin1.decode(bytes.sublist(start, start + prefixLength));
    final bitmap = RegExp(
      r'^BITMAP [-+]?\d+,[-+]?\d+,(\d+),(\d+),\d+,',
      caseSensitive: false,
    ).firstMatch(prefix);
    final download = RegExp(
      r'^DOWNLOAD (?:[FE],)?"(?:\\.|[^"\\])*",(\d+),',
      caseSensitive: false,
    ).firstMatch(prefix);
    final match = bitmap ?? download;
    if (match != null) {
      final payloadStart = start + match.end;
      final remaining = bytes.length - payloadStart;
      final first = int.tryParse(match.group(1)!);
      final second = bitmap == null ? 1 : int.tryParse(bitmap.group(2)!);
      if (first == null ||
          second == null ||
          first < 0 ||
          second <= 0 ||
          first > remaining ~/ second) {
        output.writeln('<truncated binary command>');
        break;
      }
      final count = first * second;
      if (count > remaining) {
        output.writeln('<truncated binary command>');
        break;
      }
      final payloadEnd = payloadStart + count;
      if (!_matches(bytes, payloadEnd, delimiter)) {
        output.writeln('<binary command missing line ending>');
        break;
      }
      output.writeln('${match.group(0)}<$count binary bytes>');
      cursor = payloadEnd + delimiter.length;
      continue;
    }
    if (lineEnd - start > 120000) {
      output.writeln('<preview truncated>');
      break;
    }
    if (lineEnd > start) {
      final lineBytes = bytes.sublist(start, lineEnd);
      final String line;
      try {
        line = codec.decode(lineBytes);
      } on FormatException {
        output.writeln('<${lineBytes.length} undecodable bytes>');
        cursor = lineEnd + delimiter.length;
        continue;
      }
      output.writeln(
        line.replaceAllMapped(
          RegExp(r'[\x00-\x1f\x7f]'),
          (m) =>
              '\\x${m.group(0)!.codeUnitAt(0).toRadixString(16).padLeft(2, '0')}',
        ),
      );
    }
    cursor = lineEnd + delimiter.length;
  }
  return output.toString().trimRight();
}

bool _matches(Uint8List bytes, int offset, List<int> delimiter) {
  if (offset + delimiter.length > bytes.length) return false;
  for (var i = 0; i < delimiter.length; i++) {
    if (bytes[offset + i] != delimiter[i]) return false;
  }
  return true;
}
