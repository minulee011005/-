import 'chord_shapes.dart';
import 'chord_transposer.dart';

/// 카포를 어느 칸에 두었을 때 곡의 코드가 어떤 모양이 되는지.
class CapoOption {
  const CapoOption({
    required this.capo,
    required this.barres,
    required this.barreChords,
  });

  /// 카포 위치 (0이면 카포 없음).
  final int capo;

  /// 바레 코드(검지로 여러 줄을 한 번에 누르는 코드)를 쳐야 하는 횟수.
  final int barres;

  /// 그 바레 코드들의 이름 (자주 나오는 것부터).
  final List<String> barreChords;
}

/// 같은 소리를 더 쉬운 운지로 칠 수 있는 카포 위치를 찾아요.
///
/// 카포를 옮기면 코드 모양이 그만큼 바뀌고 소리는 그대로예요. 초보자에게 가장 어려운
/// 것이 바레 코드(F, Bm 같은 것)라서, 바레 코드를 쳐야 하는 횟수가 가장 적은 자리를 골라요.
class CapoAdvisor {
  static const maxCapo = 7;

  /// 이만큼은 줄어야 권해요 (한두 번 덜 치자고 카포를 옮기라고 하지 않아요).
  static const minSaved = 2;

  /// [chords]: 악보에 적힌 코드들 (나오는 순서대로 전부, 쉬는 칸은 빼고).
  /// [key]: 악보에 적힌 코드 기준의 키. [shift]: 카포가 0일 때 악보의 코드를 화면의
  /// 운지 모양으로 옮기는 반음 수 (곡의 카포 + 키 바꾸기).
  static CapoOption at(
    int capo,
    List<String> chords, {
    required String key,
    required int shift,
  }) {
    final semitones = shift - capo;
    final useFlats = ChordTransposer.usesFlats(
      ChordTransposer.transposeKey(key, semitones),
    );
    final barre = <String, int>{};
    for (final chord in chords) {
      final shown = ChordTransposer.transposeChord(
        chord,
        semitones,
        useFlats: useFlats,
      );
      // 운지를 모르는 코드는 카포를 어디에 두어도 모르니까 세지 않아요.
      if (ChordShapes.lookup(shown)?.barre != null) {
        barre[shown] = (barre[shown] ?? 0) + 1;
      }
    }
    final names = barre.keys.toList()
      ..sort((a, b) => barre[b]!.compareTo(barre[a]!));
    return CapoOption(
      capo: capo,
      barres: barre.values.fold(0, (a, b) => a + b),
      barreChords: names,
    );
  }

  /// 지금 카포([current])보다 확실히 쉬운 자리가 있으면 그 자리. 없으면 null.
  ///
  /// 바레 코드를 쳐야 하는 횟수가 가장 적은 자리를 고르고, 같으면 카포가 낮은 쪽
  /// (높은 자리는 줄이 짧아져서 소리가 얇아져요).
  static CapoOption? better(
    List<String> chords, {
    required String key,
    required int shift,
    required int current,
  }) {
    if (chords.isEmpty) return null;
    final now = at(current, chords, key: key, shift: shift);
    CapoOption? best;
    for (var capo = 0; capo <= maxCapo; capo++) {
      if (capo == current) continue;
      final option = at(capo, chords, key: key, shift: shift);
      if (now.barres - option.barres < minSaved) continue;
      if (best == null || option.barres < best.barres) best = option;
    }
    return best;
  }

  /// 권하는 말. 예: "카포를 3번 칸에 두면 바레 코드를 12번 → 2번만 쳐요"
  static String describe(CapoOption now, CapoOption better) {
    final where = better.capo == 0 ? '카포를 빼면' : '카포를 ${better.capo}번 칸에 두면';
    return better.barres == 0
        ? '$where 바레 코드 없이 칠 수 있어요 (지금은 ${now.barres}번)'
        : '$where 바레 코드를 ${now.barres}번 → ${better.barres}번만 쳐요';
  }
}
