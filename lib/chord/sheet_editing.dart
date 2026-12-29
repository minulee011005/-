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

  /// "G D/F# Em" 같은 글자로 코드 목록을 바꿔요.
  ///
  /// 가사 위 자리와 길이(박)는 **코드를 따라가요**. 가운데에 코드를 끼워 넣거나 빼도
  /// 남은 코드의 자리와 길이는 그대로이고, 새로 넣은 코드는 자리와 길이가 비어 있어요.
  ///
  /// 글자를 하나씩 칠 때마다 불려요. 그래서 "C G"의 G 앞에 Am을 쳐 넣으면
  /// "C AG" → "C AmG" → "C Am G" 를 거쳐요. 중간의 "AmG"는 한 코드로 보이지만,
  /// 원래 무슨 코드였는지([_Memo.origin]) 기억해 뒀다가 띄어쓰기로 갈라질 때
  /// 원래 코드 쪽에 자리와 길이를 돌려줘요. 띄어쓰기를 지워 두 코드가 잠깐 붙을
  /// 때도 가려진 쪽의 것을 기억해 뒀다가 다시 떨어지면 돌려줘요.
  void setChordsText(String text) {
    // 지난번 글자와 견줘요. 다른 길로 코드가 바뀌었으면 지금 코드로 다시 맞춰요.
    var oldText = _raw ?? chords.join(' ');
    var oldSpans = _spans(oldText);
    var memo = _memo;
    if (memo == null ||
        memo.length != chords.length ||
        oldSpans.length != chords.length ||
        [for (final (a, b) in oldSpans) oldText.substring(a, b)].join(' ') !=
            chords.join(' ')) {
      oldText = chords.join(' ');
      oldSpans = _spans(oldText);
      memo = [for (final c in chords) _Memo(c)];
    }
    final newSpans = _spans(text);
    final names = [for (final (a, b) in newSpans) text.substring(a, b)];
    final oldN = oldSpans.length, newN = newSpans.length;

    // 글자 단위로 앞뒤에서 안 바뀐 부분을 찾아요 (그 사이가 이번에 고친 곳).
    final common = oldText.length < text.length ? oldText.length : text.length;
    var prefix = 0;
    while (prefix < common &&
        oldText.codeUnitAt(prefix) == text.codeUnitAt(prefix)) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < common - prefix &&
        oldText.codeUnitAt(oldText.length - 1 - suffix) ==
            text.codeUnitAt(text.length - 1 - suffix)) {
      suffix++;
    }

    // 고친 곳보다 앞에 있는 코드, 뒤에 있는 코드는 그대로예요.
    var head = 0;
    while (head < oldN &&
        head < newN &&
        oldSpans[head] == newSpans[head] &&
        oldSpans[head].$2 <= prefix) {
      head++;
    }
    var tail = 0;
    while (tail < oldN - head && tail < newN - head) {
      final (oa, ob) = oldSpans[oldN - 1 - tail];
      final (na, nb) = newSpans[newN - 1 - tail];
      if (oldText.length - oa != text.length - na ||
          oldText.length - ob != text.length - nb ||
          oa < oldText.length - suffix) {
        break;
      }
      tail++;
    }

    final pos = List<int?>.filled(newN, null, growable: true);
    final len = List<int?>.filled(newN, null, growable: true);
    final mem = [for (final n in names) _Memo(n)];
    final src = List<int?>.filled(newN, null);
    void keep(int to, int from, {_Memo? as}) {
      src[to] = from;
      pos[to] = positions[from];
      len[to] = beats[from];
      if (as != null) mem[to] = as;
    }

    for (var i = 0; i < head; i++) {
      keep(i, i);
    }
    for (var i = 0; i < tail; i++) {
      keep(newN - 1 - i, oldN - 1 - i);
    }

    final olds = [for (var i = head; i < oldN - tail; i++) i];
    final news = [for (var i = head; i < newN - tail; i++) i];
    final oldJoined = [for (final i in olds) chords[i]].join();
    final newJoined = [for (final i in news) names[i]].join();
    if (olds.length != news.length &&
        olds.isNotEmpty &&
        news.isNotEmpty &&
        oldJoined == newJoined &&
        _regroup(olds, news, names, memo, pos, len, mem, src)) {
      // 띄어쓰기만 넣거나 뺀 것: 갈라지거나 붙은 코드를 처리했어요.
    } else {
      _alignByName(olds, news, names, memo, keep);
    }

    chords
      ..clear()
      ..addAll(names);
    positions
      ..clear()
      ..addAll(pos);
    beats
      ..clear()
      ..addAll(len);
    _memo = mem;
    _raw = text;
    lastSources = src;
  }

  /// 방금 [setChordsText]로 바뀐 코드마다, 바뀌기 전에는 몇 번째 코드였는지.
  /// 새로 넣은 코드는 null. (편집 화면이 고른 코드를 따라가게 하는 데 써요.)
  List<int?> lastSources = const [];

  /// 지난번에 [setChordsText]로 받은 글자 (띄어쓰기까지 그대로).
  String? _raw;

  /// 코드마다 기억해 둔 것 ([chords]와 같은 순서). 아직 없으면 null.
  List<_Memo>? _memo;

  /// 띄어쓰기로 나눈 낱말들의 (시작, 끝) 위치.
  static List<(int, int)> _spans(String text) => [
    for (final m in RegExp(r'\S+').allMatches(text)) (m.start, m.end),
  ];

  /// 띄어쓰기만 넣거나 빼서 코드가 갈라지거나 붙은 경우를 처리해요.
  /// 둘이 섞인 복잡한 경우면 아무것도 하지 않고 false.
  bool _regroup(
    List<int> olds,
    List<int> news,
    List<String> names,
    List<_Memo> memo,
    List<int?> pos,
    List<int?> len,
    List<_Memo> mem,
    List<int?> src,
  ) {
    // 붙여 쓴 글자에서 낱말이 끝나는 자리들
    List<int> ends(Iterable<String> words) {
      var at = 0;
      return [for (final w in words) at += w.length];
    }

    final oldEnds = ends(olds.map((i) => chords[i]));
    final newEnds = ends(news.map((i) => names[i]));
    if (news.length > olds.length) {
      // 갈라짐: 예전 코드 하나가 새 코드 여러 개로.
      if (!oldEnds.every(newEnds.contains)) return false;
      var k = 0;
      for (var o = 0; o < olds.length; o++) {
        final pieces = <int>[];
        while (true) {
          pieces.add(news[k]);
          if (newEnds[k++] == oldEnds[o]) break;
        }
        final from = olds[o];
        final m = memo[from];
        // 원래 코드와 이름이 같은 조각 → 원래 이름으로 시작하거나 끝나는 조각 → 첫 조각
        // 순으로 골라요. 여럿이면 뒤쪽 (코드 앞에 새 코드를 쳐 넣는 경우가 흔해서).
        final main =
            pieces.lastWhereOrNull((j) => names[j] == m.origin) ??
            pieces.lastWhereOrNull(
              (j) =>
                  names[j].startsWith(m.origin) || names[j].endsWith(m.origin),
            ) ??
            pieces.first;
        src[main] = from;
        pos[main] = positions[from];
        len[main] = beats[from];
        // 붙으면서 가려졌던 코드가 다시 나왔으면 그 코드의 것을 돌려줘요.
        final hidden = [...m.hidden];
        for (final j in pieces) {
          if (j == main) continue;
          final at = hidden.indexWhere((h) => h.$1 == names[j]);
          if (at < 0) continue;
          final (_, p, b) = hidden.removeAt(at);
          pos[j] = p;
          len[j] = b;
        }
      }
      return true;
    }
    // 붙음: 예전 코드 여러 개가 새 코드 하나로. 뒤쪽 코드의 것을 쓰고
    // (띄어쓰기를 지우며 앞 코드를 지워 나가는 경우가 흔해서), 앞쪽 것은 기억해 둬요.
    if (!newEnds.every(oldEnds.contains)) return false;
    var k = 0;
    for (var n = 0; n < news.length; n++) {
      final parts = <int>[];
      while (true) {
        parts.add(olds[k]);
        if (oldEnds[k++] == newEnds[n]) break;
      }
      final main = parts.last;
      src[news[n]] = main;
      pos[news[n]] = positions[main];
      len[news[n]] = beats[main];
      mem[news[n]] = _Memo(memo[main].origin, [
        for (final i in parts)
          if (i != main) ...[
            ...memo[i].hidden,
            (chords[i], positions[i], beats[i]),
          ],
        ...memo[main].hidden,
      ]);
    }
    return true;
  }

  /// 고친 곳의 예전 코드와 새 코드를 이름으로 짝지어요.
  ///
  /// 이름이 같은 코드끼리 순서를 지켜 가장 많이 짝짓고, 그 사이에 남은 것이
  /// 양쪽에 같은 수만큼 있으면 이름을 고친 것으로 봐요 (G → G7).
  /// 그 밖의 새 코드는 새로 넣은 코드예요.
  void _alignByName(
    List<int> olds,
    List<int> news,
    List<String> names,
    List<_Memo> memo,
    void Function(int to, int from, {_Memo? as}) keep,
  ) {
    final n = olds.length, m = news.length;
    // 가장 긴 공통 부분 순서
    final best = [for (var i = 0; i <= n; i++) List<int>.filled(m + 1, 0)];
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        best[i][j] = chords[olds[i]] == names[news[j]]
            ? best[i + 1][j + 1] + 1
            : (best[i + 1][j] >= best[i][j + 1]
                  ? best[i + 1][j]
                  : best[i][j + 1]);
      }
    }
    void renamed(int oldFrom, int oldTo, int newFrom, int newTo) {
      if (oldTo - oldFrom != newTo - newFrom) return;
      for (var k = 0; k < oldTo - oldFrom; k++) {
        final from = olds[oldFrom + k], to = news[newFrom + k];
        final was = memo[from];
        // 붙어 있던 코드에서 한쪽을 지워 가려졌던 코드만 남았으면, 그 코드의 것을 돌려줘요.
        final at = names[to] == was.origin
            ? -1
            : was.hidden.indexWhere((h) => h.$1 == names[to]);
        if (at >= 0) {
          final (_, p, b) = was.hidden[at];
          positions[from] = p;
          beats[from] = b;
          keep(to, from);
        } else {
          keep(to, from, as: was);
        }
      }
    }

    var i = 0, j = 0, gapOld = 0, gapNew = 0;
    while (i < n && j < m) {
      if (chords[olds[i]] == names[news[j]] &&
          best[i][j] == best[i + 1][j + 1] + 1) {
        renamed(gapOld, i, gapNew, j);
        keep(news[j], olds[i]);
        i++;
        j++;
        gapOld = i;
        gapNew = j;
      } else if (best[i + 1][j] >= best[i][j + 1]) {
        i++;
      } else {
        j++;
      }
    }
    renamed(gapOld, n, gapNew, m);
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

/// 코드 글자를 고치는 동안 코드 하나에 대해 기억해 두는 것.
class _Memo {
  const _Memo(this.origin, [this.hidden = const []]);

  /// 자리와 길이를 정했을 때의 코드 이름. 글자를 치는 도중에 옆 글자와 붙어
  /// 이름이 잠깐 달라져도 (G → AmG) 원래 이름을 기억해요.
  final String origin;

  /// 띄어쓰기가 지워져 이 코드에 붙으면서 가려진 코드들의 (이름, 자리, 길이).
  final List<(String, int?, int?)> hidden;
}

extension<T> on List<T> {
  T? lastWhereOrNull(bool Function(T) test) {
    for (var i = length - 1; i >= 0; i--) {
      if (test(this[i])) return this[i];
    }
    return null;
  }
}
