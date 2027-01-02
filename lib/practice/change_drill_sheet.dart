import 'package:material_ui/material_ui.dart';

import '../widgets/chord_diagram.dart';
import 'audio/practice_audio_base.dart';
import 'change_drill.dart';
import 'dsp/input_level.dart';
import 'practice_controller.dart';
import 'string_probe_sheet.dart' show micProblemText;

/// 훈련 한 번의 결과를 말로 풀어 줘요.
class DrillReport {
  const DrillReport({
    required this.result,
    required this.first,
    required this.second,
    required this.counted,
    required this.missed,
    this.best,
  });

  final DrillResult result;
  final String first, second;

  /// 두 코드 각각: 그 코드로 제대로 바꾼 횟수와 제대로 안 울린 횟수.
  final List<int> counted, missed;

  /// 이번 것을 빼고, 같은 길이로 한 훈련 가운데 가장 좋았던 기록. 없으면 null.
  final DrillResult? best;

  /// 1분에 이만큼 바꾸면 곡에서 쓰기에 넉넉해요.
  static const enough = 60;

  /// 처음에는 이만큼을 목표로 해요.
  static const firstGoal = 30;

  String get headline => result.seconds == 60
      ? '1분에 ${result.changes}번 바꿨어요'
      : '${result.seconds}초에 ${result.changes}번 바꿨어요 '
            '(1분이면 ${result.perMinute.round()}번꼴)';

  /// 줄이 다 울린 횟수와, 세지 않은 것.
  List<String> get details => [
    if (result.changes > 0 && result.clean < result.changes)
      '그중 ${result.clean}번은 줄이 다 울렸어요.',
    // 세지 않은 것이 같이 있으면 "전부"라는 말이 바로 아래 줄과 어긋나요.
    if (result.changes > 0 && result.clean == result.changes)
      result.unclear > 0 ? '센 ${result.changes}번은 줄이 다 울렸어요.' : '전부 줄이 다 울렸어요.',
    if (result.unclear > 0)
      '제대로 안 울린 채 넘어간 것이 ${result.unclear}번 있어요 (${[if (missed[0] > 0) '$first ${missed[0]}번', if (missed[1] > 0) '$second ${missed[1]}번'].join(', ')}). 이건 세지 않았어요.',
  ];

  /// 지난 기록과 견준 말.
  String get versus {
    final b = best;
    if (b == null) return '이 전환의 첫 기록이에요.';
    if (result.changes > b.changes) return '최고 기록이에요! (전에는 ${b.changes}번)';
    if (result.changes == b.changes) return '최고 기록과 같아요 (${b.changes}번).';
    return '최고 기록은 ${b.changes}번이에요.';
  }

  bool get isBest => best != null && result.changes > best!.changes;

  /// 코드를 바꾼 것을 한 번이라도 들었는지 (제대로 안 울린 것까지).
  bool get changedAny => result.changes + result.unclear > 0;

  /// 자주 제대로 안 울린 코드 (그 코드로 바꾼 것이 세 번 넘고, 절반 넘게 안 울렸을 때).
  String? get weakChord {
    String? worst;
    var worstShare = 0.0;
    for (var i = 0; i < 2; i++) {
      final tries = counted[i] + missed[i];
      if (tries < 3 || missed[i] * 2 < tries) continue;
      final share = missed[i] / tries;
      if (share > worstShare) {
        worstShare = share;
        worst = i == 0 ? first : second;
      }
    }
    return worst;
  }

  /// 다음에 무엇을 하면 좋은지.
  String get advice {
    if (!changedAny) {
      return '코드를 바꾼 것을 듣지 못했어요. 마이크 가까이에서 두 코드를 번갈아, '
          '줄을 다 쳐 보세요.';
    }
    final weak = weakChord;
    if (weak != null) {
      return '$weak 코드가 자주 제대로 안 울렸어요. 빨리 바꾸기 전에, 천천히 잡고 '
          '줄이 다 울리는지부터 확인해 봐요.';
    }
    final rate = result.perMinute;
    if (rate >= enough) {
      return '1분에 $enough번을 넘으면 노래에 맞춰 바꾸기에 넉넉해요. '
          '이보다 빨리 바꾸면 앱이 다 세지 못할 수 있어요.';
    }
    if (rate >= firstGoal) {
      return '1분에 $enough번이 되면 노래에 맞춰 바꾸기가 편해져요.';
    }
    return '먼저 1분에 $firstGoal번을 목표로 해 봐요. 손가락을 하나씩 옮기지 말고 '
        '한꺼번에 옮기는 연습이 도움이 돼요.';
  }
}

/// 곡에서 이어서 나오는 두 코드의 짝 (훈련할 수 있는 것만).
class DrillPair {
  const DrillPair(this.first, this.second, this.times);
  final String first, second;

  /// 곡에서 이 전환이 나오는 횟수 (어느 방향이든).
  final int times;

  /// [chords]: 곡의 코드들 (화면에 보이는 이름, 쉬는 칸은 null). 자주 나오는 전환부터.
  static List<DrillPair> inSong(List<String?> chords, {int soundShift = 0}) {
    final times = <String, int>{};
    final names = <String, (String, String)>{};
    for (var i = 1; i < chords.length; i++) {
      final a = chords[i - 1], b = chords[i];
      if (a == null || b == null || a == b) continue;
      final key = DrillHistory.keyOf(a, b);
      if (!names.containsKey(key)) {
        if (ChangeDrill.problem(a, b, soundShift: soundShift) != null) continue;
        names[key] = (a, b);
      }
      times[key] = (times[key] ?? 0) + 1;
    }
    final keys = names.keys.toList()
      ..sort((x, y) => times[y]!.compareTo(times[x]!));
    return [
      for (final k in keys) DrillPair(names[k]!.$1, names[k]!.$2, times[k]!),
    ];
  }
}

/// 연습 화면에서 [index]번 칸으로 넘어가는 전환(앞 코드 ↔ 이 코드)을 훈련해요.
/// 훈련할 수 없는 자리면 까닭을 알려 줘요.
Future<void> showChangeDrillAt(
  BuildContext context,
  PracticeController c,
  int index,
) async {
  final messenger = ScaffoldMessenger.of(context);
  if (c.steps.length < 2) return;
  final at = index.clamp(1, c.steps.length - 1);
  if (c.steps[at].isRest || c.steps[at - 1].isRest) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('쉬는 칸이 끼어 있어서 이 자리는 훈련할 수 없어요.')),
      );
    return;
  }
  final first = c.shownChord(at - 1), second = c.shownChord(at);
  final problem = first == second
      ? '앞 코드와 같은 코드예요.'
      : ChangeDrill.problem(first, second, soundShift: c.soundShift);
  if (problem != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(problem)));
    return;
  }
  await showChangeDrill(context, c, first: first, second: second);
}

/// 곡에 나오는 전환 가운데 하나를 골라 훈련해요.
Future<void> showDrillPicker(BuildContext context, PracticeController c) async {
  final host = context;
  final pairs = DrillPair.inSong([
    for (var i = 0; i < c.steps.length; i++)
      c.steps[i].isRest ? null : c.shownChord(i),
  ], soundShift: c.soundShift);
  // 고르는 동안 메트로놈이 계속 돌지 않게 멈춰요. 멈추면서 생기는 연습 결과 창은
  // 이 창 위에 겹치지 않게 막아 둬요.
  c.drillOpen = true;
  try {
    if (c.running) c.stop();
    final history = await DrillHistory.load();
    if (!host.mounted) return;
    final picked = await _pickPair(host, c, pairs, history);
    if (picked == null || !host.mounted) return;
    await showChangeDrill(host, c, first: picked.first, second: picked.second);
  } finally {
    c.drillOpen = false;
  }
}

Future<DrillPair?> _pickPair(
  BuildContext host,
  PracticeController c,
  List<DrillPair> pairs,
  DrillHistory history,
) {
  final scheme = Theme.of(host).colorScheme;
  return showModalBottomSheet<DrillPair>(
    context: host,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '코드 바꾸기 훈련',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 2),
            Text(
              pairs.isEmpty
                  ? '이 곡에는 훈련할 수 있는 전환이 없어요.'
                  : '이 곡에 나오는 전환이에요. 하나를 골라 1분 동안 번갈아 쳐 봐요.',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            for (final p in pairs)
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => Navigator.of(context).pop(p),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${p.first} ↔ ${p.second}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: scheme.primary,
                                ),
                              ),
                              TextSpan(text: '  곡에 ${p.times}번'),
                            ],
                          ),
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                      Text(
                        // 1분 기록이 없으면 30초 기록이라도 보여 줘요.
                        switch ((
                          history.best(p.first, p.second, seconds: 60),
                          history.best(p.first, p.second, seconds: 30),
                        )) {
                          (final best?, _) => '최고 1분 ${best.changes}번 ›',
                          (null, final best?) => '최고 30초 ${best.changes}번 ›',
                          _ => '기록 없음 ›',
                        },
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// 두 코드를 번갈아 치는 훈련 창을 열어요. 연습 중이었으면 멈춰요.
Future<void> showChangeDrill(
  BuildContext context,
  PracticeController c, {
  required String first,
  required String second,
}) async {
  // 연습을 멈추면서 생기는 결과 창이 훈련 창 위에 겹치지 않게 막아 둬요.
  final wasOpen = c.drillOpen;
  c.drillOpen = true;
  try {
    if (c.running) c.stop();
    if (c.probe != null) c.endProbe();
    if (c.calibrating) c.cancelCalibration();
    final history = await DrillHistory.load();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: ChangeDrillPanel(
            audio: c.audio,
            first: first,
            second: second,
            soundShift: c.soundShift,
            micAlreadyOn: c.micOn,
            inputLevel: c.micOn ? c.inputLevel : null,
            history: history,
          ),
        ),
      ),
    );
  } finally {
    c.drillOpen = wasOpen;
  }
}

/// 훈련 창의 내용: 시작 전, 치는 중, 결과.
class ChangeDrillPanel extends StatefulWidget {
  const ChangeDrillPanel({
    super.key,
    required this.audio,
    required this.first,
    required this.second,
    required this.history,
    this.soundShift = 0,
    this.micAlreadyOn = false,
    this.inputLevel,
  });

  final PracticeAudio audio;
  final String first, second;
  final int soundShift;
  final bool micAlreadyOn;

  /// 이미 듣고 있던 마이크의 크기 맞춤 (없으면 새로 맞춰요).
  final InputLevel? inputLevel;
  final DrillHistory history;

  @override
  State<ChangeDrillPanel> createState() => _ChangeDrillPanelState();
}

class _ChangeDrillPanelState extends State<ChangeDrillPanel> {
  int _seconds = 60;
  ChangeDrill? _drill;
  DrillReport? _report;
  String? _micMessage;

  /// 마이크를 허락받는 중인지 (그동안 시작을 또 누르면 마이크를 두 번 켜요).
  bool _starting = false;

  Future<void> _start() async {
    if (_starting) return;
    _starting = true;
    try {
      await _startDrill();
    } finally {
      _starting = false;
    }
  }

  Future<void> _startDrill() async {
    _drill?.dispose();
    final drill = ChangeDrill(
      audio: widget.audio,
      first: widget.first,
      second: widget.second,
      soundShift: widget.soundShift,
      seconds: _seconds,
      micAlreadyOn: widget.micAlreadyOn,
      inputLevel: widget.inputLevel,
    )..addListener(_onDrill);
    setState(() {
      _drill = drill;
      _report = null;
      _micMessage = null;
    });
    final status = await drill.start();
    if (!mounted) return;
    if (status != MicStatus.ok) {
      drill.dispose();
      setState(() {
        _drill = null;
        _micMessage = micProblemText(status);
      });
    }
  }

  void _onDrill() {
    final drill = _drill;
    if (drill == null || !mounted) return;
    final result = drill.result;
    if (result != null && _report == null) {
      final best = widget.history.best(
        widget.first,
        widget.second,
        seconds: result.seconds,
      );
      _report = DrillReport(
        result: result,
        first: widget.first,
        second: widget.second,
        counted: drill.counter.counted,
        missed: drill.counter.missed,
        best: best,
      );
      // 한 번도 바꾸지 않은 훈련(한 번 치고 내버려 둔 것)은 기록에 남기지 않아요.
      if (_report!.changedAny) {
        widget.history
          ..add(widget.first, widget.second, result)
          ..save();
      }
    }
    setState(() {});
  }

  void _cancel() {
    _drill?.cancel();
    _drill?.dispose();
    setState(() => _drill = null);
  }

  @override
  void dispose() {
    _drill?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final drill = _drill;
    final report = _report;
    final running = drill != null && drill.running;
    final next = running && !drill.waiting ? drill.next : null;
    final best = widget.history.best(
      widget.first,
      widget.second,
      seconds: _seconds,
    );

    Widget diagram(String chord) {
      final active = next == chord;
      return Expanded(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: active
                ? scheme.primaryContainer.withValues(alpha: 0.55)
                : null,
            border: Border.all(
              color: active ? scheme.primary : scheme.outlineVariant,
              width: active ? 2 : 1,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              ChordDiagram(chord: chord, width: 88),
              const SizedBox(height: 4),
              Text(
                active ? '다음' : ' ',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: scheme.primary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '코드 바꾸기 훈련',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 2),
        Text(
          '${widget.first} ↔ ${widget.second}',
          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            diagram(widget.first),
            const SizedBox(width: 10),
            diagram(widget.second),
          ],
        ),
        const SizedBox(height: 14),
        if (running) ...[
          Text(
            '${drill.counter.shown}',
            key: const Key('drill-count'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 56, fontWeight: FontWeight.bold),
          ),
          Text(
            drill.waiting
                ? '어느 코드든 먼저 치면 시작해요'
                : '${drill.remaining.ceil()}초 남음',
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: 1 - drill.remaining / drill.seconds,
              minHeight: 6,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _cancel, child: const Text('그만')),
        ] else if (report != null) ...[
          Text(
            report.headline,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            report.versus,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: report.isBest ? const Color(0xFF2E8B57) : scheme.onSurface,
            ),
          ),
          for (final line in report.details) ...[
            const SizedBox(height: 4),
            Text(line, style: const TextStyle(fontSize: 13.5)),
          ],
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(report.advice),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _start,
            icon: const Icon(Icons.replay, size: 20),
            label: const Text('한 번 더'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('닫기'),
          ),
        ] else ...[
          Text(
            '두 코드를 번갈아 한 번씩 쳐요. 줄이 다 울리게 잡고 바꾼 것만 세요. '
            '메트로놈은 없어요. 자기 빠르기로 치면 돼요.',
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (seconds, text) in const [(30, '30초'), (60, '1분')])
                ChoiceChip(
                  label: Text(text),
                  selected: _seconds == seconds,
                  onSelected: (_) => setState(() => _seconds = seconds),
                ),
              Text(
                best == null ? '아직 기록이 없어요' : '최고 기록 ${best.changes}번',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          if (_micMessage != null) ...[
            const SizedBox(height: 8),
            Text(_micMessage!, style: TextStyle(color: scheme.error)),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: widget.audio.canListen ? _start : null,
            icon: const Icon(Icons.play_arrow, size: 20),
            label: Text(widget.audio.canListen ? '시작' : '이 기기에서는 아직 쓸 수 없어요'),
          ),
        ],
      ],
    );
  }
}
