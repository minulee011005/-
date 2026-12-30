import 'package:material_ui/material_ui.dart';

import '../chord/sheet_editing.dart';
import 'audio_file.dart';
import 'guitar_notes.dart';
import 'song_analyzer.dart';

/// 음원 파일을 골라 코드 진행을 뽑고, 악보에 넣을 줄들을 돌려줘요.
/// 넣지 않고 닫으면 null.
///
/// 결과는 화면에 초안으로만 넣어요. 저장은 사용자가 직접 눌러야 해요.
///
/// [onBpm]: "악보에 넣기"를 누르면 찾은 빠르기를 알려 줘요.
Future<List<EditLine>?> showTranscribeSheet(
  BuildContext context, {
  Future<PickedAudio?> Function() pick = pickAudioFile,
  void Function(int bpm)? onBpm,
}) {
  return showModalBottomSheet<List<EditLine>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: _TranscribeSheet(pick: pick, onBpm: onBpm),
    ),
  );
}

class _TranscribeSheet extends StatefulWidget {
  const _TranscribeSheet({required this.pick, this.onBpm});
  final Future<PickedAudio?> Function() pick;
  final void Function(int bpm)? onBpm;

  @override
  State<_TranscribeSheet> createState() => _TranscribeSheetState();
}

class _TranscribeSheetState extends State<_TranscribeSheet> {
  bool _guitarOnly = false;
  bool _busy = false;
  double _progress = 0;
  String? _fileName;
  String? _error;
  SongAnalysis? _result;

  /// 찾은 빠르기를 절반(-1)이나 두 배(1)로 고쳐 읽을지. 0이면 그대로.
  /// 박을 절반·두 배로 세는 건 사람마다도 달라서, 직접 고를 수 있게 해요.
  int _octave = 0;

  Future<void> _pickAndAnalyze() async {
    setState(() {
      _octave = 0;
      _busy = true;
      _progress = 0;
      _error = null;
      _result = null;
      _fileName = null;
    });
    SongAnalysis? result;
    String? error;
    try {
      final audio = await widget.pick();
      if (audio == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      if (mounted) setState(() => _fileName = audio.name);
      // 화면에 "찾고 있어요"가 먼저 보이게 한 박자 쉬어요.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      result = await SongAnalyzer.analyze(
        audio.samples,
        audio.sampleRate,
        noteLevels: _guitarOnly ? guitarNoteLevels : null,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (result == null) {
        error = '코드를 찾지 못했어요. 너무 짧거나 조용한 소리일 수 있어요.';
      }
    } on AudioFileException {
      error = '이 파일은 읽을 수 없어요. mp3, m4a, wav 파일로 해 보세요.';
    } catch (_) {
      error = '분석하다가 문제가 생겼어요. 다시 해 보세요.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = result;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final result = _result;
    // 빠르기를 두 배로 읽으면 같은 코드 한 칸이 두 배의 박이 돼요.
    final scale = _octave < 0
        ? 0.5
        : _octave > 0
        ? 2.0
        : 1.0;
    final bpm = result == null ? 0 : (result.bpm * scale).round();
    final beats = result == null ? 0 : (result.beatsPerChord * scale).round();
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '음원에서 코드 뽑기',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            '노래나 연주 파일에서 빠르기와 코드를 찾아 초안을 만들어요. '
            '파일은 이 기기 안에서만 읽고 어디에도 올리지 않아요.\n'
            '틀린 곳이 있을 수 있으니 넣은 뒤에 직접 고쳐 주세요. '
            '7, sus 같은 꾸밈 코드는 기본 코드(C, Am 등)로 적혀요.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('기타만 녹음한 소리예요'),
            subtitle: const Text('켜면 기타 소리로 학습한 AI 모델로 들어요'),
            value: _guitarOnly,
            onChanged: _busy ? null : (v) => setState(() => _guitarOnly = v),
          ),
          if (_busy) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: _fileName == null ? null : _progress,
            ),
            const SizedBox(height: 8),
            Text(
              _fileName == null ? '파일을 읽고 있어요…' : '코드를 찾고 있어요… $_fileName',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: scheme.error)),
          ],
          if (result != null) ...[
            const SizedBox(height: 8),
            Text(
              '빠르기 약 $bpm BPM · '
              '코드 한 칸은 $beats박 · '
              '코드 ${result.chords.length}칸',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '빠르기가 절반이나 두 배로 잡혔으면 고쳐 주세요.',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton(
                  // 코드 한 칸이 1박보다 짧아지게는 못 해요.
                  onPressed:
                      _octave > -1 &&
                          result.beatsPerChord * (_octave > 0 ? 2 : 1) >= 2
                      ? () => setState(() => _octave--)
                      : null,
                  child: const Text('절반'),
                ),
                TextButton(
                  onPressed: _octave < 1
                      ? () => setState(() => _octave++)
                      : null,
                  child: const Text('두 배'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(maxHeight: 220),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SingleChildScrollView(
                child: Text(
                  result.toSheet().replaceAll('[', '').replaceAll(']', ' '),
                  style: const TextStyle(fontFamily: 'monospace', height: 1.6),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _pickAndAnalyze,
                  icon: const Icon(Icons.audio_file_outlined),
                  label: Text(result == null ? '음원 파일 고르기' : '다른 파일 고르기'),
                ),
              ),
              if (result != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      widget.onBpm?.call(bpm);
                      // 찾은 코드 한 칸의 길이(박)를 코드마다 적어 둬요.
                      Navigator.of(context).pop(
                        EditLine.parse(
                          result.toSheet(),
                          beats: List.filled(result.chords.length, beats),
                        ),
                      );
                    },
                    icon: const Icon(Icons.playlist_add),
                    label: const Text('악보에 넣기'),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
