import '../chord/chord_sheet_parser.dart';

/// 연습할 때 따라가는 한 칸: 악보에 적힌 코드 하나.
class PracticeStep {
  const PracticeStep(this.index, this.chord, {this.beats, this.section});

  /// 악보에서 몇 번째 코드인지 (0부터). 악보 화면의 코드 순서와 같아요.
  final int index;

  /// 악보에 적힌 그대로의 코드 이름 (키를 옮기기 전).
  final String chord;

  /// 이 코드를 몇 박 동안 치는지. 곡에 적혀 있지 않으면 null
  /// (연습 화면에서 고른 길이를 따라요).
  final int? beats;

  /// 이 코드가 들어 있는 구간 이름 (예: 후렴). 구간 이름이 없는 악보면 null.
  final String? section;

  /// 'N.C.' = 반주 없이 쉬는 칸.
  bool get isRest =>
      const {'N.C.', 'NC', 'N.C'}.contains(chord.trim().toUpperCase());
}

/// 악보에서 코드가 적힌 순서대로 연습 칸을 만들어요.
///
/// [beats]: 곡에 적힌 코드마다의 길이 (Song.beats). 길이가 적히지 않은 코드는
/// 모두 같은 길이(기본은 한 마디)라고 보고 따라가요. 그 길이는 연습 화면에서 골라요.
/// 목록의 개수가 악보의 코드 수와 다르면 어느 코드의 길이인지 알 수 없어서 쓰지 않아요.
List<PracticeStep> buildPracticeSteps(
  List<SheetLine> lines, {
  List<int?>? beats,
}) {
  final chords = <String>[];
  final sections = <String?>[];
  String? section;
  for (final line in lines) {
    if (line is SectionLine && line.label.isNotEmpty) section = line.label;
    if (line is! LyricLine) continue;
    for (final segment in line.segments) {
      final chord = segment.chord;
      if (chord == null || chord.isEmpty) continue;
      chords.add(chord);
      sections.add(section);
    }
  }
  final usable = beats != null && beats.length == chords.length ? beats : null;
  return [
    for (var i = 0; i < chords.length; i++)
      PracticeStep(i, chords[i], beats: usable?[i], section: sections[i]),
  ];
}
