import 'package:material_ui/material_ui.dart';

import '../chord/chord_shapes.dart';

/// 기타 코드 운지 그림 (세로 6줄, 가로 프렛).
class ChordDiagram extends StatelessWidget {
  const ChordDiagram(
      {super.key, required this.chord, this.width = 64, this.showName = true});

  final String chord;
  final double width;

  /// 그림 위에 코드 이름을 쓸지.
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shape = ChordShapes.lookup(chord);
    final height = width * 1.25;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showName) ...[
          Text(chord,
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: width * 0.22,
                  color: scheme.primary)),
          SizedBox(height: width * 0.04),
        ],
        SizedBox(
          width: width,
          height: height,
          child: shape == null
              ? Center(
                  child: Text('운지\n준비 중',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: width * 0.15,
                          color: scheme.onSurfaceVariant)))
              : CustomPaint(
                  painter: _DiagramPainter(
                    shape: shape,
                    ink: scheme.onSurface,
                    dot: scheme.primary,
                  ),
                ),
        ),
      ],
    );
  }
}

class _DiagramPainter extends CustomPainter {
  _DiagramPainter({required this.shape, required this.ink, required this.dot});

  final ChordShape shape;
  final Color ink;
  final Color dot;

  static const _fretCount = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final pressed = shape.frets.where((f) => f > 0);
    final maxFret = pressed.isEmpty ? 0 : pressed.reduce((a, b) => a > b ? a : b);
    final minFret = pressed.isEmpty ? 1 : pressed.reduce((a, b) => a < b ? a : b);
    final startFret = maxFret <= _fretCount ? 1 : minFret;

    final left = size.width * 0.2;
    final right = size.width * 0.94;
    final top = size.height * 0.16;
    final bottom = size.height * 0.98;
    final stringGap = (right - left) / 5;
    final fretGap = (bottom - top) / _fretCount;
    final line = Paint()
      ..color = ink.withValues(alpha: 0.7)
      ..strokeWidth = 1;

    // 프렛(가로줄)
    for (var i = 0; i <= _fretCount; i++) {
      final y = top + fretGap * i;
      canvas.drawLine(Offset(left, y), Offset(right, y),
          i == 0 && startFret == 1 ? (Paint()..color = ink..strokeWidth = 3.5) : line);
    }
    // 줄(세로줄)
    for (var s = 0; s < 6; s++) {
      final x = left + stringGap * s;
      canvas.drawLine(Offset(x, top), Offset(x, bottom), line);
    }
    // 시작 프렛 번호
    if (startFret > 1) {
      _text(canvas, '${startFret}fr', Offset(left * 0.45, top + fretGap / 2),
          size.width * 0.13, ink);
    }

    final dotPaint = Paint()..color = dot;
    final r = stringGap * 0.38;

    // 바레
    final barre = shape.barre;
    if (barre != null) {
      final strings = [
        for (var s = 0; s < 6; s++)
          if (shape.frets[s] == barre) s
      ];
      if (strings.length >= 2) {
        final y = top + fretGap * (barre - startFret + 0.5);
        canvas.drawRRect(
          RRect.fromLTRBR(left + stringGap * strings.first - r, y - r,
              left + stringGap * strings.last + r, y + r, Radius.circular(r)),
          dotPaint,
        );
      }
    }

    for (var s = 0; s < 6; s++) {
      final f = shape.frets[s];
      final x = left + stringGap * s;
      if (f < 0) {
        _text(canvas, '×', Offset(x, top * 0.45), size.width * 0.15, ink);
      } else if (f == 0) {
        canvas.drawCircle(
            Offset(x, top * 0.5),
            r * 0.75,
            Paint()
              ..color = ink
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2);
      } else {
        final y = top + fretGap * (f - startFret + 0.5);
        canvas.drawCircle(Offset(x, y), r, dotPaint);
      }
    }
  }

  void _text(Canvas canvas, String s, Offset center, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: size, color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_DiagramPainter old) =>
      old.shape != shape || old.ink != ink || old.dot != dot;
}

/// 코드를 눌렀을 때 아래에서 올라오는 큰 운지 그림.
void showChordDiagramSheet(BuildContext context, String chord) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ChordDiagram(chord: chord, width: 130),
          const SizedBox(height: 12),
          const Text('● 누르는 곳   ○ 그냥 치는 줄   × 치지 않는 줄',
              style: TextStyle(fontSize: 13)),
        ],
      ),
    ),
  );
}
