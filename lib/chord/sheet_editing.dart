/// 편집 화면에서 쓰는 악보 한 줄 모델.
///
/// 가사 한 줄 + 그 줄의 코드들 + 각 코드가 몇 번째 글자 위에 오는지.
/// 위치가 null인 코드는 아직 자리를 안 정한 코드(줄 끝에 붙어요).
library;

import 'chord_sheet_parser.dart';

class EditLine {
  EditLine({
    this.lyric = '',
    List<String>? chords,
    List<int?>? positions,
    this.blank = false,
    this.section,
  }) : chords = chords ?? [],
       positions =
           positions ??
           List<int?>.filled(chords?.length ?? 0, null, growable: true);

  /// 빈 줄(문단 구분).
  EditLine.blank() : this(blank: true);

  String lyric;
  final List<String> chords;
  final List<int?> positions;
  final bool blank;

  /// '#'으로 시작하던 구간 이름 줄은 그대로 보관만 해요.
  final String? section;

  bool get hasLyric => lyric.trim().isNotEmpty;

  /// 가사가 바뀌면 가사 길이를 넘는 위치를 끝으로 당겨요.
  void setLyric(String text) {
    lyric = text;
    for (var i = 0; i < positions.length; i++) {
      final p = positions[i];
      if (p != null && p > lyric.length) positions[i] = lyric.length;
    }
  }

  /// "G D/F# Em" 같은 글자로 코드 목록을 바꿔요. 같은 순서의 코드는 위치를 유지해요.
  void setChordsText(String text) {
    final next = text.split(RegExp(r'\s+')).where((c) => c.isNotEmpty).toList();
    final oldPos = [...positions];
    chords
      ..clear()
      ..addAll(next);
    positions
      ..clear()
      ..addAll([
        for (var i = 0; i < next.length; i++)
          i < oldPos.length ? oldPos[i] : null,
      ]);
  }

  String get chordsText => chords.join(' ');

  /// 이 줄을 악보 글자로 (예: `[G]아리랑 [C]아리랑`).
  String toSheet() {
    if (blank) return '';
    if (section != null) return '# $section';
    if (!hasLyric) return chords.map((c) => '[$c]').join(' ');

    final placed = <(int, int)>[]; // (위치, 코드 순서)
    final unplaced = <int>[];
    for (var i = 0; i < chords.length; i++) {
      final p = positions[i];
      if (p == null) {
        unplaced.add(i);
      } else {
        placed.add((p.clamp(0, lyric.length), i));
      }
    }
    placed.sort(
      (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
    );

    final buf = StringBuffer();
    var cursor = 0;
    for (var k = 0; k < placed.length; k++) {
      final (pos, i) = placed[k];
      buf.write(lyric.substring(cursor, pos));
      cursor = pos;
      buf.write('[${chords[i]}]');
      // 같은 글자에 코드가 여러 개면 사이를 띄워요.
      if (k + 1 < placed.length && placed[k + 1].$1 == pos) buf.write(' ');
    }
    buf.write(lyric.substring(cursor));
    for (final i in unplaced) {
      buf.write(' [${chords[i]}]');
    }
    return buf.toString();
  }

  /// 악보 한 줄을 편집용으로 풀어요.
  static EditLine fromSheetLine(String raw) {
    final line = raw.trimRight();
    if (line.trim().isEmpty) return EditLine.blank();
    if (line.trimLeft().startsWith('#')) {
      return EditLine(section: line.trimLeft().substring(1).trim());
    }
    final lyric = StringBuffer();
    final chords = <String>[];
    final positions = <int?>[];
    for (final seg in ChordSheetParser.parseLine(line)) {
      if (seg.chord != null && seg.chord!.isNotEmpty) {
        chords.add(seg.chord!);
        positions.add(lyric.length);
      }
      lyric.write(seg.lyric);
    }
    final text = lyric.toString();
    if (text.trim().isEmpty) {
      // 코드만 있는 줄: 위치 없이 코드만.
      return EditLine(chords: chords);
    }
    // 앞쪽 공백은 위치를 맞춰 가며 그대로 둬요.
    return EditLine(lyric: text, chords: chords, positions: positions);
  }

  static List<EditLine> parse(String sheet) {
    final lines = sheet.replaceAll('\r\n', '\n').split('\n');
    // 맨 앞/뒤 빈 줄은 빼요.
    while (lines.isNotEmpty && lines.first.trim().isEmpty) {
      lines.removeAt(0);
    }
    while (lines.isNotEmpty && lines.last.trim().isEmpty) {
      lines.removeLast();
    }
    return [for (final l in lines) fromSheetLine(l)];
  }

  static String join(List<EditLine> lines) =>
      '${lines.map((l) => l.toSheet()).join('\n')}\n';
}
