import 'package:flutter/material.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter_tsc_utils/flutter_tsc_utils.dart';

import 'lab_samples.dart';

class PrintLabPage extends StatefulWidget {
  const PrintLabPage({super.key, this.legacyBuilder});
  final WidgetBuilder? legacyBuilder;
  @override
  State<PrintLabPage> createState() => _PrintLabPageState();
}

class _PrintLabPageState extends State<PrintLabPage> {
  final _canvasKey = GlobalKey();
  TscLabSample _sample = TscLabSample.delivery;
  int _dpi = 203;
  TscMedia _media = TscMedia.gap;
  bool _invert = false;
  bool _busy = false;
  String? _status;
  late TscVirtualPrint _result = _build();

  TscVirtualPrint _build() {
    final (width, height) = _sample.dimensions;
    final profile = _dpi == 203
        ? TscPrinterProfile.standard203(
            widthMm: width,
            heightMm: height,
            media: _media,
            bitmapInverted: _invert,
          )
        : TscPrinterProfile.standard300(
            widthMm: width,
            heightMm: height,
            media: _media,
            bitmapInverted: _invert,
          );
    final bytes = buildLabSample(_sample, profile).build();
    return TscVirtualPrinter.inspect(
      bytes,
      profile: profile,
      assumedBytesPerSecond: 4096,
    );
  }

  void _rebuild(VoidCallback update) {
    if (_busy) return;
    setState(() {
      update();
      _result = _build();
      _status = null;
    });
  }

  Future<void> _export(bool pdf) async {
    if (_busy || !_result.canExport) return;
    final result = _result;
    final sample = _sample;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final png = await TscPreviewExport.png(result, _canvasKey);
      final bytes = pdf ? await TscPreviewExport.pdf(result, png) : png;
      if (!mounted) return;
      final path = await FileSaver.instance.saveFile(
        name: 'tsc-${sample.name}-${result.profile.dpi}dpi',
        bytes: bytes,
        fileExtension: pdf ? 'pdf' : 'png',
        mimeType: pdf ? MimeType.pdf : MimeType.png,
      );
      if (mounted) {
        setState(() {
          _status = 'Exported ${bytes.length} bytes. $path';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _status = 'Export failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('TSC Print Lab'),
      actions: [
        if (widget.legacyBuilder != null)
          TextButton(
            onPressed: _busy
                ? null
                : () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute(builder: widget.legacyBuilder!)),
            child: const Text('Legacy example'),
          ),
      ],
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Virtual printer — no hardware connected. Synthetic examples only.',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              DropdownButton<TscLabSample>(
                value: _sample,
                onChanged: _busy
                    ? null
                    : (v) {
                        if (v != null) _rebuild(() => _sample = v);
                      },
                items: TscLabSample.values
                    .map((v) => DropdownMenuItem(value: v, child: Text(v.name)))
                    .toList(),
              ),
              DropdownButton<int>(
                value: _dpi,
                onChanged: _busy
                    ? null
                    : (v) {
                        if (v != null) _rebuild(() => _dpi = v);
                      },
                items: const [
                  DropdownMenuItem(
                    value: 203,
                    child: Text('203 DPI · 8 dots/mm'),
                  ),
                  DropdownMenuItem(
                    value: 300,
                    child: Text('300 DPI · 12 dots/mm'),
                  ),
                ],
              ),
              DropdownButton<TscMedia>(
                value: _media,
                onChanged: _busy
                    ? null
                    : (v) {
                        if (v != null) _rebuild(() => _media = v);
                      },
                items: TscMedia.values
                    .map((v) => DropdownMenuItem(value: v, child: Text(v.name)))
                    .toList(),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Inverted bitmap polarity (calibrated printer only)',
            ),
            value: _invert,
            onChanged: _busy ? null : (v) => _rebuild(() => _invert = v),
          ),
          Text(
            '${_result.profile.widthMm} × ${_result.profile.heightMm} mm · ${_result.profile.widthDots} × ${_result.profile.heightDots} dots',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            children: [
              FilledButton.tonalIcon(
                onPressed: _busy || !_result.canExport
                    ? null
                    : () => _export(false),
                icon: const Icon(Icons.image),
                label: const Text('Export PNG'),
              ),
              FilledButton.tonalIcon(
                onPressed: _busy || !_result.canExport
                    ? null
                    : () => _export(true),
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text('Export PDF'),
              ),
            ],
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_status != null) Text(_status!),
          const SizedBox(height: 12),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: TscVirtualPreview(result: _result, canvasKey: _canvasKey),
            ),
          ),
        ],
      ),
    ),
  );
}
