import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../chord/chord_sheet_parser.dart';
import '../chord/chord_transposer.dart';
import '../models/song.dart';
import '../widgets/chord_diagram.dart';
import '../widgets/chord_sheet_view.dart';

/// 곡 하나의 코드 악보 화면.
/// 키 바꾸기, 카포, 글자 크기, 자동 스크롤을 할 수 있어요.
class SongDetailScreen extends StatefulWidget {
  const SongDetailScreen({super.key, required this.song});

  final Song song;

  @override
  State<SongDetailScreen> createState() => _SongDetailScreenState();
}

class _SongDetailScreenState extends State<SongDetailScreen> {
  late final List<SheetLine> _lines = ChordSheetParser.parse(widget.song.sheet);
  final _scrollController = ScrollController();

  int _transpose = 0; // 원래 키에서 몇 반음 올렸는지 (-6 ~ +6)
  late int _capo = widget.song.capo; // 카포 위치 (0 ~ 7)
  double _fontSize = 18;
  _DiagramMode _diagramMode = _DiagramMode.inline;
  bool _autoScroll = false;
  int _scrollSpeed = 2; // 1 ~ 5
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _changeTranspose(int delta) {
    setState(() {
      _transpose += delta;
      if (_transpose > 6) _transpose -= 12;
      if (_transpose < -5) _transpose += 12;
    });
  }

  void _toggleAutoScroll() {
    setState(() => _autoScroll = !_autoScroll);
    _timer?.cancel();
    if (!_autoScroll) return;
    _timer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!_scrollController.hasClients) return;
      final pos = _scrollController.position;
      if (pos.pixels >= pos.maxScrollExtent) {
        _timer?.cancel();
        setState(() => _autoScroll = false);
        return;
      }
      _scrollController.jumpTo(
          (pos.pixels + _scrollSpeed * 0.4).clamp(0, pos.maxScrollExtent));
    });
  }

  /// 이 곡에 나오는 코드들 (나온 순서대로, 중복 없이).
  late final List<String> _usedChords = [
    ...{
      for (final line in _lines)
        if (line is LyricLine)
          for (final seg in line.segments)
            if (seg.chord != null && seg.chord!.isNotEmpty) seg.chord!
    }
  ];

  String _signed(int n) => n > 0 ? '+$n' : '$n';

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final scheme = Theme.of(context).colorScheme;
    final soundingKey =
        ChordTransposer.transposeKey(song.originalKey, song.capo + _transpose);
    final shapeShift = song.capo + _transpose - _capo;
    final shapeKey = ChordTransposer.transposeKey(song.originalKey, shapeShift);

    return Scaffold(
      appBar: AppBar(
        title: Text(song.title),
        actions: [
          PopupMenuButton<_DiagramMode>(
            tooltip: '운지표 보기 방식',
            icon: const Icon(Icons.grid_on),
            initialValue: _diagramMode,
            onSelected: (m) => setState(() => _diagramMode = m),
            itemBuilder: (_) => [
              for (final m in _DiagramMode.values)
                PopupMenuItem(value: m, child: Text(m.label)),
            ],
          ),
          IconButton(
            tooltip: '글자 작게',
            icon: const Icon(Icons.text_decrease),
            onPressed: _fontSize > 12
                ? () => setState(() => _fontSize -= 2)
                : null,
          ),
          IconButton(
            tooltip: '글자 크게',
            icon: const Icon(Icons.text_increase),
            onPressed: _fontSize < 32
                ? () => setState(() => _fontSize += 2)
                : null,
          ),
        ],
      ),
      body: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(song.artist,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 15)),
            const SizedBox(height: 4),
            Text(
              _capo == 0
                  ? '키 $soundingKey'
                      '${_transpose == 0 ? ' (원키)' : ' (원키 ${song.soundingKey}, ${_signed(_transpose)})'}'
                  : '키 $soundingKey'
                      '${_transpose == 0 ? ' (원키)' : ' (원키 ${song.soundingKey}, ${_signed(_transpose)})'}'
                      ' · 카포 $_capo → $shapeKey 코드 모양으로 연주',
              style: TextStyle(
                  color: scheme.primary, fontWeight: FontWeight.bold),
            ),
            if (song.note != null) ...[
              const SizedBox(height: 4),
              Text(song.note!,
                  style:
                      TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
            ],
            if (_diagramMode == _DiagramMode.top) ...[
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final chord in _usedChords
                        .map((c) => ChordTransposer.transposeChord(c, shapeShift,
                            useFlats: ChordTransposer.usesFlats(shapeKey)))
                        .toSet())
                      Padding(
                        padding: const EdgeInsets.only(right: 14),
                        child: GestureDetector(
                          onTap: () => showChordDiagramSheet(context, chord),
                          child: ChordDiagram(chord: chord),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text('코드를 누르면 크게 볼 수 있어요',
                  style: TextStyle(
                      fontSize: 12, color: scheme.onSurfaceVariant)),
            ],
            const SizedBox(height: 16),
            ChordSheetView(
              lines: _lines,
              semitones: shapeShift,
              useFlats: ChordTransposer.usesFlats(shapeKey),
              fontSize: _fontSize,
              inlineDiagrams: _diagramMode == _DiagramMode.inline,
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Wrap(
            alignment: WrapAlignment.spaceEvenly,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              _Stepper(
                label: '키',
                value: _transpose == 0 ? '원키' : _signed(_transpose),
                onMinus: () => _changeTranspose(-1),
                onPlus: () => _changeTranspose(1),
              ),
              _Stepper(
                label: '카포',
                value: '$_capo',
                onMinus: _capo > 0 ? () => setState(() => _capo--) : null,
                onPlus: _capo < 7 ? () => setState(() => _capo++) : null,
              ),
              _Stepper(
                label: '속도',
                value: '$_scrollSpeed',
                onMinus: _scrollSpeed > 1
                    ? () => setState(() => _scrollSpeed--)
                    : null,
                onPlus: _scrollSpeed < 5
                    ? () => setState(() => _scrollSpeed++)
                    : null,
              ),
              FilledButton.icon(
                onPressed: _toggleAutoScroll,
                icon: Icon(_autoScroll ? Icons.pause : Icons.play_arrow),
                label: Text(_autoScroll ? '멈춤' : '자동 스크롤'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
  });

  final String label;
  final String value;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 13)),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: '$label 내리기',
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: onMinus,
        ),
        SizedBox(
          width: 34,
          child: Text(value,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: '$label 올리기',
          icon: const Icon(Icons.add_circle_outline),
          onPressed: onPlus,
        ),
      ],
    );
  }
}

/// 운지표를 어디에 보여줄지.
enum _DiagramMode {
  top('맨 위에 모아 보기'),
  inline('모든 코드 아래에 보기'),
  hidden('운지표 숨기기');

  const _DiagramMode(this.label);
  final String label;
}
