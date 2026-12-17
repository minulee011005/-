/// 코드 이름을 반음 단위로 올리고 내리는 도구.
class ChordTransposer {
  static const _sharpNames = [
    'C',
    'C#',
    'D',
    'D#',
    'E',
    'F',
    'F#',
    'G',
    'G#',
    'A',
    'A#',
    'B',
  ];
  static const _flatNames = [
    'C',
    'Db',
    'D',
    'Eb',
    'E',
    'F',
    'Gb',
    'G',
    'Ab',
    'A',
    'Bb',
    'B',
  ];

  /// 플랫(b)으로 적는 게 자연스러운 키들.
  static const _flatKeys = {
    'F', 'Bb', 'Eb', 'Ab', 'Db', 'Gb', //
    'Dm', 'Gm', 'Cm', 'Fm', 'Bbm', 'Ebm',
  };

  static final _rootPattern = RegExp(r'^([A-G])([#b♯♭]?)(.*)$');

  /// 음 이름('C', 'F#', 'Bb' 등)을 0~11 숫자로 바꿔요. 모르면 null.
  static int? noteIndex(String note) {
    final m = _rootPattern.firstMatch(note);
    if (m == null || m.group(3)!.isNotEmpty) return null;
    var i = _sharpNames.indexOf(m.group(1)!);
    final accidental = m.group(2)!;
    if (accidental == '#' || accidental == '♯') i += 1;
    if (accidental == 'b' || accidental == '♭') i -= 1;
    return i % 12;
  }

  /// 키 이름을 [semitones]만큼 옮겨요. 예: transposeKey('G', 2) == 'A'
  static String transposeKey(String key, int semitones) {
    final isMinor = key.endsWith('m');
    final root = isMinor ? key.substring(0, key.length - 1) : key;
    final i = noteIndex(root);
    if (i == null) return key;
    final n = (i + semitones) % 12;
    final suffix = isMinor ? 'm' : '';
    final sharp = '${_sharpNames[n]}$suffix';
    final flat = '${_flatNames[n]}$suffix';
    return _flatKeys.contains(flat) ? flat : sharp;
  }

  /// 해당 키가 플랫 표기를 쓰는지.
  static bool usesFlats(String key) => _flatKeys.contains(key);

  /// 코드 하나를 [semitones]만큼 옮겨요.
  /// 'G7', 'F#m7b5', 'C/E' 같은 코드도 처리해요. 코드가 아니면 그대로 돌려줘요.
  static String transposeChord(
    String chord,
    int semitones, {
    bool useFlats = false,
  }) {
    if (semitones % 12 == 0) return chord;
    // 'F(Dm7)' 처럼 괄호 안에 다른 코드가 있으면 둘 다 옮겨요.
    final paren = RegExp(r'^(.+)\((.+)\)$').firstMatch(chord);
    if (paren != null) {
      final outer = transposeChord(
        paren.group(1)!,
        semitones,
        useFlats: useFlats,
      );
      final inner = transposeChord(
        paren.group(2)!,
        semitones,
        useFlats: useFlats,
      );
      return '$outer($inner)';
    }
    final slash = chord.indexOf('/');
    if (slash > 0) {
      final main = transposeChord(
        chord.substring(0, slash),
        semitones,
        useFlats: useFlats,
      );
      final bass = transposeChord(
        chord.substring(slash + 1),
        semitones,
        useFlats: useFlats,
      );
      return '$main/$bass';
    }
    final m = _rootPattern.firstMatch(chord);
    if (m == null) return chord;
    final i = noteIndex('${m.group(1)}${m.group(2)}');
    if (i == null) return chord;
    final names = useFlats ? _flatNames : _sharpNames;
    return '${names[(i + semitones) % 12]}${m.group(3)}';
  }
}
