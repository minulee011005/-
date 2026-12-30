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
    this.bpm,
    this.beats,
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

  /// 곡의 빠르기 (선택). 연습 모드가 처음 켜질 때 이 빠르기로 시작해요.
  final int? bpm;

  /// 코드마다의 길이(박). 악보에 코드가 적힌 순서대로예요.
  /// null인 칸은 "따로 정하지 않음"(연습 화면에서 고른 길이를 따라요).
  /// 길이를 하나도 정하지 않은 곡은 목록 자체가 null이에요.
  ///
  /// 악보 글([sheet])과 따로 저장해요. 그래서 예전 버전 앱은 이 값을 모른 채
  /// 악보를 그대로 보여 주고, **예전 버전에서 곡을 고쳐 저장하면 이 값은 사라져요.**
  final List<int?>? beats;

  /// 코드 하나에 적을 수 있는 가장 긴 길이(박).
  static const maxBeats = 32;

  /// 곡에 적을 수 있는 빠르기 범위.
  static const minBpm = 30;
  static const maxBpm = 300;

  Song copyWith({
    String? title,
    String? artist,
    String? originalKey,
    String? sheet,
    int? capo,
    int? tuning,
    String? note,
    int? bpm,
    List<int?>? beats,
  }) => Song(
    id: id,
    title: title ?? this.title,
    artist: artist ?? this.artist,
    originalKey: originalKey ?? this.originalKey,
    sheet: sheet ?? this.sheet,
    capo: capo ?? this.capo,
    tuning: tuning ?? this.tuning,
    note: note ?? this.note,
    bpm: bpm ?? this.bpm,
    beats: beats ?? this.beats,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'originalKey': originalKey,
    'sheet': sheet,
    'capo': capo,
    'tuning': tuning,
    'note': note,
    // 빠르기를 안 적은 곡은 저장되는 모양이 예전과 똑같아요.
    'bpm': ?bpm,
    'beats': ?beats,
  };

  factory Song.fromJson(Map<String, Object?> j) => Song(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    artist: j['artist'] as String? ?? '',
    originalKey: j['originalKey'] as String? ?? 'C',
    sheet: j['sheet'] as String? ?? '',
    capo: (j['capo'] as num?)?.toInt() ?? 0,
    tuning: (j['tuning'] as num?)?.toInt() ?? 0,
    note: j['note'] as String?,
    bpm: _readBpm(j['bpm']),
    beats: _readBeats(j['beats']),
  );

  static List<int?>? _readBeats(Object? value) {
    if (value is! List) return null;
    final beats = <int?>[
      for (final v in value)
        v is num && v >= 1 && v <= maxBeats ? v.round() : null,
    ];
    return beats.any((b) => b != null) ? beats : null;
  }

  static int? _readBpm(Object? value) {
    if (value is! num) return null;
    final bpm = value.round();
    return bpm >= minBpm && bpm <= maxBpm ? bpm : null;
  }
}
