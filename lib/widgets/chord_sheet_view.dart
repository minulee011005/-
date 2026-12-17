import 'package:material_ui/material_ui.dart';

import '../chord/chord_sheet_parser.dart';
import '../chord/chord_transposer.dart';
import 'chord_diagram.dart';

/// 코드 악보를 "코드는 위, 가사는 아래" 모양으로 그려요.
class ChordSheetView extends StatelessWidget {
  const ChordSheetView({
    super.key,
    required this.lines,
    required this.semitones,
    required this.useFlats,
    this.fontSize = 18,
    this.inlineDiagrams = false,
  });

  final List<SheetLine> lines;

  /// 코드를 몇 반음 옮겨서 보여줄지.
  final int semitones;
  final bool useFlats;
  final double fontSize;

  /// 모든 코드 아래에 작은 운지표를 넣을지.
  final bool inlineDiagrams;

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
              _Segment(
                chord: segments[i].chord == null
                    ? null
                    : ChordTransposer.transposeChord(
                        segments[i].chord!,
                        semitones,
                        useFlats: useFlats,
                      ),
                lyric: segments[i].lyric,
                chordStyle: chordStyle,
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
  });

  final String? chord;
  final String lyric;
  final TextStyle chordStyle;
  final TextStyle lyricStyle;
  final bool hasAnyChord;
  final double? diagramWidth;
  final bool hasAnyLyric;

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
                    onTap: () => showChordDiagramSheet(context, chord!),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(chord!, style: chordStyle),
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
