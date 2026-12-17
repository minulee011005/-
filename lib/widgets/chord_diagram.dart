import 'package:material_ui/material_ui.dart';

import '../chord/chord_shapes.dart';

/// 기타 코드 운지 그림 (세로 6줄, 가로 프렛).
class ChordDiagram extends StatelessWidget {
  const ChordDiagram({
    super.key,
    required this.chord,
    this.width = 64,
    this.showName = true,
  });

  final String chord;
  final double width;

  /// 그림 위에 코드 이름을 쓸지.
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shape = ChordShapes.lookup(chord);
    final height = width * 0.8;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showName) ...[
          Text(
            chord,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: width * 0.22,
              color: scheme.primary,
            ),
          ),
          SizedBox(height: width * 0.04),
        ],
        SizedBox(
          width: width,
          height: height,
          child: shape == null
              ? Center(
                  child: Text(
                    '운지\n준비 중',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: width * 0.15,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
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

  /// 가로 방향: 왼쪽이 너트(헤드 쪽), 오른쪽으로 갈수록 높은 프렛.
  /// 위에서부터 1번줄(가장 얇은 줄) → 6번줄(가장 굵은 줄), 타브 악보와 같은 순서예요.
  @override
  void paint(Canvas canvas, Size size) {
    final pressed = shape.frets.where((f) => f > 0);
    final maxFret = pressed.isEmpty
        ? 0
        : pressed.reduce((a, b) => a > b ? a : b);
    final minFret = pressed.isEmpty
        ? 1
        : pressed.reduce((a, b) => a < b ? a : b);
    final startFret = maxFret <= _fretCount ? 1 : minFret;

    final left = size.width * 0.14;
    final right = size.width * 0.98;
    final top = size.height * 0.06;
    final bottom = size.height * (startFret > 1 ? 0.74 : 0.94);
    final fretGap = (right - left) / _fretCount;
    final stringGap = (bottom - top) / 5;
    final line = Paint()
      ..color = ink.withValues(alpha: 0.7)
      ..strokeWidth = 1;

    // 프렛(세로줄). 첫 줄이 너트면 굵게.
    for (var i = 0; i <= _fretCount; i++) {
      final x = left + fretGap * i;
      canvas.drawLine(
        Offset(x, top),
        Offset(x, bottom),
        i == 0 && startFret == 1
            ? (Paint()
                ..color = ink
                ..strokeWidth = 3.5)
            : line,
      );
    }
    // 줄(가로줄). 위가 1번줄.
    double yOf(int stringIndex) => top + stringGap * (5 - stringIndex);
    for (var s = 0; s < 6; s++) {
      canvas.drawLine(Offset(left, yOf(s)), Offset(right, yOf(s)), line);
    }
    // 시작 프렛 번호 (아래쪽)
    if (startFret > 1) {
      // 숫자는 크고 아주 굵게, 'fr'은 작게. 바레(주황 기둥) 끝보다 아래에 둬요.
      const labelInk = Color(0xFF111111);
      final tp = TextPainter(
        text: TextSpan(
          children: [
            TextSpan(
              text: '$startFret',
              style: TextStyle(
                fontSize: size.height * 0.22,
                fontWeight: FontWeight.w900,
                color: labelInk,
                height: 1,
              ),
            ),
            TextSpan(
              text: 'fr',
              style: TextStyle(
                fontSize: size.height * 0.15,
                fontWeight: FontWeight.w700,
                color: labelInk,
                height: 1,
              ),
            ),
          ],
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final barreEnd = bottom + (bottom - top) / 5 * 0.4;
      tp.paint(
        canvas,
        Offset(
          left + fretGap / 2 - tp.width / 2,
          barreEnd + (size.height - barreEnd - tp.height) / 2 + 1,
        ),
      );
    }

    final dotPaint = Paint()..color = dot;
    final r = stringGap * 0.4;

    // 바레
    final barre = shape.barre;
    if (barre != null) {
      final strings = [
        for (var s = 0; s < 6; s++)
          if (shape.frets[s] == barre) s,
      ];
      if (strings.length >= 2) {
        final x = left + fretGap * (barre - startFret + 0.5);
        canvas.drawRRect(
          RRect.fromLTRBR(
            x - r,
            yOf(strings.last) - r,
            x + r,
            yOf(strings.first) + r,
            Radius.circular(r),
          ),
          dotPaint,
        );
      }
    }

    for (var s = 0; s < 6; s++) {
      final f = shape.frets[s];
      final y = yOf(s);
      if (f < 0) {
        _text(canvas, '×', Offset(left * 0.45, y), stringGap * 1.1, ink);
      } else if (f == 0) {
        canvas.drawCircle(
          Offset(left * 0.45, y),
          r * 0.75,
          Paint()
            ..color = ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      } else {
        final x = left + fretGap * (f - startFret + 0.5);
        canvas.drawCircle(Offset(x, y), r, dotPaint);
      }
    }
  }

  void _text(
    Canvas canvas,
    String s,
    Offset center,
    double size,
    Color color, {
    FontWeight? weight,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontSize: size, color: color, fontWeight: weight),
      ),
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
          ChordDiagram(chord: chord, width: 170),
          const SizedBox(height: 12),
          const Text(
            '왼쪽이 헤드(너트) 쪽, 위가 1번줄(가는 줄)이에요\n● 누르는 곳   ○ 그냥 치는 줄   × 치지 않는 줄',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13),
          ),
        ],
      ),
    ),
  );
}
