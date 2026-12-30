import 'package:material_ui/material_ui.dart';

import '../chord/key_detector.dart';
import '../chord/sheet_editing.dart';
import '../data/admin_auth.dart';
import '../data/song_repository.dart';
import '../models/song.dart';
import '../transcribe/audio_file.dart';
import '../transcribe/sheet_photo.dart';
import '../transcribe/sheet_photo_sheet.dart';
import '../transcribe/transcribe_sheet.dart';

/// 곡 추가/편집 화면.
///
/// 줄마다 가사를 입력하고, 코드를 고른 뒤 가사의 글자를 누르면
/// 그 글자 위에 코드가 붙어요.
class SongEditorScreen extends StatefulWidget {
  const SongEditorScreen({super.key, this.song, required this.repository});

  /// null이면 새 곡.
  final Song? song;
  final SongRepository repository;

  @override
  State<SongEditorScreen> createState() => _SongEditorScreenState();
}

class _SongEditorScreenState extends State<SongEditorScreen> {
  late final _title = TextEditingController(text: widget.song?.title ?? '');
  late final _artist = TextEditingController(text: widget.song?.artist ?? '');
  late int _capo = widget.song?.capo ?? 0;
  late final _bpm = TextEditingController(
    text: widget.song?.bpm?.toString() ?? '',
  );
  late final List<EditLine> _lines = widget.song == null
      ? [EditLine()]
      : EditLine.parse(widget.song!.sheet, beats: widget.song!.beats);
  bool _saving = false;

  /// 시험 중인 기능을 보여줄지 (관리자만). 편집하는 동안에는 바뀌지 않아요.
  final _preview = AdminAuth.showPreview;

  /// 새 곡의 id. 저장에 실패해서 다시 시도해도 같은 곡으로 저장되게 한 번만 정해요.
  late final _newId = 'user-${DateTime.now().millisecondsSinceEpoch}';

  /// 화면을 열었을 때의 내용. 지금 내용과 다르면 "저장 안 한 내용이 있다"고 봐요.
  late final String _opened = _draft();

  String _draft() => [
    _title.text,
    _artist.text,
    '$_capo',
    _bpm.text.trim(),
    EditLine.join(_lines),
    '${EditLine.joinBeats(_lines)}',
  ].join('\u0000');

  /// 저장하지 않은 내용이 있으면 나가기 전에 물어봐요.
  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('저장하지 않고 나갈까요?'),
        content: const Text('나가면 지금까지 입력한 내용이 사라져요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('나가기'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('계속 편집'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  @override
  void initState() {
    super.initState();
    _opened; // 처음 내용을 기억해 둬요.
    for (final field in [_title, _artist, _bpm]) {
      field.addListener(_onEdit);
    }
  }

  // 글자를 고치면 "저장 안 한 내용이 있는지"를 다시 봐요.
  void _onEdit() => setState(() {});

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    _bpm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('곡 제목을 입력해 주세요')));
      return;
    }
    // 빠르기는 비워 둘 수 있어요. 적었다면 쓸 수 있는 범위인지 봐요.
    final bpmText = _bpm.text.trim();
    final bpm = int.tryParse(bpmText);
    if (bpmText.isNotEmpty &&
        (bpm == null || bpm < Song.minBpm || bpm > Song.maxBpm)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('빠르기는 ${Song.minBpm}~${Song.maxBpm} 사이 숫자로 적거나 비워 주세요'),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    final base = widget.song;
    final sheet = EditLine.join(_lines);
    final song = Song(
      id: base?.id ?? _newId,
      title: _title.text.trim(),
      artist: _artist.text.trim(),
      // 코드를 안 바꿨으면 원래 키를 그대로 둬요.
      originalKey: base != null && sheet.trim() == base.sheet.trim()
          ? base.originalKey
          : KeyDetector.detect(sheet),
      sheet: sheet,
      capo: _capo,
      tuning: base?.tuning ?? 0,
      // '가사를 넣어 달라'는 안내는 가사를 넣으면 필요 없어요.
      note: (base?.note?.contains('가사는 직접 입력') ?? false) ? null : base?.note,
      bpm: bpm,
      beats: EditLine.joinBeats(_lines),
    );
    // 저장 공간에 들어간 걸 확인할 때까지는 이 화면을 닫지 않아요 (입력한 내용 보호).
    while (true) {
      final kept = await widget.repository.saveSong(song);
      if (!mounted) return;
      if (kept) break;
      final retry = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('저장에 실패했어요'),
          content: const Text(
            '온라인 저장 공간에 저장되지 않았어요. 입력한 내용은 이 화면에 그대로 있어요.\n'
            '인터넷 연결과 관리자 로그인 상태를 확인하고 다시 시도해 주세요.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('화면으로 돌아가기'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('다시 시도'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (retry != true) {
        setState(() => _saving = false);
        return;
      }
    }
    Navigator.of(context).pop(song);
  }

  void _insert(int at, EditLine line) =>
      setState(() => _lines.insert(at, line));

  /// 줄 순서 바꾸기: [delta]가 -1이면 위로, 1이면 아래로.
  void _move(int index, int delta) {
    final to = index + delta;
    if (to < 0 || to >= _lines.length) return;
    setState(() {
      final line = _lines.removeAt(index);
      _lines.insert(to, line);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dirty = _draft() != _opened;
    return PopScope(
      // 고친 것이 없으면 그냥 나가고, 있으면 먼저 물어봐요.
      canPop: !dirty || !_preview,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: _scaffold(scheme),
    );
  }

  Widget _scaffold(ColorScheme scheme) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.song == null ? '새 곡 추가' : '곡 편집'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.check, size: 18),
              label: const Text('저장'),
            ),
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        itemCount: _lines.length + 2,
        itemBuilder: (context, i) {
          if (i == 0) return _infoCard(scheme);
          if (i == _lines.length + 1) return _addButtons();
          final index = i - 1;
          final line = _lines[index];
          return _LineCard(
            key: ObjectKey(line),
            number: index + 1,
            preview: _preview,
            line: line,
            onChanged: () => setState(() {}),
            onDelete: () => setState(() => _lines.removeAt(index)),
            onMoveUp: index > 0 ? () => _move(index, -1) : null,
            onMoveDown: index < _lines.length - 1
                ? () => _move(index, 1)
                : null,
            onInsertBelow: () => _insert(index + 1, EditLine()),
          );
        },
      ),
    );
  }

  Widget _infoCard(ColorScheme scheme) {
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHigh,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            TextField(
              controller: _title,
              decoration: const InputDecoration(labelText: '곡 제목'),
            ),
            TextField(
              controller: _artist,
              decoration: const InputDecoration(labelText: '가수'),
            ),
            const SizedBox(height: 8),
            // 좁은 화면에서는 빠르기와 카포가 두 줄로 나뉘어요.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: _preview
                    ? WrapAlignment.spaceBetween
                    : WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  if (_preview)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('빠르기'),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 64,
                          child: Semantics(
                            label: '빠르기 (BPM)',
                            child: TextField(
                              controller: _bpm,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              decoration: const InputDecoration(
                                isDense: true,
                                hintText: '없음',
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Text('BPM'),
                      ],
                    ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('카포'),
                      IconButton(
                        tooltip: '카포 내리기',
                        onPressed: _capo > 0
                            ? () => setState(() => _capo--)
                            : null,
                        icon: const Icon(Icons.remove),
                      ),
                      Text(
                        _capo == 0 ? '없음' : '$_capo',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      IconButton(
                        tooltip: '카포 올리기',
                        onPressed: _capo < 9
                            ? () => setState(() => _capo++)
                            : null,
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '줄마다 가사를 쓰고, 아래 코드 버튼을 고른 뒤 가사의 글자를 누르면 그 글자 위에 코드가 붙어요.'
              '${_preview ? ' 고른 코드를 몇 박 치는지는 옆의 "길이"에서 정해요.' : ''}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  /// 앞에서 입력한 줄을 골라 가사와 코드를 그대로 맨 아래에 복사해요.
  Future<void> _copyLine() async {
    final choices = [
      for (var i = 0; i < _lines.length; i++)
        if (!_lines[i].blank && _lines[i].section == null) i,
    ];
    if (choices.isEmpty) return;
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                '몇 번째 줄을 복사할까요?',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            for (final i in choices)
              ListTile(
                leading: CircleAvatar(radius: 14, child: Text('${i + 1}')),
                title: Text(
                  _lines[i].hasLyric ? _lines[i].lyric : '(코드만 있는 줄)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  _lines[i].chordsText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.of(context).pop(i),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    final src = _lines[picked];
    _insert(
      _lines.length,
      EditLine(
        lyric: src.lyric,
        chords: [...src.chords],
        positions: [...src.positions],
        beats: [...src.beats],
      ),
    );
  }

  /// 음원이나 사진에서 읽어 온 줄들을 초안으로 넣어요 (저장은 따로 눌러야 해요).
  Future<void> _addDraft(Future<List<EditLine>?> Function() read) async {
    final lines = await read();
    if (lines == null || lines.isEmpty || !mounted) return;
    setState(() {
      // 아무것도 안 적은 새 곡이면 빈 첫 줄을 치우고 넣어요.
      final empty =
          _lines.length == 1 && !_lines[0].hasLyric && _lines[0].chords.isEmpty;
      if (empty) _lines.clear();
      _lines.addAll(lines);
    });
  }

  Widget _addButtons() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: () => _insert(_lines.length, EditLine()),
            icon: const Icon(Icons.add),
            label: const Text('줄 추가'),
          ),
          OutlinedButton.icon(
            onPressed: _copyLine,
            icon: const Icon(Icons.content_copy, size: 18),
            label: const Text('줄 복사'),
          ),
          if (_preview && canPickAudioFile)
            OutlinedButton.icon(
              onPressed: () => _addDraft(
                () => showTranscribeSheet(
                  context,
                  // 빠르기 칸이 비어 있을 때만 찾은 빠르기를 채워요.
                  onBpm: (bpm) {
                    if (_bpm.text.trim().isEmpty) _bpm.text = '$bpm';
                  },
                ),
              ),
              icon: const Icon(Icons.audio_file_outlined, size: 18),
              label: const Text('음원에서 코드 뽑기'),
            ),
          if (_preview && canReadSheetPhoto)
            OutlinedButton.icon(
              onPressed: () => _addDraft(() => showSheetPhotoSheet(context)),
              icon: const Icon(Icons.photo_outlined, size: 18),
              label: const Text('사진에서 악보 읽기'),
            ),
          // 이 기기에서 안 되는 기능은 어디서 되는지 알려 줘요.
          if (_preview && (!canPickAudioFile || !canReadSheetPhoto))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${[if (!canPickAudioFile) '음원에서 코드 뽑기', if (!canReadSheetPhoto) '사진에서 악보 읽기'].join('와 ')}는 '
                '이 기기에서는 아직 쓸 수 없어요. 웹(yeojurinno.com)에서 쓸 수 있어요.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 악보 한 줄 편집 카드.
class _LineCard extends StatefulWidget {
  const _LineCard({
    super.key,
    required this.number,
    required this.preview,
    required this.line,
    required this.onChanged,
    required this.onDelete,
    this.onMoveUp,
    this.onMoveDown,
    this.onInsertBelow,
  });

  final int number;

  /// 시험 중인 기능(코드 길이, 쉼)을 보여줄지.
  final bool preview;
  final EditLine line;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  /// 맨 위 줄이면 null (위로 못 옮겨요).
  final VoidCallback? onMoveUp;

  /// 맨 아래 줄이면 null.
  final VoidCallback? onMoveDown;
  final VoidCallback? onInsertBelow;

  @override
  State<_LineCard> createState() => _LineCardState();
}

class _LineCardState extends State<_LineCard> {
  late final _lyric = TextEditingController(text: widget.line.lyric);
  late final _chords = TextEditingController(text: widget.line.chordsText);
  int? _selected;

  EditLine get line => widget.line;

  @override
  void initState() {
    super.initState();
    _selected = _firstUnplaced();
  }

  @override
  void dispose() {
    _lyric.dispose();
    _chords.dispose();
    super.dispose();
  }

  int? _firstUnplaced() {
    final i = line.positions.indexOf(null);
    return i < 0 ? (line.chords.isEmpty ? null : 0) : i;
  }

  void _place(int pos) {
    final sel = _selected;
    if (sel == null || sel >= line.chords.length) return;
    setState(() {
      line.positions[sel] = pos;
      // 다음 코드를 자동으로 골라요.
      if (sel + 1 < line.chords.length) _selected = sel + 1;
    });
    widget.onChanged();
  }

  /// 줄 순서 바꾸기 + 아래에 줄 넣기 버튼.
  List<Widget> _lineTools() => [
    IconButton(
      tooltip: '위로 옮기기',
      visualDensity: VisualDensity.compact,
      onPressed: widget.onMoveUp,
      icon: const Icon(Icons.arrow_upward, size: 20),
    ),
    IconButton(
      tooltip: '아래로 옮기기',
      visualDensity: VisualDensity.compact,
      onPressed: widget.onMoveDown,
      icon: const Icon(Icons.arrow_downward, size: 20),
    ),
    IconButton(
      tooltip: '아래에 줄 넣기',
      visualDensity: VisualDensity.compact,
      onPressed: widget.onInsertBelow,
      icon: const Icon(Icons.playlist_add, size: 20),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (line.blank || line.section != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Divider(color: scheme.outlineVariant)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                line.section ?? '빈 줄',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
            Expanded(child: Divider(color: scheme.outlineVariant)),
            ..._lineTools(),
            IconButton(
              tooltip: '빈 줄 지우기',
              onPressed: widget.onDelete,
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
      );
    }

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '${widget.number}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _chords,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: '코드 (띄어쓰기로 구분)',
                    ),
                    onChanged: (v) {
                      setState(() {
                        final before = _selected;
                        line.setChordsText(v);
                        // 고른 코드는 순서가 밀려도 같은 코드를 따라가요.
                        final sources = line.lastSources;
                        final at = before == null
                            ? -1
                            : sources.indexOf(before);
                        _selected = at >= 0 ? at : null;
                        // 자리를 이미 정한 코드를 고른 채로 새 코드를 넣었으면,
                        // 새 코드를 골라서 바로 자리를 정할 수 있게 해요.
                        final added = sources.indexOf(null);
                        if (added >= 0 &&
                            (_selected == null ||
                                line.positions[_selected!] != null)) {
                          _selected = added;
                        }
                        _selected ??= _firstUnplaced();
                      });
                      widget.onChanged();
                    },
                  ),
                ),
                ..._lineTools(),
                IconButton(
                  tooltip: '이 줄 지우기',
                  onPressed: widget.onDelete,
                  icon: const Icon(Icons.delete_outline, size: 20),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextField(
                controller: _lyric,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: '가사 (비우면 코드만 있는 줄)',
                ),
                onChanged: (v) {
                  setState(() => line.setLyric(v));
                  widget.onChanged();
                },
              ),
            ),
            if (line.chords.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (var i = 0; i < line.chords.length; i++)
                    _chordChip(i, scheme),
                  if (widget.preview) _beatsButton(scheme),
                  if (widget.preview)
                    Tooltip(
                      message: '쉼 넣기 (반주 없이 쉬는 칸)',
                      child: InkWell(
                        onTap: _addRest,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(color: scheme.outlineVariant),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '+ 쉼',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (line.hasLyric && line.chords.isNotEmpty) ...[
              const SizedBox(height: 10),
              _placementRow(scheme),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chordChip(int i, ColorScheme scheme) {
    final selected = _selected == i;
    final placed = line.positions[i] != null;
    return GestureDetector(
      onLongPress: () {
        setState(() => line.positions[i] = null);
        widget.onChanged();
      },
      child: ChoiceChip(
        label: Text(
          line.beats[i] == null
              ? line.chords[i]
              : '${line.chords[i]} · ${line.beats[i]}박',
        ),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => setState(() => _selected = i),
        avatar: placed && line.hasLyric
            ? Icon(Icons.check, size: 14, color: scheme.primary)
            : null,
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  /// 고른 코드의 길이(박)를 정하는 버튼. 코드 버튼들 옆에 붙어요.
  Widget _beatsButton(ColorScheme scheme) {
    final sel = _selected;
    if (sel == null || sel >= line.chords.length) {
      return const SizedBox.shrink();
    }
    final current = line.beats[sel];
    return PopupMenuButton<int>(
      tooltip: '${line.chords[sel]}를 몇 박 치는지 정하기',
      // 0 = 안 정함
      onSelected: (value) {
        setState(() => line.setBeats(sel, value == 0 ? null : value));
        widget.onChanged();
      },
      itemBuilder: (context) => [
        for (final beats in const [0, 1, 2, 3, 4, 6, 8])
          CheckedPopupMenuItem(
            value: beats,
            checked: (current ?? 0) == beats,
            child: Text(beats == 0 ? '안 정함 (연습할 때 고른 길이)' : '$beats박'),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.timer_outlined, size: 14, color: scheme.primary),
            const SizedBox(width: 4),
            Text(
              current == null ? '길이' : '$current박',
              style: TextStyle(fontSize: 12, color: scheme.primary),
            ),
            Icon(Icons.arrow_drop_down, size: 16, color: scheme.primary),
          ],
        ),
      ),
    );
  }

  /// 반주 없이 쉬는 칸(N.C.)을 이 줄의 코드 끝에 넣어요.
  void _addRest() {
    final text = _chords.text.trim();
    _chords.text = text.isEmpty ? 'N.C.' : '$text N.C.';
    setState(() {
      line.setChordsText(_chords.text);
      _selected = line.chords.length - 1;
    });
    widget.onChanged();
  }

  /// 가사 글자들. 누르면 고른 코드가 그 글자 위로 가요.
  Widget _placementRow(ColorScheme scheme) {
    final chars = line.lyric.characters.toList();
    final above = <int, List<String>>{};
    for (var i = 0; i < line.chords.length; i++) {
      final p = line.positions[i];
      if (p != null) above.putIfAbsent(p, () => []).add(line.chords[i]);
    }
    // 글자 인덱스(코드 유닛 기준)로 맞추기
    var offset = 0;
    final cells = <Widget>[];
    for (final ch in [...chars, '⏎']) {
      final pos = offset;
      final isEnd = ch == '⏎';
      offset += isEnd ? 0 : ch.length;
      final names = above[pos];
      cells.add(
        InkWell(
          onTap: () => _place(pos),
          borderRadius: BorderRadius.circular(4),
          child: Container(
            constraints: const BoxConstraints(minWidth: 22),
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            decoration: BoxDecoration(
              color: names != null
                  ? scheme.primaryContainer
                  : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  names?.join(' ') ?? ' ',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: scheme.primary,
                  ),
                ),
                Text(
                  isEnd ? '끝' : (ch == ' ' ? '␣' : ch),
                  style: TextStyle(
                    fontSize: 16,
                    color: isEnd || ch == ' '
                        ? scheme.onSurfaceVariant.withValues(alpha: 0.6)
                        : scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Wrap(spacing: 2, runSpacing: 4, children: cells);
  }
}
