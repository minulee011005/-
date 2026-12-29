import 'sheet_photo_base.dart';

/// 사진에서 읽은 줄들을 `[G]가사` 형식의 악보 글로 바꿔요.
///
/// 종이 악보는 코드 줄이 가사 줄 위에 따로 있어요. 코드 줄을 찾아서
/// 바로 아래 가사 줄과 짝짓고, 코드의 가로 위치에 있는 글자 앞에 코드를 끼워 넣어요.
class SheetPhotoParser {
  static final _chord = RegExp(
    r'^[A-G][#b]?'
    r'(maj|min|dim|aug|sus|add|m|M)?\d{0,2}'
    r'(sus\d?|add\d{1,2}|dim|aug|maj\d?|M\d)?'
    r'([#b+\-]\d{1,2})?'
    r'(\((?:[#b+\-]?\d{1,2}|maj\d|sus\d)\))?'
    r'(/[A-G][#b]?)?$',
  );
  static final _hangul = RegExp(r'[가-힣]');

  /// 코드 이름처럼 생겼는지 (C, F#m7, Bb, Dsus4, G/B …).
  static bool isChord(String text) => _chord.hasMatch(text);

  /// 이 줄이 코드 줄이면 그 코드들, 아니면 null.
  static List<OcrWord>? chordsOf(OcrLine line) {
    final words = line.alt;
    if (words == null || words.isEmpty) return null;
    final chords = <OcrWord>[];
    final unsure = <OcrWord>[]; // C처럼 보이지만 확실하지 않은 것
    for (final w in words) {
      final first = w.first;
      final firstIsChord = first != null && isChord(first);
      if (isChord(w.text) && (w.confidence >= 30 || !firstIsChord)) {
        chords.add(w);
      } else if (firstIsChord) {
        // 다시 읽은 쪽이 틀렸거나 자신이 없고, 처음 읽은 쪽이 코드 이름이면 그쪽을 써요.
        chords.add(OcrWord(first, w.x0, w.x1, w.confidence));
      } else if (_looksLikeC(w.text) || (first != null && _looksLikeC(first))) {
        unsure.add(OcrWord('C', w.x0, w.x1, w.confidence));
      }
    }
    if (chords.isEmpty || chords.length * 2 < words.length) return null;
    // 한글이 많은 줄(짧은 가사)을 코드로 잘못 보지 않게, 확실히 읽힌 것만 믿어요.
    final letters = line.text.replaceAll(RegExp(r'\s'), '');
    final hangul = _hangul.allMatches(letters).length;
    if (letters.isNotEmpty && hangul / letters.length >= 0.5) {
      if (chords.any((c) => c.confidence < 60)) return null;
    }
    // 코드 줄인 게 확실하면, C를 ( 나 c 로 잘못 읽은 것도 C로 쳐요.
    return [...chords, ...unsure]..sort((a, b) => a.x0.compareTo(b.x0));
  }

  /// 글꼴에 따라 C 한 글자는 ( c © Cc 같은 글자로 잘못 읽히는 일이 많아요.
  static bool _looksLikeC(String text) =>
      text.isNotEmpty && text.length <= 3 && 'C(c©ㅇ[<€'.contains(text[0]);

  static String toSheet(OcrPage page) {
    final lines = [...page.lines]..sort((a, b) => a.y0.compareTo(b.y0));
    if (lines.isEmpty) return '';
    final heights = [for (final l in lines) l.height]..sort();
    final typical = heights[heights.length ~/ 2];

    final out = <String>[];
    OcrLine? previous;
    void add(String text, OcrLine first, OcrLine last) {
      // 줄 사이가 많이 떨어져 있으면 문단이 바뀐 거예요.
      if (previous != null && first.y0 - previous!.y1 > typical * 1.5) {
        out.add('');
      }
      out.add(text);
      previous = last;
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final chords = chordsOf(line);
      if (chords == null) {
        add(_clean(line.text), line, line);
        continue;
      }
      final next = i + 1 < lines.length ? lines[i + 1] : null;
      if (next != null &&
          chordsOf(next) == null &&
          next.y0 - line.y1 <= typical) {
        add(_merge(chords, next), line, next);
        i++;
      } else {
        add(chords.map((c) => '[${c.text}]').join(' '), line, line);
      }
    }
    return out.join('\n');
  }

  /// 가사에 섞이면 악보 형식이 깨지는 글자를 빼요.
  static String _clean(String text) => text
      .replaceAll(RegExp(r'[\[\]]'), '')
      .replaceFirst(RegExp(r'^\s*#+\s*'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// 글자 하나의 너비 (한글 한 글자를 1로).
  static double _width(String char) {
    if (char == ' ') return 0.3;
    final code = char.codeUnitAt(0);
    if (code < 0x80) {
      return RegExp(r'[A-Za-z0-9]').hasMatch(char) ? 0.55 : 0.3;
    }
    return 1;
  }

  /// 코드들을 가사 줄의 알맞은 글자 앞에 끼워 넣어요.
  static String _merge(List<OcrWord> chords, OcrLine lyricLine) {
    final lyric = _clean(lyricLine.text);
    if (lyric.isEmpty) return chords.map((c) => '[${c.text}]').join(' ');
    final chars = lyric.split('');
    var total = 0.0;
    for (final c in chars) {
      total += _width(c);
    }
    final unit = (lyricLine.x1 - lyricLine.x0) / total; // 한글 한 글자의 픽셀 너비

    // 코드마다 몇 번째 글자 앞인지 (가사 끝을 넘으면 chars.length)
    final at = <int, List<String>>{};
    for (final chord in chords) {
      // 코드 글자의 왼쪽 끝에서 조금 안쪽이 걸치는 글자
      final x = (chord.x0 - lyricLine.x0) / unit + 0.3;
      var index = chars.length;
      var edge = 0.0;
      for (var i = 0; i < chars.length; i++) {
        edge += _width(chars[i]);
        if (x < edge) {
          index = i;
          break;
        }
      }
      // 띄어쓰기 위에 걸리면 다음 글자 앞으로
      while (index < chars.length && chars[index] == ' ') {
        index++;
      }
      at.putIfAbsent(index, () => []).add(chord.text);
    }

    final buf = StringBuffer();
    for (var i = 0; i < chars.length; i++) {
      final here = at[i];
      if (here != null) buf.write(here.map((c) => '[$c]').join(' '));
      buf.write(chars[i]);
    }
    for (final c in at[chars.length] ?? const <String>[]) {
      buf.write(' [$c]');
    }
    return buf.toString();
  }
}
