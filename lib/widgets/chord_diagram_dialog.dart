import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/chord_database.dart';

Future<void> showChordDiagramDialog(
  BuildContext context, {
  required String chordName,
  ChordPosition? position,
  Color? accentColor,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _ChordDiagramSheet(
      chordName: chordName,
      position: position,
      accentColor: accentColor,
    ),
  );
}

class _ChordDiagramSheet extends StatefulWidget {
  final String chordName;
  final ChordPosition? position;
  final Color? accentColor;

  const _ChordDiagramSheet({
    required this.chordName,
    required this.position,
    this.accentColor,
  });

  @override
  State<_ChordDiagramSheet> createState() => _ChordDiagramSheetState();
}

class _ChordDiagramSheetState extends State<_ChordDiagramSheet> {
  int _selectedIndex = 0;

  List<ChordPosition> get _positions {
    final main = widget.position;
    if (main == null) return const [];
    return [main, ...main.alternates];
  }

  @override
  Widget build(BuildContext context) {
    final positions = _positions;
    final theme = Theme.of(context);
    final accent = widget.accentColor ?? theme.colorScheme.primary;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  widget.chordName,
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (positions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text(
                  'Fingering not available for this chord.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
              )
            else ...[
              Center(
                child: SizedBox(
                  width: 240,
                  height: 280,
                  child: CustomPaint(
                    painter: ChordDiagramPainter(
                      position: positions[_selectedIndex],
                      dotColor: accent,
                      lineColor: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
              if (positions.length > 1) ...[
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    for (var i = 0; i < positions.length; i++)
                      ChoiceChip(
                        label: Text(i == 0 ? 'Main' : 'Alt ${i}'),
                        selected: _selectedIndex == i,
                        onSelected: (_) =>
                            setState(() => _selectedIndex = i),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Frets: ${positions[_selectedIndex].frets.join(" ")}',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
              if (positions[_selectedIndex].baseFret > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Base fret: ${positions[_selectedIndex].baseFret}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              if (positions[_selectedIndex].fingers.isNotEmpty &&
                  positions[_selectedIndex].fingers.any((f) => f > 0))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Fingers: ${positions[_selectedIndex].fingers.join(" ")}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class ChordDiagramPainter extends CustomPainter {
  final ChordPosition position;
  final Color dotColor;
  final Color lineColor;

  ChordDiagramPainter({
    required this.position,
    required this.dotColor,
    required this.lineColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const stringCount = 6;
    const fretCount = 5;

    final padTop = 36.0;
    final padLeft = 40.0;
    final padRight = 16.0;
    final padBottom = 16.0;

    final gridW = size.width - padLeft - padRight;
    final gridH = size.height - padTop - padBottom;

    final stringSpacing = gridW / (stringCount - 1);
    final fretSpacing = gridH / fretCount;

    final thinPaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final thickPaint = Paint()
      ..color = lineColor
      ..strokeWidth = 4.0
      ..style = PaintingStyle.stroke;

    // Strings
    for (var i = 0; i < stringCount; i++) {
      final x = padLeft + i * stringSpacing;
      final paint = i == 0
          ? (Paint()
            ..color = lineColor
            ..strokeWidth = 2.5
            ..style = PaintingStyle.stroke)
          : thinPaint;
      canvas.drawLine(
        Offset(x, padTop),
        Offset(x, padTop + gridH),
        paint,
      );
    }

    // Frets
    for (var i = 0; i <= fretCount; i++) {
      final y = padTop + i * fretSpacing;
      canvas.drawLine(
        Offset(padLeft, y),
        Offset(padLeft + gridW, y),
        i == 0 ? thickPaint : thinPaint,
      );
    }

    // Fret numbers (left side, when baseFret > 1)
    if (position.baseFret > 1) {
      for (var i = 0; i < fretCount; i++) {
        final fretNum = position.baseFret + i;
        final y = padTop + i * fretSpacing + fretSpacing / 2;
        _drawText(
          canvas,
          '$fretNum',
          Offset(padLeft - 8, y),
          lineColor,
          12,
          align: _TextAlign.right,
        );
      }
    }

    // Notes
    for (var s = 0; s < stringCount; s++) {
      final fret = position.frets[s];
      final x = padLeft + s * stringSpacing;

      if (fret == -1) {
        final cy = padTop - 16;
        const r = 5.0;
        canvas.drawLine(
          Offset(x - r, cy - r),
          Offset(x + r, cy + r),
          Paint()
            ..color = lineColor
            ..strokeWidth = 2.0,
        );
        canvas.drawLine(
          Offset(x - r, cy + r),
          Offset(x + r, cy - r),
          Paint()
            ..color = lineColor
            ..strokeWidth = 2.0,
        );
      } else if (fret == 0) {
        final cy = padTop - 16;
        canvas.drawCircle(
          Offset(x, cy),
          5.0,
          Paint()
            ..color = lineColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
      } else {
        final relativeFret = fret - position.baseFret + 1;
        if (relativeFret >= 1 && relativeFret <= fretCount) {
          final cy = padTop + (relativeFret - 0.5) * fretSpacing;
          final radius = math.min(stringSpacing, fretSpacing) * 0.28;
          canvas.drawCircle(
            Offset(x, cy),
            radius,
            Paint()
              ..color = dotColor
              ..style = PaintingStyle.fill,
          );
          if (position.fingers.isNotEmpty && s < position.fingers.length) {
            final finger = position.fingers[s];
            if (finger > 0) {
              _drawText(canvas, '$finger', Offset(x, cy), Colors.white, 12);
            }
          }
        }
      }
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset center,
    Color color,
    double fontSize, {
    _TextAlign align = _TextAlign.center,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    tp.layout();
    final Offset offset;
    switch (align) {
      case _TextAlign.right:
        offset = Offset(center.dx - tp.width, center.dy - tp.height / 2);
        break;
      case _TextAlign.center:
      default:
        offset = Offset(
          center.dx - tp.width / 2,
          center.dy - tp.height / 2,
        );
        break;
    }
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant ChordDiagramPainter oldDelegate) {
    return oldDelegate.position != position ||
        oldDelegate.dotColor != dotColor ||
        oldDelegate.lineColor != lineColor;
  }
}

enum _TextAlign { left, center, right }
