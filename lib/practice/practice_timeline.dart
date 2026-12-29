import '../chord/chord_sheet_parser.dart';

/// 연습할 때 따라가는 한 칸: 악보에 적힌 코드 하나.
class PracticeStep {
  const PracticeStep(this.index, this.chord);

  /// 악보에서 몇 번째 코드인지 (0부터). 악보 화면의 코드 순서와 같아요.
  final int index;

  /// 악보에 적힌 그대로의 코드 이름 (키를 옮기기 전).
  final String chord;

  /// 'N.C.' = 반주 없이 쉬는 칸.
  bool get isRest =>
      const {'N.C.', 'NC', 'N.C'}.contains(chord.trim().toUpperCase());
}

/// 악보에서 코드가 적힌 순서대로 연습 칸을 만들어요.
///
/// 악보에는 코드가 몇 박인지 적혀 있지 않아서, 모든 코드가 같은 길이
/// (기본은 한 마디)라고 보고 따라가요. 길이는 연습 화면에서 고를 수 있어요.
List<PracticeStep> buildPracticeSteps(List<SheetLine> lines) {
  final steps = <PracticeStep>[];
  for (final line in lines) {
    if (line is! LyricLine) continue;
    for (final segment in line.segments) {
      final chord = segment.chord;
      if (chord == null || chord.isEmpty) continue;
      steps.add(PracticeStep(steps.length, chord));
    }
  }
  return steps;
}
