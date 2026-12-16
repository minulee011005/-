import '../chord/chord_transposer.dart';

/// 곡 하나의 정보.
///
/// [sheet]는 가사 사이에 코드를 대괄호로 적는 형식이에요. 예: `[G]아리랑 [C]아리랑`
/// 자세한 형식은 lib/chord/chord_sheet_parser.dart 를 보세요.
class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.originalKey,
    required this.sheet,
    this.capo = 0,
    this.tuning = 0,
    this.note,
  });

  final String id;
  final String title;
  final String artist;

  /// 악보에 적힌 코드 기준의 키. 예: 'G', 'Am', 'Bb'
  final String originalKey;

  /// 악보에 적힌 카포 위치. 0이면 카포 없음.
  final int capo;

  /// 표준 튜닝에서 몇 반음 올리거나 내렸는지. 반음 내림 튜닝이면 -1.
  final int tuning;

  /// 실제로 들리는 원래 키 (카포와 튜닝까지 계산한 키).
  String get soundingKey =>
      ChordTransposer.transposeKey(originalKey, capo + tuning);

  /// 코드 악보 본문.
  final String sheet;

  /// 연주 팁 같은 짧은 메모 (선택).
  final String? note;
}
