import '../chord/chord_shapes.dart';
import '../chord/chord_transposer.dart';

/// 코드 하나가 실제로 내야 하는 음들 (음이름 번호 0~11, C=0).
class ChordToneSet {
  const ChordToneSet({required this.allowed, required this.required});

  /// 이 코드에서 나도 되는 음.
  final Set<int> allowed;

  /// 꼭 들려야 하는 음 (근음, 3음, 5음 가운데 운지에 실제로 들어 있는 것).
  final Set<int> required;
}

class ChordTones {
  /// 표준 튜닝 개방현의 음이름 번호 (6번 줄 → 1번 줄: E A D G B E).
  static const openStrings = [4, 9, 2, 7, 11, 4];

  static const _intervals = <String, List<int>>{
    '': [0, 4, 7],
    'm': [0, 3, 7],
    '5': [0, 7],
    '7': [0, 4, 7, 10],
    'm7': [0, 3, 7, 10],
    'maj7': [0, 4, 7, 11],
    'mmaj7': [0, 3, 7, 11],
    'sus4': [0, 5, 7],
    'sus2': [0, 2, 7],
    '7sus4': [0, 5, 7, 10],
    '6': [0, 4, 7, 9],
    'm6': [0, 3, 7, 9],
    '9': [0, 4, 7, 10, 2],
    'm9': [0, 3, 7, 10, 2],
    'maj9': [0, 4, 7, 11, 2],
    '11': [0, 4, 7, 10, 2, 5],
    'm11': [0, 3, 7, 10, 2, 5],
    '13': [0, 4, 7, 10, 9],
    'add9': [0, 4, 7, 2],
    'madd9': [0, 3, 7, 2],
    'dim': [0, 3, 6],
    'dim7': [0, 3, 6, 9],
    'm7b5': [0, 3, 6, 10],
    '7b5': [0, 4, 6, 10],
    'aug': [0, 4, 8],
  };

  static final _chordPattern = RegExp(r'^([A-G][#b♯♭]?)(.*)$');

  /// 코드 이름에서 근음과 음정들을 뽑아요. 코드가 아니면 null.
  ///
  /// 돌려주는 값: (음이름 번호 목록 — 맨 앞이 근음, 분수 코드의 베이스 음)
  static (List<int>, int?)? parse(String chord) {
    final split = _split(chord);
    if (split == null) return null;
    final (root, quality, bass) = split;
    // 모르는 종류는 메이저/마이너 3화음으로 봐요.
    final intervals =
        _intervals[quality] ??
        _intervals[quality.startsWith('m') && !quality.startsWith('maj')
            ? 'm'
            : '']!;
    return ([for (final i in intervals) (root + i) % 12], bass);
  }

  /// 코드 종류(7, sus4 등)까지 아는 코드인지. 모르는 종류는 3화음으로만 판정해요.
  /// 실제 곡에 모르는 코드가 있는지 확인할 때 써요 (tool/check_songs.dart).
  static bool knows(String chord) {
    final split = _split(chord);
    return split != null && _intervals.containsKey(split.$2);
  }

  /// 코드 이름을 (근음, 종류, 분수 코드의 베이스 음)으로 나눠요. 코드가 아니면 null.
  static (int, String, int?)? _split(String chord) {
    var name = chord.replaceAll(
      RegExp(r'\(\s*high\s*\)', caseSensitive: false),
      '',
    );
    name = name.replaceAll('(하이)', '').trim();
    // 'F(Dm7)' 처럼 괄호 안에 대신 칠 코드가 있으면 앞쪽 코드로 판정해요.
    final alt = RegExp(r'^(.+)\(([A-G].*)\)$').firstMatch(name);
    if (alt != null) name = alt.group(1)!.trim();
    name = name.replaceAll('(', '').replaceAll(')', '');

    final parts = name.split('/');
    final m = _chordPattern.firstMatch(parts.first.trim());
    if (m == null) return null;
    final root = ChordTransposer.noteIndex(m.group(1)!);
    if (root == null) return null;
    final bass = parts.length == 2
        ? ChordTransposer.noteIndex(parts[1].trim())
        : null;
    return (root, _normalize(m.group(2)!), bass);
  }

  static String _normalize(String q) => switch (q) {
    'M' || 'maj' || 'Maj' => '',
    'M7' || 'Maj7' => 'maj7',
    'M9' || 'Maj9' => 'maj9',
    'mM7' || 'mMaj7' || 'mmaj7' || 'mmaj7 ' => 'mmaj7',
    'min' || '-' => 'm',
    'min7' || '-7' => 'm7',
    'sus' => 'sus4',
    '2' => 'sus2',
    '7sus' => '7sus4',
    '7-5' => '7b5',
    'm7-5' || 'ø' || 'ø7' => 'm7b5',
    'o' || '°' => 'dim',
    'o7' || '°7' => 'dim7',
    '+' || '+5' || '#5' => 'aug',
    'min6' => 'm6',
    'min9' => 'm9',
    _ => q,
  };

  /// 화면에 보이는 코드 [shownChord]를 쳤을 때 실제로 들려야 하는 음.
  ///
  /// [soundShift]: 운지 모양에서 실제 소리까지 몇 반음 차이인지 (카포 + 튜닝).
  /// 운지 사전에 운지가 있으면 그 운지에서 실제로 나는 음을 기준으로 삼아요.
  /// (예: 사전의 A9 운지는 3음이 없어서, 3음을 요구하면 맞게 쳐도 틀렸다고 나와요.)
  static ChordToneSet? expected(String shownChord, {int soundShift = 0}) {
    final parsed = parse(shownChord);
    if (parsed == null) return null;
    final (tones, bass) = parsed;
    int shift(int pc) => ((pc + soundShift) % 12 + 12) % 12;

    final theory = {for (final t in tones) shift(t)};
    if (bass != null) theory.add(shift(bass));

    final shape = ChordShapes.lookup(shownChord);
    final shapeTones = <int>{
      if (shape != null)
        for (var s = 0; s < 6; s++)
          if (shape.frets[s] >= 0) shift(openStrings[s] + shape.frets[s]),
    };

    final triad = {for (final t in tones.take(3)) shift(t)};
    var required = shapeTones.isEmpty ? triad : triad.intersection(shapeTones);
    if (required.isEmpty) required = {shift(tones.first)};

    return ChordToneSet(
      allowed: {...theory, ...shapeTones},
      required: required,
    );
  }
}
