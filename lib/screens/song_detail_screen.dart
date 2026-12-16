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
        (pos.pixels + _scrollSpeed * 0.4).clamp(0, pos.maxScrollExtent),
      );
    });
  }

  /// 이 곡에 나오는 코드들 (나온 순서대로, 중복 없이).
  late final List<String> _usedChords = [
    ...{
      for (final line in _lines)
        if (line is LyricLine)
          for (final seg in line.segments)
            if (seg.chord != null && seg.chord!.isNotEmpty) seg.chord!,
    },
  ];

  String _signed(int n) => n > 0 ? '+$n' : '$n';

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final scheme = Theme.of(context).colorScheme;
    final soundingKey = ChordTransposer.transposeKey(
      song.originalKey,
      song.capo + song.tuning + _transpose,
    );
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
      // 악보의 빈 곳을 누르면 자동 스크롤 시작/멈춤 (코드를 누르면 운지표가 떠요)
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleAutoScroll,
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song.artist,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 15),
              ),
              const SizedBox(height: 4),
              Text(
                _capo == 0
                    ? '키 $soundingKey'
                          '${_transpose == 0 ? ' (원키)' : ' (원키 ${song.soundingKey}, ${_signed(_transpose)})'}'
                    : '키 $soundingKey'
                          '${_transpose == 0 ? ' (원키)' : ' (원키 ${song.soundingKey}, ${_signed(_transpose)})'}'
                          ' · 카포 $_capo → $shapeKey 코드 모양으로 연주',
                style: TextStyle(
                  color: scheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (song.note != null) ...[
                const SizedBox(height: 4),
                Text(
                  song.note!,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ],
              if (_diagramMode == _DiagramMode.top) ...[
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final chord
                          in _usedChords
                              .map(
                                (c) => ChordTransposer.transposeChord(
                                  c,
                                  shapeShift,
                                  useFlats: ChordTransposer.usesFlats(shapeKey),
                                ),
                              )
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
                Text(
                  '코드를 누르면 크게 볼 수 있어요',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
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
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: LayoutBuilder(
            builder: (context, box) {
              final controls = [
                _ControlCard(
                  icon: const Icon(Icons.music_note, size: 14),
                  label: '키',
                  value: _transpose == 0 ? '원키' : _signed(_transpose),
                  onMinus: () => _changeTranspose(-1),
                  onPlus: () => _changeTranspose(1),
                ),
                _ControlCard(
                  icon: const _CapoIcon(),
                  label: '카포',
                  value: _capo == 0 ? '없음' : '$_capo',
                  onMinus: _capo > 0 ? () => setState(() => _capo--) : null,
                  onPlus: _capo < 7 ? () => setState(() => _capo++) : null,
                ),
                _ControlCard(
                  icon: const Icon(Icons.speed, size: 14),
                  label: '스크롤 속도',
                  value: '$_scrollSpeed',
                  onMinus: _scrollSpeed > 1
                      ? () => setState(() => _scrollSpeed--)
                      : null,
                  onPlus: _scrollSpeed < 5
                      ? () => setState(() => _scrollSpeed++)
                      : null,
                ),
              ];
              final play = SizedBox(
                height: 40,
                child: FilledButton.icon(
                  onPressed: _toggleAutoScroll,
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  icon: Icon(
                    _autoScroll ? Icons.pause : Icons.play_arrow,
                    size: 20,
                  ),
                  label: Text(_autoScroll ? '자동 스크롤 멈춤' : '자동 스크롤 시작'),
                ),
              );
              final row = Row(
                children: [
                  for (final c in controls) ...[
                    Expanded(child: c),
                    if (c != controls.last) const SizedBox(width: 8),
                  ],
                ],
              );
              // 넓은 화면은 한 줄, 휴대폰은 두 줄
              if (box.maxWidth >= 720) {
                return Row(
                  children: [
                    Expanded(flex: 3, child: row),
                    const SizedBox(width: 8),
                    Expanded(child: play),
                  ],
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [row, const SizedBox(height: 6), play],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 이름표 + [ - 값 + ] 버튼이 한 상자에 들어 있는 조절 버튼.
class _ControlCard extends StatelessWidget {
  const _ControlCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
  });

  final Widget icon;
  final String label;
  final String value;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 2),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTheme(
                data: IconThemeData(color: scheme.primary),
                child: icon,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _RoundButton(
                icon: Icons.remove,
                tooltip: '$label 내리기',
                onTap: onMinus,
              ),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
              _RoundButton(
                icon: Icons.add,
                tooltip: '$label 올리기',
                onTap: onPlus,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.primary,
        disabledBackgroundColor: scheme.surface.withValues(alpha: 0.5),
        minimumSize: const Size(30, 30),
        maximumSize: const Size(30, 30),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon, size: 18),
    );
  }
}

/// 카포 아이콘: 기타 지판(가로줄 = 줄, 세로줄 = 프렛) 위에 카포가 걸린 모양.
class _CapoIcon extends StatelessWidget {
  const _CapoIcon();

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color ?? Colors.black;
    return CustomPaint(size: const Size(18, 14), painter: _CapoPainter(color));
  }
}

class _CapoPainter extends CustomPainter {
  _CapoPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final thin = Paint()
      ..color = color.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    final top = size.height * 0.18, bottom = size.height * 0.82;
    // 줄 4개
    for (var i = 0; i < 4; i++) {
      final y = top + (bottom - top) * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), thin);
    }
    // 프렛 3개
    for (final x in [0.12, 0.5, 0.88]) {
      canvas.drawLine(
        Offset(size.width * x, top),
        Offset(size.width * x, bottom),
        thin,
      );
    }
    // 카포 (굵은 막대)
    canvas.drawRRect(
      RRect.fromLTRBR(
        size.width * 0.27,
        0,
        size.width * 0.43,
        size.height,
        const Radius.circular(2),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_CapoPainter old) => old.color != color;
}

/// 운지표를 어디에 보여줄지.
enum _DiagramMode {
  top('맨 위에 모아 보기'),
  inline('모든 코드 아래에 보기'),
  hidden('운지표 숨기기');

  const _DiagramMode(this.label);
  final String label;
}
