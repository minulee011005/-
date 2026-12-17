import 'chord_sheet_parser.dart';
import 'chord_transposer.dart';

/// 악보의 코드들을 보고 곡의 키를 추측해요.
///
/// 12개 장조마다 "그 키에서 자연스럽게 나오는 코드(다이아토닉 코드)"가
/// 얼마나 많이 나오는지 점수를 매기고, 첫 코드·마지막 코드가 그 키의
/// 으뜸화음이면 점수를 더 줘요. 단조로 시작하고 끝나는 곡은 단조 키(예: Am)로.
class KeyDetector {
  // 장조 기준 음정 → 그 자리 코드가 장(true)/단(false)
  static const _major = {
    0: true,
    2: false,
    4: false,
    5: true,
    7: true,
    9: false,
  };

  static String detect(String sheet) {
    final chords = <(int, bool)>[]; // (근음, 단조인지)
    for (final line in ChordSheetParser.parse(sheet)) {
      if (line is! LyricLine) continue;
      for (final seg in line.segments) {
        final c = seg.chord;
        if (c == null || c.isEmpty) continue;
        final parsed = _parse(c);
        if (parsed != null) chords.add(parsed);
      }
    }
    if (chords.isEmpty) return 'C';

    var bestKey = 0;
    var bestScore = double.negativeInfinity;
    for (var key = 0; key < 12; key++) {
      var score = 0.0;
      for (final (root, minor) in chords) {
        final degree = (root - key) % 12;
        final expected = _major[degree];
        if (expected == null) {
          score -= 1;
        } else if (expected == !minor) {
          score += degree == 0 ? 1.5 : 1;
        } else {
          score += 0.2;
        }
      }
      final (lastRoot, lastMinor) = chords.last;
      final (firstRoot, firstMinor) = chords.first;
      if (lastRoot == key && !lastMinor) score += 3;
      if (firstRoot == key && !firstMinor) score += 2;
      // 단조 곡: 나란한조 단조(6도)로 시작/끝
      final rel = (key + 9) % 12;
      if (lastRoot == rel && lastMinor) score += 2;
      if (firstRoot == rel && firstMinor) score += 1;
      if (score > bestScore) {
        bestScore = score;
        bestKey = key;
      }
    }

    final (lastRoot, lastMinor) = chords.last;
    final (firstRoot, firstMinor) = chords.first;
    final rel = (bestKey + 9) % 12;
    final isMinorSong =
        lastMinor && lastRoot == rel && firstMinor && firstRoot == rel;
    final name = ChordTransposer.transposeKey('C', bestKey);
    return isMinorSong ? '${ChordTransposer.transposeKey('C', rel)}m' : name;
  }

  static (int, bool)? _parse(String chord) {
    final main = chord.split('(').first.split('/').first.trim();
    final m = RegExp(r'^([A-G][#b]?)(.*)$').firstMatch(main);
    if (m == null) return null;
    final root = ChordTransposer.noteIndex(m.group(1)!);
    if (root == null) return null;
    final q = m.group(2)!;
    final minor = q.startsWith('m') && !q.startsWith('maj');
    return (root, minor);
  }
}
