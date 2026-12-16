/// 코드 악보 글자를 화면에 그리기 좋은 형태로 바꿔요.
///
/// 악보 쓰는 법 (나중에 관리자 화면에서 이렇게 입력하면 돼요):
/// - 코드는 가사 바로 앞에 대괄호로: `[G]아리랑 [C]아리랑`
/// - `#`으로 시작하는 줄은 구간 이름: `# 1절`, `# 후렴`
/// - 빈 줄은 문단 사이 간격
/// - 코드만 있는 줄(전주 등)도 가능: `[G] [C] [D] [G]`
library;

sealed class SheetLine {
  const SheetLine();
}

/// 구간 이름 (예: 1절, 후렴).
class SectionLine extends SheetLine {
  const SectionLine(this.label);
  final String label;
}

/// 빈 줄.
class BlankLine extends SheetLine {
  const BlankLine();
}

/// 코드 + 가사가 있는 줄.
class LyricLine extends SheetLine {
  const LyricLine(this.segments);
  final List<ChordSegment> segments;
}

/// 코드 하나와 그 아래 가사 조각. 코드가 없으면 [chord]는 null.
class ChordSegment {
  const ChordSegment(this.chord, this.lyric);
  final String? chord;
  final String lyric;

  @override
  bool operator ==(Object other) =>
      other is ChordSegment && other.chord == chord && other.lyric == lyric;

  @override
  int get hashCode => Object.hash(chord, lyric);

  @override
  String toString() => 'ChordSegment($chord, "$lyric")';
}

class ChordSheetParser {
  static final _chordPattern = RegExp(r'\[([^\]]*)\]');

  static List<SheetLine> parse(String sheet) {
    final lines = <SheetLine>[];
    for (final raw in sheet.replaceAll('\r\n', '\n').split('\n')) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        lines.add(const BlankLine());
      } else if (line.trimLeft().startsWith('#')) {
        lines.add(SectionLine(line.trimLeft().substring(1).trim()));
      } else {
        lines.add(LyricLine(parseLine(line)));
      }
    }
    return lines;
  }

  static List<ChordSegment> parseLine(String line) {
    final segments = <ChordSegment>[];
    var pos = 0;
    String? pendingChord;
    for (final m in _chordPattern.allMatches(line)) {
      final text = line.substring(pos, m.start);
      if (text.isNotEmpty || pendingChord != null) {
        segments.add(ChordSegment(pendingChord, text));
      }
      pendingChord = m.group(1)!.trim();
      pos = m.end;
    }
    final rest = line.substring(pos);
    if (rest.isNotEmpty || pendingChord != null) {
      segments.add(ChordSegment(pendingChord, rest));
    }
    return segments;
  }
}
