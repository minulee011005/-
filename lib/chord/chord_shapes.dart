import 'chord_transposer.dart';

/// 기타 코드 하나의 운지(손가락 위치).
///
/// [frets]는 6번줄(굵은 줄, 낮은 미)부터 1번줄(얇은 줄)까지 순서예요.
/// -1 = 치지 않는 줄(X), 0 = 개방현(O), 1 이상 = 누르는 프렛 번호.
class ChordShape {
  const ChordShape(this.frets, {this.barre});

  final List<int> frets;

  /// 바레(검지로 여러 줄을 한 번에 누르기) 프렛. 없으면 null.
  final int? barre;
}

class ChordShapes {
  /// 자주 쓰는 개방 코드 모양. 키: '근음번호:종류'
  static final Map<String, ChordShape> _open = {
    for (final e in {
      'C': [-1, 3, 2, 0, 1, 0],
      'A': [-1, 0, 2, 2, 2, 0],
      'G': [3, 2, 0, 0, 0, 3],
      'E': [0, 2, 2, 1, 0, 0],
      'D': [-1, -1, 0, 2, 3, 2],
      'DmM7': [-1, -1, 0, 2, 2, 1],
      'AmM7': [0, 0, 2, 1, 1, 0],
      'EmM7': [0, 2, 1, 0, 0, 0],
      'Am': [-1, 0, 2, 2, 1, 0],
      'Em': [0, 2, 2, 0, 0, 0],
      'Dm': [-1, -1, 0, 2, 3, 1],
      'C7': [-1, 3, 2, 3, 1, 0],
      'A7': [-1, 0, 2, 0, 2, 0],
      'G7': [3, 2, 0, 0, 0, 1],
      'E7': [0, 2, 0, 1, 0, 0],
      'D7': [-1, -1, 0, 2, 1, 2],
      'B7': [-1, 2, 1, 2, 0, 2],
      'Am7': [-1, 0, 2, 0, 1, 0],
      'Em7': [0, 2, 0, 0, 0, 0],
      'Dm7': [-1, -1, 0, 2, 1, 1],
      'Cmaj7': [-1, 3, 2, 0, 0, 0],
      'Amaj7': [-1, 0, 2, 1, 2, 0],
      'Gmaj7': [3, 2, 0, 0, 0, 2],
      'Emaj7': [0, 2, 1, 1, 0, 0],
      'Dmaj7': [-1, -1, 0, 2, 2, 2],
      'Fmaj7': [-1, -1, 3, 2, 1, 0],
      'Asus4': [-1, 0, 2, 2, 3, 0],
      'Dsus4': [-1, -1, 0, 2, 3, 3],
      'Esus4': [0, 2, 2, 2, 0, 0],
      'Esus2': [0, 2, 4, 4, 0, 0],
      'Eadd9': [0, 2, 4, 1, 0, 0],
      // 미누 님이 정한 운지
      'E9': [0, 2, 4, 1, 0, 0],
      'G#m7': [4, 0, 4, 4, 0, 0],
      'A9': [0, 0, 2, 2, 0, 0],
      'F#m11': [2, 0, 2, 2, 0, 0],
      'Asus2': [-1, 0, 2, 2, 0, 0],
      'Dsus2': [-1, -1, 0, 2, 3, 0],
      'Cadd9': [-1, 3, 2, 0, 3, 0],
      'Gsus4': [3, 3, 0, 0, 1, 3],
      'Csus4': [-1, 3, 3, 0, 1, 1],
      'Fsus2': [-1, -1, 3, 0, 1, 1],
      'Csus2': [-1, 3, 0, 0, 1, 0],
      'Gsus2': [3, 0, 0, 2, 3, 3],
      'D7sus4': [-1, -1, 0, 2, 1, 3],
      'A7sus4': [-1, 0, 2, 0, 3, 0],
      'E7sus4': [0, 2, 0, 2, 0, 0],
      // 분수 코드 (베이스 음이 다른 코드)
      'Eadd9/G#': [4, -1, 4, 4, 0, 0],
      'Asus2/E': [0, 0, 2, 2, 0, 0],
      'C/B': [-1, 2, 2, 0, 1, 0],
      'C/E': [0, 3, 2, 0, 1, 0],
      'C/G': [3, 3, 2, 0, 1, 0],
      'G/B': [-1, 2, 0, 0, 0, 3],
      'G/F#': [2, 2, 0, 0, 0, 3],
      'D/F#': [2, -1, 0, 2, 3, 2],
      'Am/G': [3, 0, 2, 2, 1, 0],
      'Am7/G': [3, 0, 2, 0, 1, 0],
      'Am/C': [-1, 3, 2, 2, 1, 0],
      'Em/D': [-1, -1, 0, 0, 0, 0],
      'F/G': [3, -1, 3, 2, 1, 1],
      'D/A': [-1, 0, 0, 2, 3, 2],
      'G/D': [-1, -1, 0, 0, 0, 3],
      'Am/G#': [4, -1, 2, 2, 1, 0],
      'F#7b5': [2, -1, 2, 3, 1, -1],
      // 6번 줄 개방 + 높은 자리 운지 (E G B C#)
      'Em6': [0, 4, 5, 4, 5, 0],
      // Em6와 같은 소리 (C# E G B)
      'C#m7b5/E': [0, 4, 5, 4, 5, 0],
      'C/D': [-1, -1, 0, 0, 1, 0],
    }.entries)
      _key(e.key)!: ChordShape(e.value),
  };

  /// 바레 코드를 만들 때 쓰는 모양 (바레 프렛 기준 상대 위치).
  static const _eShape = {
    '': [0, 2, 2, 1, 0, 0],
    'm': [0, 2, 2, 0, 0, 0],
    '7': [0, 2, 0, 1, 0, 0],
    'm7': [0, 2, 0, 0, 0, 0],
    'maj7': [0, 2, 1, 1, 0, 0],
    'mmaj7': [0, 2, 1, 0, 0, 0],
    'sus4': [0, 2, 2, 2, 0, 0],
    '7sus4': [0, 2, 0, 2, 0, 0],
    '6': [0, 2, 2, 1, 2, 0],
    'm6': [0, 2, 2, 0, 2, 0],
    '9': [0, 2, 0, 1, 0, 2],
    'm9': [0, 2, 0, 0, 0, 2],
    '13': [0, 2, 0, 1, 2, 0],
    'dim7': [0, 1, 2, 0, 2, 0],
    'aug': [0, 3, 2, 1, 1, 0],
  };
  static const _aShape = {
    '': [-1, 0, 2, 2, 2, 0],
    'm': [-1, 0, 2, 2, 1, 0],
    '7': [-1, 0, 2, 0, 2, 0],
    'm7': [-1, 0, 2, 0, 1, 0],
    'maj7': [-1, 0, 2, 1, 2, 0],
    'mmaj7': [-1, 0, 2, 1, 1, 0],
    'sus4': [-1, 0, 2, 2, 3, 0],
    'sus2': [-1, 0, 2, 2, 0, 0],
    '7sus4': [-1, 0, 2, 0, 3, 0],
    '6': [-1, 0, 2, 2, 2, 2],
    'm6': [-1, 0, 2, 2, 1, 2],
    'add9': [-1, 0, 2, 4, 2, 0],
    'm11': [-1, 0, 0, 0, 1, 0],
    '7b5': [-1, 0, 1, 0, 2, -1],
    'm7b5': [-1, 0, 1, 0, 1, -1],
    'dim': [-1, 0, 1, 2, 1, -1],
    'dim7': [-1, 0, 1, 2, 1, 2],
    'aug': [-1, 0, 3, 2, 2, 1],
  };

  static final _chordPattern = RegExp(r'^([A-G][#b]?)(.*)$');

  /// 'C#m7' → (1, 'm7'). 모르는 코드면 null.
  static (int, String)? _split(String chord) {
    final main = _plain(chord).split('/').first.trim();
    final m = _chordPattern.firstMatch(main);
    if (m == null) return null;
    final root = ChordTransposer.noteIndex(m.group(1)!);
    if (root == null) return null;
    var quality = m.group(2)!;
    quality = switch (quality) {
      'M7' || 'Maj7' => 'maj7',
      'mM7' || 'mMaj7' || 'mmaj7' || 'm(maj7)' => 'mmaj7',
      'min' => 'm',
      'min7' => 'm7',
      'sus' => 'sus4',
      '7-5' || '7(b5)' => '7b5',
      'm7-5' || 'm7(b5)' => 'm7b5',
      '2' => 'sus2',
      '7sus' => '7sus4',
      'o' || '°' => 'dim',
      'o7' || '°7' => 'dim7',
      'ø' || 'ø7' => 'm7b5',
      '+' || '+5' || '#5' => 'aug',
      'min6' => 'm6',
      'min9' => 'm9',
      _ => quality,
    };
    return (root, quality);
  }

  /// 'F(Dm7)' → 'F' (괄호 안은 대신 쳐도 되는 코드라서 운지는 앞쪽 코드로 보여줘요).
  static String _plain(String chord) => chord.split('(').first.trim();

  /// 분수 코드면 베이스 음 번호, 아니면 null.
  static int? _bass(String chord) {
    final parts = _plain(chord).split('/');
    return parts.length == 2
        ? ChordTransposer.noteIndex(parts[1].trim())
        : null;
  }

  static String? _key(String chord) {
    final s = _split(chord);
    if (s == null) return null;
    final bass = _bass(chord);
    return '${s.$1}:${s.$2}${bass == null ? '' : '/$bass'}';
  }

  /// 코드 이름으로 운지를 찾아요. 모르는 코드면 null.
  static ChordShape? lookup(String chord) {
    final s = _split(chord);
    if (s == null) return null;
    final (root, quality) = s;
    // 'G(High)' 처럼 적으면 개방 코드 대신 바레(하이) 코드로 보여줘요.
    final high = chord.toLowerCase().contains('high') || chord.contains('하이');
    if (!high) {
      final slash = _open[_key(chord)];
      if (slash != null) return slash;
      final open = _open['$root:$quality'];
      if (open != null) return open;
    }

    final candidates = <ChordShape>[];
    final e = _eShape[quality];
    if (e != null) candidates.add(_barre(e, (root - 4) % 12));
    final a = _aShape[quality];
    if (a != null) candidates.add(_barre(a, (root - 9) % 12));
    if (candidates.isEmpty) return null;
    candidates.sort((x, y) => x.barre!.compareTo(y.barre!));
    return candidates.first;
  }

  static ChordShape _barre(List<int> rel, int fret) {
    if (fret == 0) fret = 12;
    return ChordShape([
      for (final r in rel) r < 0 ? -1 : r + fret,
    ], barre: fret);
  }
}
