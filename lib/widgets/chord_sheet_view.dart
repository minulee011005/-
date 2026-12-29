import 'package:material_ui/material_ui.dart';

import '../chord/chord_sheet_parser.dart';
import '../chord/chord_transposer.dart';
import 'chord_diagram.dart';

/// 연습 모드에서 코드 한 칸에 붙는 판정 표시.
enum SheetMark { good, close, wrong }

/// 코드 악보를 "코드는 위, 가사는 아래" 모양으로 그려요.
class ChordSheetView extends StatelessWidget {
  const ChordSheetView({
    super.key,
    required this.lines,
    required this.semitones,
    required this.useFlats,
    this.fontSize = 18,
    this.inlineDiagrams = false,
    this.activeStep,
    this.activeKey,
    this.marks = const {},
    this.stepBeats,
    this.loop,
    this.loopAnchor,
    this.onStepTap,
  });

  final List<SheetLine> lines;

  /// 코드를 몇 반음 옮겨서 보여줄지.
  final int semitones;
  final bool useFlats;
  final double fontSize;

  /// 모든 코드 아래에 작은 운지표를 넣을지.
  final bool inlineDiagrams;

  /// 연습 모드: 지금 칠 코드가 악보에서 몇 번째 코드인지 (0부터). 그 칸을 강조해요.
  final int? activeStep;

  /// 강조된 칸에 붙이는 키 (화면이 그 칸을 따라 내려가게 할 때 써요).
  final GlobalKey? activeKey;

  /// 연습 모드: 이미 친 코드들의 판정 (몇 번째 코드인지 → 판정).
  final Map<int, SheetMark> marks;

  /// 코드마다의 길이(박). 길이가 적힌 코드 옆에 작은 숫자로 보여 줘요.
  final List<int?>? stepBeats;

  /// 연습 모드: 되풀이하는 구간 (첫 코드, 마지막 코드). 그 칸들을 옅게 칠해요.
  final (int, int)? loop;

  /// 구간을 고르는 중에 먼저 누른 코드. 테두리로 표시해요.
  final int? loopAnchor;

  /// 값이 있으면 코드나 가사를 눌렀을 때 운지표 대신 이걸 불러요 (구간 고르기).
  final void Function(int step)? onStepTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lyricStyle = TextStyle(fontSize: fontSize, height: 1.3);
    final chordStyle = TextStyle(
      fontSize: fontSize * 0.85,
      fontWeight: FontWeight.bold,
      color: scheme.primary,
      height: 1.3,
    );

    // 악보 전체에서 몇 번째 코드인지 세요 (연습 모드의 칸 번호와 같아요).
    var chordCount = 0;
    Color markColor(SheetMark mark) => switch (mark) {
      SheetMark.good => const Color(0xFF2E8B57),
      SheetMark.close => const Color(0xFFC98A00),
      SheetMark.wrong => scheme.error,
    };

    Widget segmentsWrap(
      List<ChordSegment> segments, {
      List<int> gaps = const [],
    }) {
      final hasAnyChord = segments.any((s) => s.chord != null);
      final hasAnyLyric = segments.any((s) => s.lyric.trim().isNotEmpty);
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          runSpacing: 4,
          children: [
            for (var i = 0; i < segments.length; i++) ...[
              // 원래 악보에서 줄이 바뀌던 자리: 조금 더 띄워서 구분해요.
              if (gaps.contains(i)) SizedBox(width: fontSize * 0.9),
              _segment(
                segments[i],
                // 코드가 없는 가사 조각은 바로 앞 코드의 칸에 속해요.
                (segments[i].chord ?? '').isNotEmpty
                    ? chordCount++
                    : chordCount - 1,
                chord: segments[i].chord == null
                    ? null
                    : ChordTransposer.transposeChord(
                        segments[i].chord!,
                        semitones,
                        useFlats: useFlats,
                      ),
                lyric: segments[i].lyric,
                chordStyle: chordStyle,
                markColor: markColor,
                diagramWidth: inlineDiagrams ? fontSize * 3.2 : null,
                lyricStyle: lyricStyle,
                hasAnyChord: hasAnyChord,
                hasAnyLyric: hasAnyLyric,
              ),
            ],
          ],
        ),
      );
    }

    final children = <Widget>[];
    // 빈 줄 사이(한 문단)의 가사 줄들은 이어 붙여서, 화면 폭에 맞게 흘러가게 해요.
    // 코드만 있는 줄(전주 등)은 따로 둬요.
    var block = <ChordSegment>[];
    var gaps = <int>[];
    void flush() {
      if (block.isNotEmpty) children.add(segmentsWrap(block, gaps: gaps));
      block = <ChordSegment>[];
      gaps = <int>[];
    }

    for (final line in lines) {
      switch (line) {
        case BlankLine():
          flush();
          children.add(SizedBox(height: fontSize * 0.8));
        case SectionLine(:final label):
          flush();
          children.add(
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 6),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: fontSize * 0.75,
                    fontWeight: FontWeight.bold,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
            ),
          );
        case LyricLine(:final segments):
          final hasLyric = segments.any((s) => s.lyric.trim().isNotEmpty);
          if (!hasLyric) {
            flush();
            children.add(segmentsWrap(segments));
          } else {
            if (block.isNotEmpty) gaps.add(block.length);
            block.addAll(segments);
          }
      }
    }
    flush();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

extension on ChordSheetView {
  /// 조각 하나를 그려요. 연습 모드에서 지금 칠 칸이면 배경을 칠하고,
  /// 이미 판정한 칸이면 코드 글자 색을 바꿔요.
  Widget _segment(
    ChordSegment segment,
    int step, {
    required String? chord,
    required String lyric,
    required TextStyle chordStyle,
    required Color Function(SheetMark) markColor,
    required double? diagramWidth,
    required TextStyle lyricStyle,
    required bool hasAnyChord,
    required bool hasAnyLyric,
  }) {
    final mark = marks[step];
    final beats = step >= 0 && stepBeats != null && step < stepBeats!.length
        ? stepBeats![step]
        : null;
    Widget child = _Segment(
      chord: chord,
      lyric: lyric,
      // 길이는 코드가 붙은 조각에만 적어요.
      beats: (segment.chord ?? '').isNotEmpty ? beats : null,
      showDiagramOnTap: onStepTap == null,
      chordStyle: mark == null
          ? chordStyle
          : chordStyle.copyWith(color: markColor(mark)),
      diagramWidth: diagramWidth,
      lyricStyle: lyricStyle,
      hasAnyChord: hasAnyChord,
      hasAnyLyric: hasAnyLyric,
    );
    final active = activeStep != null && step == activeStep;
    final inLoop = loop != null && step >= loop!.$1 && step <= loop!.$2;
    final anchor = loopAnchor != null && step == loopAnchor;
    if (active || inLoop || anchor) {
      final inner = child;
      child = Builder(
        // 강조된 칸의 첫 조각(코드가 붙은 조각)에만 키를 달아요.
        key: active && (segment.chord ?? '').isNotEmpty ? activeKey : null,
        builder: (context) {
          final scheme = Theme.of(context).colorScheme;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: active
                  ? scheme.primaryContainer
                  : inLoop
                  ? scheme.tertiaryContainer.withValues(alpha: 0.55)
                  : null,
              border: anchor
                  ? Border.all(color: scheme.tertiary, width: 2)
                  : null,
              borderRadius: BorderRadius.circular(6),
            ),
            child: inner,
          );
        },
      );
    }
    if (onStepTap == null || step < 0) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onStepTap!(step),
      child: child,
    );
  }
}

/// 'N.C.'(No Chord): 반주 없이 부르는 부분. 코드 자리를 빈칸으로 둬요.
bool isNoChord(String chord) =>
    const {'N.C.', 'NC', 'N.C'}.contains(chord.trim().toUpperCase());

class _Segment extends StatelessWidget {
  const _Segment({
    required this.chord,
    required this.lyric,
    required this.chordStyle,
    required this.diagramWidth,
    required this.lyricStyle,
    required this.hasAnyChord,
    required this.hasAnyLyric,
    this.beats,
    this.showDiagramOnTap = true,
  });

  /// 이 코드의 길이(박). 적혀 있을 때만 코드 옆에 작게 보여 줘요.
  final int? beats;

  /// 코드를 누르면 운지표를 띄울지 (구간을 고르는 중에는 안 띄워요).
  final bool showDiagramOnTap;

  final String? chord;
  final String lyric;
  final TextStyle chordStyle;
  final TextStyle lyricStyle;
  final bool hasAnyChord;
  final double? diagramWidth;
  final bool hasAnyLyric;

  /// 코드 옆에 붙는 작은 길이 표시 (예: G 2 = G를 2박).
  TextSpan _beatsSpan(BuildContext context) => TextSpan(
    text: ' $beats',
    semanticsLabel: ' $beats박',
    style: TextStyle(
      fontSize: (chordStyle.fontSize ?? 14) * 0.62,
      fontWeight: FontWeight.normal,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasAnyChord)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            // 코드가 없는 조각도 높이를 맞추려고 빈 글자를 넣어요.
            child: chord == null
                ? Text(' ', style: chordStyle)
                : isNoChord(chord!) && beats != null
                // 길이가 적힌 쉼: 몇 박 쉬는지 보여 줘요
                ? Text.rich(
                    TextSpan(text: '쉼', children: [_beatsSpan(context)]),
                    style: chordStyle.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  )
                : isNoChord(chord!)
                // N.C. = 반주 없는 부분: 코드와 운지표 자리만 비워 둬요
                ? Visibility(
                    visible: false,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('C', style: chordStyle),
                        if (diagramWidth != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: ChordDiagram(
                              chord: 'C',
                              width: diagramWidth!,
                              showName: false,
                            ),
                          ),
                      ],
                    ),
                  )
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    // 구간을 고르는 중에는 바깥(칸 전체)이 누르는 것을 받아요.
                    onTap: showDiagramOnTap
                        ? () => showChordDiagramSheet(context, chord!)
                        : null,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          beats == null
                              ? Text(chord!, style: chordStyle)
                              : Text.rich(
                                  TextSpan(
                                    text: chord,
                                    children: [_beatsSpan(context)],
                                  ),
                                  style: chordStyle,
                                ),
                          if (diagramWidth != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: ChordDiagram(
                                chord: chord!,
                                width: diagramWidth!,
                                showName: false,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
        // 가사가 있는 줄이면 모든 조각의 높이를 맞추고, 코드만 있는 줄이면 가사 칸을 없애요.
        if (hasAnyLyric) Text(lyric.isEmpty ? ' ' : lyric, style: lyricStyle),
      ],
    );
  }
}
