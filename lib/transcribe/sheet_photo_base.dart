import 'dart:convert';

/// 사진에서 읽은 낱말 하나와 가로 위치(픽셀).
class OcrWord {
  const OcrWord(
    this.text,
    this.x0,
    this.x1, [
    this.confidence = 100,
    this.first,
  ]);
  final String text;
  final double x0, x1;

  /// 얼마나 확실하게 읽었는지 (0~100).
  final double confidence;

  /// 다시 읽기 전에(한글+영문으로) 읽었던 글자. 없으면 null.
  final String? first;
}

/// 사진에서 읽은 글 한 줄.
class OcrLine {
  const OcrLine(this.text, this.x0, this.y0, this.x1, this.y1, [this.alt]);

  /// 한글+영문으로 읽은 글.
  final String text;
  final double x0, y0, x1, y1;

  /// 낱말마다 코드 글자만 허용해서 다시 읽은 것. 다시 읽지 않은 줄은 null.
  final List<OcrWord>? alt;

  double get height => y1 - y0;
}

/// 사진 한 장에서 읽은 줄들.
class OcrPage {
  const OcrPage(this.lines);
  final List<OcrLine> lines;

  /// web/sheet_photo.js 가 돌려준 JSON 글을 풀어요.
  factory OcrPage.fromJson(String json) {
    double number(Object? v) => (v as num).toDouble();
    final lines = (jsonDecode(json) as Map<String, dynamic>)['lines'] as List;
    return OcrPage([
      for (final l in lines.cast<Map<String, dynamic>>())
        OcrLine(
          l['text'] as String,
          number(l['x0']),
          number(l['y0']),
          number(l['x1']),
          number(l['y1']),
          l['alt'] == null
              ? null
              : [
                  for (final w
                      in (l['alt'] as List).cast<Map<String, dynamic>>())
                    OcrWord(
                      w['text'] as String,
                      number(w['x0']),
                      number(w['x1']),
                      number(w['confidence']),
                      w['first'] as String?,
                    ),
                ],
        ),
    ]);
  }
}

/// 사진을 읽는 동안 지금 하는 일.
enum SheetPhotoStage { preparing, reading, chords }

/// 사진을 골랐지만 읽을 수 없을 때 (그림 파일이 아니거나, 글자 읽기 도구를 못 받았을 때).
class SheetPhotoException implements Exception {
  const SheetPhotoException();
}
