import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../chord/capo_advisor.dart';
import '../chord/chord_sheet_parser.dart';
import '../chord/chord_transposer.dart';
import '../data/admin_auth.dart';
import '../data/song_repository.dart';
import '../models/song.dart';
import '../practice/audio/practice_audio.dart';
import '../practice/change_drill_sheet.dart';
import '../practice/chord_judge.dart';
import '../practice/daily_plan.dart';
import '../practice/practice_bar.dart';
import '../practice/practice_coach.dart';
import '../practice/practice_coach_sheet.dart';
import '../practice/practice_controller.dart';
import '../practice/practice_prefs.dart';
import '../practice/practice_timeline.dart';
import '../practice/strum_pattern.dart';
import '../widgets/chord_sheet_view.dart';
import 'song_editor_screen.dart';

/// 곡 하나의 코드 악보 화면.
/// 키 바꾸기, 카포, 글자 크기, 자동 스크롤을 할 수 있어요.
/// 연습 모드를 켜면 메트로놈에 맞춰 코드를 따라가고, 마이크로 코드와 박자를 판정해요.
class SongDetailScreen extends StatefulWidget {
  const SongDetailScreen({
    super.key,
    required this.song,
    this.repository = const LocalSongRepository(),
    this.practiceAudio,
    this.plan,
  });

  /// 오늘의 연습에서 골라서 들어왔으면 그 연습. 화면이 열리면 연습 모드를 켜고 준비해 둬요.
  final PlanItem? plan;

  final Song song;
  final SongRepository repository;

  /// 연습 모드에서 쓸 소리 장치. 비우면 기기에 맞는 것을 써요 (테스트에서 바꿔 끼워요).
  final PracticeAudio? practiceAudio;

  @override
  State<SongDetailScreen> createState() => _SongDetailScreenState();
}

class _SongDetailScreenState extends State<SongDetailScreen> {
  late Song _song = widget.song;
  late List<SheetLine> _lines = ChordSheetParser.parse(_song.sheet);

  /// 코드만 먼저 넣고 가사는 직접 넣기로 한 곡만 편집할 수 있어요.
  /// 가사를 넣고 저장하면 안내 문구가 지워져서 버튼도 사라져요.
  bool get _needsLyrics => _song.note?.contains('가사는 직접 입력') ?? false;
  final _scrollController = ScrollController();

  int _transpose = 0; // 원래 키에서 몇 반음 올렸는지 (-6 ~ +6)
  late int _capo = _song.capo; // 카포 위치 (0 ~ 7)
  double _fontSize = 18;
  bool _showDiagrams = true;
  bool _autoScroll = false;
  int _scrollSpeed = 4; // 1 ~ 7 (1, 2는 아주 느린 단계)

  /// 단계별로 50ms마다 내려가는 픽셀 수.
  static const _speedSteps = [0.15, 0.25, 0.4, 0.8, 1.2, 1.6, 2.0];
  Timer? _timer;

  /// 연습 모드가 켜져 있으면 그 진행 상태. 꺼져 있으면 null.
  PracticeController? _practice;
  final _activeKey = GlobalKey();
  int _followedStep = -1;

  /// 지금까지의 연습 기록 (이 기기에만 저장).
  PracticeHistory _history = PracticeHistory();
  SessionRecord? _lastSession;
  PracticeSummary? _recordedSummary;

  /// 결과 창에 아직 안 보여 준 새 기록이 있는지.
  bool _hasNewSession = false;

  /// 이번에 시작한 뒤로 구간을 끝까지 친 바퀴가 [_lastSession]에 있는지.
  bool _lapShown = false;
  bool _wasRunning = false;

  /// 마지막으로 저장한 박자 보정값(초). 바뀌면 바로 저장하려고 기억해 둬요.
  double? _savedLatency;

  Future<void> _togglePractice() async {
    final current = _practice;
    if (current != null) {
      current.stop(); // 치던 중이면 여기까지를 기록에 남겨요.
      _savePractice(current);
      current.removeListener(_onPractice);
      setState(() => _practice = null);
      current.dispose();
      return;
    }
    if (_autoScroll) _toggleAutoScroll();
    final prefs = await PracticePrefs.load(_song.id, songBpm: _song.bpm);
    final history = await PracticeHistory.load();
    if (!mounted || _practice != null) return;
    _history = history;
    _lastSession = null;
    _recordedSummary = null;
    _hasNewSession = false;
    _lapShown = false;
    _wasRunning = false;
    final audio = widget.practiceAudio ?? createPracticeAudio();
    final controller = PracticeController(
      audio: audio,
      steps: buildPracticeSteps(_lines, beats: _song.beats),
      bpm: prefs.bpm,
      homeBpm: prefs.homeBpm,
      beatsPerBar: prefs.beatsPerBar,
      beatsPerChord: prefs.beatsPerChord,
      sound: prefs.sound && audio.canPlaySound,
      judgeMode: prefs.useModel ? JudgeMode.model : JudgeMode.rules,
      strum: StrumPattern.parse(prefs.strum),
    )..setFollowBySound(prefs.followBySound);
    if (prefs.latencyMs != null) controller.setLatency(prefs.latencyMs! / 1000);
    _savedLatency = controller.latencyCustom ? controller.latency : null;
    controller.addListener(_onPractice);
    _followedStep = -1;
    setState(() => _practice = controller);
  }

  void _savePractice(PracticeController c) {
    PracticePrefs(
      bpm: c.bpm,
      homeBpm: c.homeBpm,
      beatsPerBar: c.beatsPerBar,
      beatsPerChord: c.beatsPerChord,
      sound: c.sound,
      latencyMs: c.latencyCustom ? (c.latency * 1000).round() : null,
      followBySound: c.followBySound,
      useModel: c.judgeMode == JudgeMode.model,
      strum: c.strumCode,
    ).save(_song.id);
  }

  void _showCoach() {
    final c = _practice;
    if (c == null) return;
    showCoachSheet(
      context,
      controller: c,
      history: _history,
      songId: _song.id,
      session: _lastSession,
      // 결과 창에서 악보의 다른 자리로 옮기면 화면도 그 자리를 따라가요.
      onMove: () => _followedStep = -1,
    );
  }

  /// 연습 중 코드가 넘어가면 화면이 그 칸을 따라가요.
  /// 연습을 마치면 결과를 기록하고 결과 창을 띄워요.
  void _onPractice() {
    final c = _practice;
    if (c == null) return;
    // 박자 보정을 새로 맞췄으면 바로 저장해요 (연습 모드를 끄기 전에 창을 닫아도 남게).
    if (c.latencyCustom && c.latency != _savedLatency) {
      _savedLatency = c.latency;
      _savePractice(c);
    }
    if (c.running && !_wasRunning) _lapShown = false; // 새로 시작했어요.
    _wasRunning = c.running;
    // 방금 끝난 바퀴들을 기록에 더해요 (구간 반복이면 한 바퀴씩).
    if (c.newPasses.isNotEmpty) {
      final loop = c.loop;
      for (final pass in c.newPasses) {
        final session = _history.addPass(_song.id, c, pass);
        if (session == null) continue;
        // 구간을 반복하다 중간에 멈춘 조각보다는, 끝까지 친 마지막 바퀴를 보여 줘요.
        final piece = loop != null && !pass.complete;
        if (!piece || !_lapShown) _lastSession = session;
        if (loop != null && pass.complete) _lapShown = true;
        _hasNewSession = true;
      }
      c.newPasses.clear();
      _history.save();
    }
    final summary = c.summary;
    if (summary != null && !identical(summary, _recordedSummary)) {
      _recordedSummary = summary;
      if (_hasNewSession) {
        _hasNewSession = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          // 그사이에 다시 시작했으면 띄우지 않아요.
          // 한 줄씩 확인이나 구간 고르기를 하려고 멈춘 거면 그 위에 결과 창을 겹치지 않아요.
          if (mounted &&
              _practice == c &&
              identical(c.summary, summary) &&
              c.probe == null &&
              !c.calibrating &&
              !c.drillOpen &&
              !c.selectingLoop) {
            _showCoach();
          }
        });
      }
    }
    if (c.step == _followedStep) return;
    _followedStep = c.step;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _activeKey.currentContext;
      if (target == null || !mounted) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.35,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    AdminAuth.canEdit.addListener(_onAdminChanged);
    final plan = widget.plan;
    if (plan != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _preparePlan(plan));
    }
  }

  /// 오늘의 연습에서 고른 것을 준비해요: 연습 모드를 켜고, 막힌 곳을 구간으로 잡거나
  /// 전환 훈련 창을 열어요. 시작은 사용자가 눌러요.
  Future<void> _preparePlan(PlanItem plan) async {
    if (!mounted || !AdminAuth.showPreview) return;
    if (_practice == null) await _togglePractice();
    // 화면을 한 번 그린 뒤에 해요: 카포와 튜닝(어느 음높이로 들을지)을 화면을 그릴 때
    // 연습 진행에 넘겨주기 때문에, 그 전에 훈련 창을 열면 카포가 없는 것으로 들어요.
    await WidgetsBinding.instance.endOfFrame;
    final c = _practice;
    if (c == null || !mounted || c.steps.isEmpty) return;
    final at = plan.index;
    switch (plan.kind) {
      case PlanKind.drill:
        if (at != null && at < c.steps.length) {
          await showChangeDrillAt(context, c, at);
        }
      case PlanKind.spot:
        // 결과 창이 권하는 것과 같은 조건으로 (그 자리만, 느리게).
        final next = NextAction.choose(
          c: c,
          history: _history,
          songId: _song.id,
        );
        if (next != null && next.loop != null) {
          final bpm = c.bpm;
          next.apply(c);
          // 이미 느리게 해 둔 곡은 더 낮추지 않아요 (열 때마다 20%씩 내려가지 않게).
          if (bpm < c.homeBpm) c.setBpm(bpm);
        } else if (at != null && at < c.steps.length) {
          c.setLoop(at > 0 ? at - 1 : 0, at);
        }
        _followedStep = -1;
        _onPractice();
      case PlanKind.song:
        c.clearLoop();
        c.nudge(-c.step);
    }
  }

  // 로그인/로그아웃하면 관리자에게만 보이는 것을 다시 그려요.
  void _onAdminChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AdminAuth.canEdit.removeListener(_onAdminChanged);
    final practice = _practice;
    if (practice != null) {
      practice.stop(); // 치던 중이면 여기까지를 기록에 남겨요.
      _savePractice(practice);
      practice.removeListener(_onPractice);
      practice.dispose();
    }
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
        (pos.pixels + _speedSteps[_scrollSpeed - 1]).clamp(
          0,
          pos.maxScrollExtent,
        ),
      );
    });
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('곡을 삭제할까요?'),
        content: Text('"${_song.title}"을(를) 지우면 되돌릴 수 없어요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final deleted = await widget.repository.deleteSong(_song.id);
    if (!mounted) return;
    if (deleted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('"${_song.title}"을(를) 삭제했어요')));
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('삭제하지 못했어요. 관리자 로그인과 인터넷 연결을 확인해 주세요.')),
      );
    }
  }

  Future<void> _edit() async {
    if (_practice != null) await _togglePractice();
    if (!mounted) return;
    final updated = await Navigator.of(context).push<Song>(
      MaterialPageRoute(
        builder: (_) =>
            SongEditorScreen(song: _song, repository: widget.repository),
      ),
    );
    if (updated == null || !mounted) return;
    setState(() {
      _song = updated;
      _lines = ChordSheetParser.parse(updated.sheet);
      _capo = updated.capo;
    });
  }

  String _signed(int n) => n > 0 ? '+$n' : '$n';

  /// 코드마다의 길이 (곡에 적혀 있고, 악보의 코드 수와 맞을 때만).
  List<int?>? get _stepBeats {
    final beats = _song.beats;
    if (beats == null || !AdminAuth.showPreview) return null;
    final steps = buildPracticeSteps(_lines, beats: beats);
    return steps.any((s) => s.beats != null)
        ? [for (final s in steps) s.beats]
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final song = _song;
    final scheme = Theme.of(context).colorScheme;
    final soundingKey = ChordTransposer.transposeKey(
      song.originalKey,
      song.capo + song.tuning + _transpose,
    );
    final shapeShift = song.capo + _transpose - _capo;
    final shapeKey = ChordTransposer.transposeKey(song.originalKey, shapeShift);
    final useFlats = ChordTransposer.usesFlats(shapeKey);
    // 같은 소리를 바레 코드 없이 (또는 덜) 칠 수 있는 카포 자리가 있으면 알려 줘요.
    // 아직 시험 중이라 관리자에게만 보여요.
    final capoChords = AdminAuth.showPreview
        ? [
            for (final step in buildPracticeSteps(_lines))
              if (!step.isRest) step.chord,
          ]
        : const <String>[];
    final capoNow = capoChords.isEmpty
        ? null
        : CapoAdvisor.at(
            _capo,
            capoChords,
            key: song.originalKey,
            shift: song.capo + _transpose,
          );
    final easierCapo = CapoAdvisor.better(
      capoChords,
      key: song.originalKey,
      shift: song.capo + _transpose,
      current: _capo,
    );
    final practice = _practice;
    // 지금 보이는 운지와 카포를 판정 기준으로 넘겨줘요.
    practice
      ?..shapeShift = shapeShift
      ..useFlats = useFlats
      ..soundShift = _capo + song.tuning;

    return Scaffold(
      appBar: AppBar(
        // 제목은 본문 위에 크게 보여 주고, 앱바에는 버튼만
        titleSpacing: 0,
        actions: [
          // 관리자로 로그인하면 모든 곡을 고칠 수 있어요.
          ValueListenableBuilder<bool>(
            valueListenable: AdminAuth.canEdit,
            builder: (context, canEdit, _) =>
                canEdit && (AdminAuth.online || _needsLyrics)
                ? IconButton(
                    tooltip: _needsLyrics ? '가사 넣기' : '곡 고치기',
                    icon: const Icon(Icons.edit),
                    onPressed: _edit,
                  )
                : const SizedBox.shrink(),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: AdminAuth.canEdit,
            builder: (context, canEdit, _) => canEdit && AdminAuth.online
                ? IconButton(
                    tooltip: '곡 삭제',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _delete,
                  )
                : const SizedBox.shrink(),
          ),
          // 아직 시험 중이라 관리자에게만 보여요 (켜 둔 연습은 끌 수 있게 남겨요).
          if (AdminAuth.showPreview || practice != null)
            IconButton(
              tooltip: practice == null ? '연습 모드' : '연습 모드 끝내기',
              isSelected: practice != null,
              icon: const Icon(Icons.av_timer),
              selectedIcon: Icon(Icons.av_timer, color: scheme.primary),
              onPressed: _togglePractice,
            ),
          _DiagramToggle(
            on: _showDiagrams,
            onTap: () => setState(() => _showDiagrams = !_showDiagrams),
          ),
          const SizedBox(width: 8),
          _FontSizeControl(
            onSmaller: _fontSize > 12
                ? () => setState(() => _fontSize -= 2)
                : null,
            onBigger: _fontSize < 32
                ? () => setState(() => _fontSize += 2)
                : null,
          ),
          const SizedBox(width: 12),
        ],
      ),
      // 악보의 빈 곳을 누르면 자동 스크롤 시작/멈춤 (코드를 누르면 운지표가 떠요)
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // 연습 모드에서는 메트로놈이 화면을 넘겨 주니까 자동 스크롤은 쉬어요.
        onTap: practice == null ? _toggleAutoScroll : null,
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song.title,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                song.artist,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 15),
              ),
              const SizedBox(height: 4),
              Text(
                '키 $soundingKey'
                '${_transpose == 0 ? ' (원키)' : ' (원키 ${song.soundingKey}, ${_signed(_transpose)})'}'
                ' · ${_capo == 0 ? '카포 없음' : '카포 $_capo'}',
                style: TextStyle(
                  color: scheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (easierCapo != null) ...[
                const SizedBox(height: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _capo = easierCapo.capo),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Icon(
                          Icons.lightbulb_outline,
                          size: 16,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '${CapoAdvisor.describe(capoNow!, easierCapo)}'
                            ' · 눌러서 바꾸기',
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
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
              const SizedBox(height: 16),
              if (practice == null)
                ChordSheetView(
                  lines: _lines,
                  semitones: shapeShift,
                  useFlats: useFlats,
                  fontSize: _fontSize,
                  inlineDiagrams: _showDiagrams,
                  stepBeats: _stepBeats,
                )
              else
                ListenableBuilder(
                  listenable: practice,
                  builder: (context, _) => ChordSheetView(
                    lines: _lines,
                    semitones: shapeShift,
                    useFlats: useFlats,
                    fontSize: _fontSize,
                    inlineDiagrams: _showDiagrams,
                    activeStep: practice.steps.isEmpty ? null : practice.step,
                    activeKey: _activeKey,
                    stepBeats: _stepBeats,
                    loop: practice.loop,
                    loopAnchor: practice.loopAnchor,
                    onStepTap: practice.selectingLoop
                        ? practice.pickLoopStep
                        : null,
                    marks: {
                      for (final e in practice.results.entries)
                        // 소리가 안 들렸거나 판정하지 못한 칸은 틀렸다고 칠하지 않아요.
                        if (e.value.chord != null &&
                            e.value.chord!.verdict.judged)
                          e.key: switch (e.value.chord!.verdict) {
                            ChordVerdict.good => SheetMark.good,
                            ChordVerdict.close => SheetMark.close,
                            _ => SheetMark.wrong,
                          },
                    },
                  ),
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
              if (practice != null) {
                return PracticeBar(
                  controller: practice,
                  onShowCoach: _showCoach,
                );
              }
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
                  onPlus: _scrollSpeed < _speedSteps.length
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

/// 운지표 보이기/숨기기 토글. 켜져 있으면 주황색으로 채워지고,
/// 꺼지면 회색 테두리에 빗금이 그어져요.
class _DiagramToggle extends StatelessWidget {
  const _DiagramToggle({required this.on, required this.onTap});
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = on ? scheme.onPrimary : scheme.onSurfaceVariant;
    return Tooltip(
      message: on ? '운지표 숨기기' : '운지표 보이기',
      child: Material(
        color: on ? scheme.primary : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: on ? scheme.primary : scheme.outlineVariant,
            width: 1.5,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomPaint(
                  size: const Size(22, 16),
                  painter: _MiniDiagramPainter(fg, slashed: !on),
                ),
                const SizedBox(width: 6),
                Text(
                  '운지표',
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 작은 가로 운지표 그림 (왼쪽이 너트). 꺼졌을 때는 빗금.
class _MiniDiagramPainter extends CustomPainter {
  _MiniDiagramPainter(this.color, {required this.slashed});
  final Color color;
  final bool slashed;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color.withValues(alpha: 0.75)
      ..strokeWidth = 1;
    final w = size.width, h = size.height;
    // 줄 4개 (가로)
    for (var i = 0; i < 4; i++) {
      final y = h * (0.12 + 0.76 * i / 3);
      canvas.drawLine(Offset(0, y), Offset(w, y), line);
    }
    // 너트 (왼쪽 굵은 선) + 프렛 2개
    canvas.drawLine(
      Offset(1, h * 0.12),
      Offset(1, h * 0.88),
      Paint()
        ..color = color
        ..strokeWidth = 2.5,
    );
    for (final x in [0.45, 0.9]) {
      canvas.drawLine(Offset(w * x, h * 0.12), Offset(w * x, h * 0.88), line);
    }
    // 손가락 점 2개
    final dot = Paint()..color = color;
    canvas.drawCircle(Offset(w * 0.25, h * 0.37), 2.6, dot);
    canvas.drawCircle(Offset(w * 0.68, h * 0.63), 2.6, dot);
    if (slashed) {
      canvas.drawLine(
        Offset(w * 0.05, h),
        Offset(w * 0.95, 0),
        Paint()
          ..color = color
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_MiniDiagramPainter old) =>
      old.color != color || old.slashed != slashed;
}

/// 글자 크기 버튼: 작은 "가"는 작게, 큰 "가"는 크게.
class _FontSizeControl extends StatelessWidget {
  const _FontSizeControl({required this.onSmaller, required this.onBigger});
  final VoidCallback? onSmaller;
  final VoidCallback? onBigger;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget half(String tip, double size, VoidCallback? onTap, String sign) {
      final color = onTap == null
          ? scheme.onSurfaceVariant.withValues(alpha: 0.35)
          : scheme.onSurface;
      return Tooltip(
        message: tip,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 34,
            child: Center(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '가',
                      style: TextStyle(
                        fontSize: size,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                    TextSpan(
                      text: sign,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: onTap == null ? color : scheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: StadiumBorder(
        side: BorderSide(color: scheme.outlineVariant, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          half('글자 작게', 13, onSmaller, '−'),
          Container(width: 1, height: 18, color: scheme.outlineVariant),
          half('글자 크게', 19, onBigger, '+'),
        ],
      ),
    );
  }
}
