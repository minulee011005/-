/// 편집 화면에서 쓰는 악보 한 줄 모델.
///
/// 가사 한 줄 + 그 줄의 코드들 + 각 코드가 몇 번째 글자 위에 오는지.
/// 위치가 null인 코드는 아직 자리를 안 정한 코드(줄 끝에 붙어요).
/// 코드마다 길이(박)도 적을 수 있어요. 길이는 악보 글이 아니라 곡의 `beats`에 저장돼요.
library;

import 'chord_sheet_parser.dart';

class EditLine {
  EditLine({
    this.lyric = '',
    List<String>? chords,
    List<int?>? positions,
    List<int?>? beats,
    this.blank = false,
    this.section,
  }) : chords = chords ?? [],
       positions =
           positions ??
           List<int?>.filled(chords?.length ?? 0, null, growable: true),
       beats =
           beats ??
           List<int?>.filled(chords?.length ?? 0, null, growable: true);

  /// 빈 줄(문단 구분).
  EditLine.blank() : this(blank: true);

  String lyric;
  final List<String> chords;
  final List<int?> positions;

  /// 코드마다의 길이(박). null이면 따로 정하지 않은 코드예요. [chords]와 같은 순서.
  final List<int?> beats;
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
  /// 길이는 코드를 따라가요: 가운데에 코드를 끼워 넣거나 빼도 남은 코드의 길이는 그대로예요.
  void setChordsText(String text) {
    final next = text.split(RegExp(r'\s+')).where((c) => c.isNotEmpty).toList();
    final oldPos = [...positions];
    final oldBeats = _carryBeats(next);
    chords
      ..clear()
      ..addAll(next);
    positions
      ..clear()
      ..addAll([
        for (var i = 0; i < next.length; i++)
          i < oldPos.length ? oldPos[i] : null,
      ]);
    beats
      ..clear()
      ..addAll(oldBeats);
  }

  /// 코드 목록이 [next]로 바뀔 때, 코드마다의 길이를 새 목록 순서로 옮겨요.
  List<int?> _carryBeats(List<String> next) {
    // 개수가 같으면 이름만 고친 거예요 (G → G7): 같은 자리의 길이를 그대로 둬요.
    if (next.length == chords.length) return [...beats];
    // 개수가 달라졌으면 앞에서부터, 그리고 뒤에서부터 같은 코드끼리 짝지어요.
    final out = List<int?>.filled(next.length, null, growable: true);
    var head = 0;
    while (head < next.length &&
        head < chords.length &&
        next[head] == chords[head]) {
      out[head] = beats[head];
      head++;
    }
    var tail = 0;
    while (tail < next.length - head &&
        tail < chords.length - head &&
        next[next.length - 1 - tail] == chords[chords.length - 1 - tail]) {
      out[next.length - 1 - tail] = beats[chords.length - 1 - tail];
      tail++;
    }
    return out;
  }

  /// 코드 하나의 길이를 정해요. null이면 "따로 정하지 않음"으로 되돌려요.
  void setBeats(int index, int? value) {
    if (index < 0 || index >= beats.length) return;
    beats[index] = value;
  }

  String get chordsText => chords.join(' ');

  /// 가사 위에 자리를 정한 코드들 (위치, 코드 순서)을 악보에 적히는 순서로,
  /// 그리고 자리를 안 정한 코드들.
  (List<(int, int)>, List<int>) _placement() {
    final placed = <(int, int)>[];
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
    return (placed, unplaced);
  }

  /// 이 줄의 코드 길이들을 **악보 글에 적히는 순서로** 돌려줘요.
  /// (가사 위 자리에 따라 [chords]의 순서와 다를 수 있어요.)
  List<int?> sheetBeats() {
    if (blank || section != null) return const [];
    if (!hasLyric) return [...beats];
    final (placed, unplaced) = _placement();
    return [
      for (final (_, i) in placed) beats[i],
      for (final i in unplaced) beats[i],
    ];
  }

  /// 이 줄을 악보 글자로 (예: `[G]아리랑 [C]아리랑`).
  String toSheet() {
    if (blank) return '';
    if (section != null) return '# $section';
    if (!hasLyric) return chords.map((c) => '[$c]').join(' ');

    final (placed, unplaced) = _placement();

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

  /// [beats]: 곡에 저장된 코드 길이들 (악보에 코드가 적힌 순서). 코드 개수와
  /// 맞지 않으면 어느 코드의 길이인지 알 수 없어서 쓰지 않아요.
  static List<EditLine> parse(String sheet, {List<int?>? beats}) {
    final lines = sheet.replaceAll('\r\n', '\n').split('\n');
    // 맨 앞/뒤 빈 줄은 빼요.
    while (lines.isNotEmpty && lines.first.trim().isEmpty) {
      lines.removeAt(0);
    }
    while (lines.isNotEmpty && lines.last.trim().isEmpty) {
      lines.removeLast();
    }
    final parsed = [for (final l in lines) fromSheetLine(l)];
    if (beats != null) {
      final total = parsed.fold<int>(0, (n, l) => n + l.chords.length);
      if (total == beats.length) {
        var k = 0;
        for (final line in parsed) {
          for (var i = 0; i < line.chords.length; i++) {
            line.beats[i] = beats[k++];
          }
        }
      }
    }
    return parsed;
  }

  static String join(List<EditLine> lines) =>
      '${lines.map((l) => l.toSheet()).join('\n')}\n';

  /// 곡에 저장할 코드 길이 목록 ([join]이 만든 악보의 코드 순서와 같아요).
  /// 길이를 정한 코드가 하나도 없으면 null.
  static List<int?>? joinBeats(List<EditLine> lines) {
    final all = [for (final l in lines) ...l.sheetBeats()];
    return all.any((b) => b != null) ? all : null;
  }
}
