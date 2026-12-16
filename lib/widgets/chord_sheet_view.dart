import 'package:material_ui/material_ui.dart';

import '../chord/chord_sheet_parser.dart';
import '../chord/chord_transposer.dart';

/// 코드 악보를 "코드는 위, 가사는 아래" 모양으로 그려요.
class ChordSheetView extends StatelessWidget {
  const ChordSheetView({
    super.key,
    required this.lines,
    required this.semitones,
    required this.useFlats,
    this.fontSize = 18,
  });

  final List<SheetLine> lines;

  /// 코드를 몇 반음 옮겨서 보여줄지.
  final int semitones;
  final bool useFlats;
  final double fontSize;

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          switch (line) {
            BlankLine() => SizedBox(height: fontSize * 0.8),
            SectionLine(:final label) => Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 6),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(label,
                      style: TextStyle(
                          fontSize: fontSize * 0.75,
                          fontWeight: FontWeight.bold,
                          color: scheme.onSecondaryContainer)),
                ),
              ),
            LyricLine(:final segments) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    for (final seg in segments)
                      _Segment(
                        chord: seg.chord == null
                            ? null
                            : ChordTransposer.transposeChord(
                                seg.chord!, semitones,
                                useFlats: useFlats),
                        lyric: seg.lyric,
                        chordStyle: chordStyle,
                        lyricStyle: lyricStyle,
                        hasAnyChord: segments.any((s) => s.chord != null),
                      ),
                  ],
                ),
              ),
          },
      ],
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.chord,
    required this.lyric,
    required this.chordStyle,
    required this.lyricStyle,
    required this.hasAnyChord,
  });

  final String? chord;
  final String lyric;
  final TextStyle chordStyle;
  final TextStyle lyricStyle;
  final bool hasAnyChord;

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
            child: Text(chord ?? ' ', style: chordStyle),
          ),
        if (lyric.isNotEmpty) Text(lyric, style: lyricStyle),
      ],
    );
  }
}
