import 'package:flutter/material.dart';
import 'package:portakal_flutter/portakal_flutter.dart' as pk;

import 'virtual_printer.dart';

/// A byte-derived preview; unlike the legacy declarative TscPreview, QR and
/// supported barcode patterns are real software-generated symbols.
class TscVirtualPreview extends StatelessWidget {
  const TscVirtualPreview({
    super.key,
    required this.result,
    this.canvasKey,
    this.showDiagnostics = true,
  });

  final TscVirtualPrint result;

  /// Optional capture key for export. Exact dot-size boundary, no metadata.
  final GlobalKey? canvasKey;
  final bool showDiagnostics;

  @override
  Widget build(BuildContext context) {
    final scene = result.scene;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (scene == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Text('Preview unavailable: see preflight diagnostics.'),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final available = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : 320.0;
              final targetWidth = available.clamp(
                1.0,
                scene.widthDots.toDouble(),
              );
              return Center(
                child: SizedBox(
                  width: targetWidth,
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: RepaintBoundary(
                      key: canvasKey,
                      child: SizedBox(
                        width: scene.widthDots.toDouble(),
                        height: scene.heightDots.toDouble(),
                        child: pk.LabelPreview.scene(
                          scene: scene,
                          showMeta: false,
                          backgroundColor: Colors.white,
                          canvasColor: Colors.white,
                          borderColor: Colors.transparent,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        if (showDiagnostics) ...[
          const SizedBox(height: 8),
          Text(
            '${result.byteLength} bytes • Software simulation, not physical acceptance',
          ),
          if (result.estimatedTransmissionSeconds != null)
            Text(
              'Estimated transfer: ${result.estimatedTransmissionSeconds!.toStringAsFixed(2)}s (assumed rate only)',
            ),
          for (final diagnostic in result.issues)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${diagnostic.severity.name.toUpperCase()}: ${diagnostic.message}',
                style: TextStyle(
                  color: diagnostic.severity == TscPreflightSeverity.error
                      ? Theme.of(context).colorScheme.error
                      : null,
                ),
              ),
            ),
        ],
      ],
    );
  }
}
