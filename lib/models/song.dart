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
    this.note,
  });

  final String id;
  final String title;
  final String artist;

  /// 원래 키. 예: 'G', 'Am', 'Bb'
  final String originalKey;

  /// 코드 악보 본문.
  final String sheet;

  /// 연주 팁 같은 짧은 메모 (선택).
  final String? note;
}
