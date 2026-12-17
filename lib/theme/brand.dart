import 'package:material_ui/material_ui.dart';

/// 앱 아이콘에서 뽑은 여주린노 색.
class Brand {
  static const orange = Color(0xFFE0703A); // 기타 바디
  static const orangeDeep = Color(0xFFC85A26); // 글씨용 (조금 진하게)
  static const cream = Color(0xFFFFF3E4); // 테두리, 브릿지
  static const paper = Color(0xFFFFF9F2); // 화면 배경
  static const brown = Color(0xFF3B1A0C); // 울림구멍
  static const tortoise = Color(0xFF7A3514); // 픽가드

  static ThemeData theme() {
    final base = ColorScheme.fromSeed(seedColor: orange);
    final scheme = base.copyWith(
      primary: orangeDeep,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFFCE2CE),
      onPrimaryContainer: brown,
      secondary: tortoise,
      secondaryContainer: brown,
      onSecondaryContainer: cream,
      surface: paper,
      onSurface: const Color(0xFF2A140A),
      onSurfaceVariant: const Color(0xFF7A5A48),
      surfaceContainerHigh: const Color(0xFFFBEBDD),
      surfaceContainerHighest: const Color(0xFFF6E3D2),
      outlineVariant: const Color(0xFFEAD7C4),
    );
    return ThemeData(
      colorScheme: scheme,
      fontFamily: 'Pretendard',
      useMaterial3: true,
      scaffoldBackgroundColor: paper,
      appBarTheme: const AppBarTheme(
        backgroundColor: paper,
        surfaceTintColor: Colors.transparent,
        foregroundColor: brown,
      ),
      dividerTheme: const DividerThemeData(color: Color(0xFFEAD7C4)),
    );
  }
}

/// 앱 아이콘 (기타 + 음표) 그림.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.width = 48});
  final double width;

  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/icon/logo.png', width: width);
}

/// 곡 목록 앞에 붙는 작은 울림구멍 모양 배지.
class SoundholeBadge extends StatelessWidget {
  const SoundholeBadge({super.key, this.size = 44});
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _SoundholePainter());
}

class _SoundholePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = Brand.orange);
    canvas.drawCircle(
      c,
      r * 0.68,
      Paint()
        ..color = Brand.cream
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.14,
    );
    canvas.drawCircle(c, r * 0.58, Paint()..color = Brand.brown);
    final string = Paint()
      ..color = Brand.cream.withValues(alpha: 0.9)
      ..strokeWidth = r * 0.05
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 6; i++) {
      final dy = (i - 2.5) * r * 0.16;
      final half = r * (0.5 - (i - 2.5).abs() * 0.06);
      canvas.drawLine(c + Offset(-half, dy), c + Offset(half, dy), string);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// "여섯 개의 줄로 인생을 노래하다" — 여·줄·인·노 글자만 색을 입혀서 이름의 뜻이 보이게.
class Slogan extends StatelessWidget {
  const Slogan({super.key, this.fontSize = 13});
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text.rich(
      TextSpan(
        style: TextStyle(fontSize: fontSize, color: scheme.onSurfaceVariant),
        children: [
          for (final (text, key) in const [
            ('여', true),
            ('섯 개의 ', false),
            ('줄', true),
            ('로 ', false),
            ('인', true),
            ('생을 ', false),
            ('노', true),
            ('래하다', false),
          ])
            TextSpan(
              text: text,
              style: key
                  ? TextStyle(
                      color: scheme.primary,
                      fontWeight: FontWeight.bold,
                      fontSize: fontSize + 1,
                    )
                  : null,
            ),
        ],
      ),
    );
  }
}
