import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/chord_database.dart';

Future<void> showChordDiagramDialog(
  BuildContext context, {
  required String chordName,
  ChordPosition? position,
}) {
  return showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        chordName,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      content: position == null
          ? const Text('Fingering not available for this chord.')
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 220,
                  height: 260,
                  child: CustomPaint(
                    painter: ChordDiagramPainter(position: position),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Frets: ${position.frets.join(' ')}',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                if (position.baseFret > 1) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Base fret: ${position.baseFret}',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
                if (position.fingers.isNotEmpty &&
                    position.fingers.any((f) => f > 0)) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Fingers: ${position.fingers.join(' ')}',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

class ChordDiagramPainter extends CustomPainter {
  final ChordPosition position;

  ChordDiagramPainter({required this.position});

  @override
  void paint(Canvas canvas, Size size) {
    final lineColor = Colors.grey.shade800;
    final dotColor = Colors.green.shade600;

    final padTop = 32.0;
    final padLeft = 36.0;
    final padRight = 14.0;
    final padBottom = 14.0;

    final gridW = size.width - padLeft - padRight;
    final gridH = size.height - padTop - padBottom;

    const stringCount = 6;
    const fretCount = 5;

    final stringSpacing = gridW / (stringCount - 1);
    final fretSpacing = gridH / fretCount;

    final linePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke;

    final thickPaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0;

    final thinPaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    // Vertical strings
    for (var i = 0; i < stringCount; i++) {
      final x = padLeft + i * stringSpacing;
      canvas.drawLine(
        Offset(x, padTop),
        Offset(x, padTop + gridH),
        i == 0 ? thickPaint : thinPaint,
      );
    }

    // Horizontal frets
    for (var i = 0; i <= fretCount; i++) {
      final y = padTop + i * fretSpacing;
      canvas.drawLine(
        Offset(padLeft, y),
        Offset(padLeft + gridW, y),
        i == 0 ? thickPaint : linePaint..strokeWidth = 2.0,
      );
    }

    // Notes
    for (var s = 0; s < stringCount; s++) {
      final fret = position.frets[s];
      final x = padLeft + s * stringSpacing;

      if (fret == -1) {
        // Mute X
        final cx = x;
        final cy = padTop - 16;
        const r = 5.0;
        final crossPaint = Paint()
          ..color = lineColor
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke;
        canvas.drawLine(
            Offset(cx - r, cy - r), Offset(cx + r, cy + r), crossPaint);
        canvas.drawLine(
            Offset(cx - r, cy + r), Offset(cx + r, cy - r), crossPaint);
      } else if (fret == 0) {
        // Open string circle
        final cx = x;
        final cy = padTop - 16;
        final circlePaint = Paint()
          ..color = lineColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5;
        canvas.drawCircle(Offset(cx, cy), 5.0, circlePaint);
      } else {
        final relativeFret = fret - position.baseFret + 1;
        if (relativeFret >= 1 && relativeFret <= fretCount) {
          final cy = padTop + (relativeFret - 0.5) * fretSpacing;
          final radius = math.min(stringSpacing, fretSpacing) * 0.28;
          final dotPaint = Paint()
            ..color = dotColor
            ..style = PaintingStyle.fill;
          canvas.drawCircle(Offset(x, cy), radius, dotPaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant ChordDiagramPainter oldDelegate) {
    return oldDelegate.position != position;
  }
}
