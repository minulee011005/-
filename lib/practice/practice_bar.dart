import 'package:material_ui/material_ui.dart';

import 'audio/practice_audio_base.dart';
import 'chord_judge.dart';
import 'latency_calibrator.dart';
import 'practice_controller.dart';
import 'string_check.dart';
import 'timing_judge.dart';

/// 연습 모드일 때 악보 아래 조작판 자리에 나오는 내용:
/// 박 표시, 지금 코드와 판정, 빠르기(BPM), 소리·마이크·설정, 시작/멈춤.
class PracticeBar extends StatelessWidget {
  const PracticeBar({super.key, required this.controller, this.onShowCoach});

  final PracticeController controller;

  /// 연습 결과 창을 여는 동작. 비우면 버튼을 숨겨요.
  final VoidCallback? onShowCoach;

  Future<void> _toggleMic(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final turningOn = !controller.micOn;
    final status = await controller.setMic(turningOn);
    final message = switch (status) {
      MicStatus.ok when turningOn && controller.sound =>
        '메트로놈 소리는 판정에 섞이지 않게 걸러 들어요. 그래도 판정이 이상하면 이어폰을 써 보세요.',
      MicStatus.ok => null,
      MicStatus.denied => '마이크를 쓸 수 없어요. 브라우저에서 마이크 사용을 허락해 주세요.',
      MicStatus.unsupported => '이 기기에서는 아직 마이크 판정을 쓸 수 없어요.',
      MicStatus.error => '마이크를 켜지 못했어요. 마이크가 연결돼 있는지 확인해 주세요.',
    };
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _BeatDots(count: c.beatsPerBar, active: c.beatInBar),
                const SizedBox(width: 12),
                Expanded(child: _Status(controller: c)),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                _SmallButton(
                  icon: Icons.remove,
                  tooltip: '느리게',
                  onTap: () => c.setBpm(c.bpm - 1),
                ),
                Expanded(
                  child: Slider(
                    value: c.bpm,
                    min: PracticeController.minBpm,
                    max: PracticeController.maxBpm,
                    onChanged: c.setBpm,
                  ),
                ),
                _SmallButton(
                  icon: Icons.add,
                  tooltip: '빠르게',
                  onTap: () => c.setBpm(c.bpm + 1),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 76,
                  child: Text(
                    '${c.bpm.round()} BPM',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                _SmallButton(
                  icon: Icons.skip_previous,
                  tooltip: '앞 코드로',
                  onTap: c.step > 0 ? () => c.nudge(-1) : null,
                ),
                const SizedBox(width: 4),
                _SmallButton(
                  icon: Icons.skip_next,
                  tooltip: '다음 코드로',
                  onTap: c.step < c.steps.length - 1 ? () => c.nudge(1) : null,
                ),
                const SizedBox(width: 12),
                _ToggleButton(
                  on: c.sound,
                  enabled: c.audio.canPlaySound,
                  iconOn: Icons.volume_up,
                  iconOff: Icons.volume_off,
                  tooltip: c.sound ? '메트로놈 소리 끄기' : '메트로놈 소리 켜기',
                  onTap: () => c.setSound(!c.sound),
                ),
                const SizedBox(width: 4),
                _ToggleButton(
                  on: c.micOn,
                  enabled: c.audio.canListen,
                  iconOn: Icons.mic,
                  iconOff: Icons.mic_off,
                  tooltip: c.micOn ? '소리 판정 끄기' : '소리 판정 켜기',
                  onTap: () => _toggleMic(context),
                ),
                const SizedBox(width: 4),
                _SmallButton(
                  icon: Icons.tune,
                  tooltip: '연습 설정',
                  onTap: () => showPracticeSettings(context, c),
                ),
                if (onShowCoach != null) ...[
                  const SizedBox(width: 4),
                  _SmallButton(
                    icon: Icons.insights,
                    tooltip: '연습 결과',
                    onTap: onShowCoach,
                  ),
                ],
                const SizedBox(width: 6),
                // 남은 폭에 맞춰요: 좁은 휴대폰에서는 글자를 줄이고, 더 좁으면 그림만.
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final name = c.running ? '연습 멈춤' : '연습 시작';
                      final icon = Icon(
                        c.running ? Icons.stop : Icons.play_arrow,
                        size: 20,
                      );
                      final onPressed = c.steps.isEmpty ? null : c.toggle;
                      final style = FilledButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: box.maxWidth < 80
                            ? EdgeInsets.zero
                            : const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(44, 40),
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      );
                      return Align(
                        alignment: Alignment.centerRight,
                        child: SizedBox(
                          height: 40,
                          child: box.maxWidth < 80
                              ? Tooltip(
                                  message: name,
                                  child: FilledButton(
                                    onPressed: onPressed,
                                    style: style,
                                    child: icon,
                                  ),
                                )
                              : FilledButton.icon(
                                  onPressed: onPressed,
                                  style: style,
                                  icon: icon,
                                  label: Text(
                                    box.maxWidth < 116
                                        ? (c.running ? '멈춤' : '시작')
                                        : name,
                                  ),
                                ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// 한 마디의 박을 점으로 보여 줘요. 지금 박은 채워지고, 첫 박은 조금 커요.
class _BeatDots extends StatelessWidget {
  const _BeatDots({required this.count, required this.active});
  final int count;
  final int active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          Padding(
            padding: const EdgeInsets.only(right: 5),
            child: Container(
              width: i == 0 ? 16 : 12,
              height: i == 0 ? 16 : 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i == active ? scheme.primary : Colors.transparent,
                border: Border.all(
                  color: i == active ? scheme.primary : scheme.outlineVariant,
                  width: 2,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 지금 코드와 판정을 한 줄로 보여 줘요.
class _Status extends StatelessWidget {
  const _Status({required this.controller});
  final PracticeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(fontSize: 14, color: scheme.onSurfaceVariant);
    if (c.steps.isEmpty) return Text('이 곡에는 코드가 없어요', style: style);

    final position = '(${c.step + 1}/${c.steps.length})';
    final chord = c.steps[c.step].isRest ? '쉼' : c.shownChord(c.step);

    if (!c.running) {
      final s = c.summary;
      return Text(
        s == null ? '시작할 코드: $chord $position' : summaryText(s),
        style: style,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }
    if (c.countIn > 0) {
      return Text('준비… ${c.countIn}', style: style);
    }
    final bad = c.micOn
        ? c.liveChord?.badStrings ?? const <StringReading>[]
        : const <StringReading>[];
    final line = Row(
      children: [
        Flexible(
          child: Text(
            '$chord $position',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: scheme.onSurface,
            ),
          ),
        ),
        if (c.micOn && c.liveChord != null) ...[
          const SizedBox(width: 8),
          _Chip(
            text: chordVerdictText(c.liveChord!.verdict),
            color: verdictColor(context, c.liveChord!.verdict),
          ),
        ],
        if (c.micOn && c.lastTiming != null) ...[
          const SizedBox(width: 6),
          _Chip(
            text: timingText(c.lastTiming!),
            color: timingColor(context, c.lastTiming!.verdict),
          ),
        ],
      ],
    );
    // 모델로 판정할 때는 어느 줄이 문제인지 한 줄 더 보여 줘요.
    // (글자가 생겼다 없어져도 조작판 높이가 흔들리지 않게 자리는 늘 잡아 둬요.)
    if (!c.micOn || c.judgeMode != JudgeMode.model) return line;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        line,
        Text(
          bad.isEmpty ? ' ' : stringsText(bad),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: scheme.error),
        ),
      ],
    );
  }
}

/// 제대로 울리지 않은 줄들을 한 줄 글로. 예: "5번 줄 안 울림 · 3번 줄 음이 낮음"
String stringsText(List<StringReading> bad) => [
  for (final s in bad)
    switch (s.state) {
      StringState.silent => '${s.string}번 줄 안 울림',
      StringState.wrongPitch =>
        '${s.string}번 줄 음이 ${s.offset > 0 ? '높음' : '낮음'}',
      StringState.ok => '',
    },
].join(' · ');

String chordVerdictText(ChordVerdict v) => switch (v) {
  ChordVerdict.good => '코드 맞음',
  ChordVerdict.close => '코드 비슷',
  ChordVerdict.wrong => '코드 다름',
  ChordVerdict.silent => '소리 없음',
};

Color verdictColor(BuildContext context, ChordVerdict v) => switch (v) {
  ChordVerdict.good => const Color(0xFF2E8B57),
  ChordVerdict.close => const Color(0xFFC98A00),
  ChordVerdict.wrong => Theme.of(context).colorScheme.error,
  ChordVerdict.silent => Theme.of(context).colorScheme.onSurfaceVariant,
};

String timingText(TimingJudgement t) {
  final ms = t.offsetMs;
  final amount = '${ms > 0 ? '+' : ''}${ms}ms';
  return switch (t.verdict) {
    TimingVerdict.onTime => '정박 $amount',
    TimingVerdict.early => '빠름 $amount',
    TimingVerdict.late => '느림 $amount',
    TimingVerdict.off => '어긋남 $amount',
  };
}

Color timingColor(BuildContext context, TimingVerdict v) => switch (v) {
  TimingVerdict.onTime => const Color(0xFF2E8B57),
  TimingVerdict.early || TimingVerdict.late => const Color(0xFFC98A00),
  TimingVerdict.off => Theme.of(context).colorScheme.error,
};

/// 연습을 끝까지 했을 때의 한 줄 요약.
String summaryText(PracticeSummary s) {
  if (s.judgedChords == 0 && s.strums == 0) {
    return '끝까지 쳤어요! 마이크를 켜면 코드와 박자를 판정해 드려요.';
  }
  final parts = <String>[];
  if (s.judgedChords > 0) {
    parts.add('코드 ${s.goodChords}/${s.judgedChords} 맞음');
  }
  if (s.strums > 0) {
    final percent = (s.onTimeStrums * 100 / s.strums).round();
    final mean = s.meanOffsetMs ?? 0;
    final lean = mean.abs() < 15
        ? ''
        : mean < 0
        ? ' (평균 ${-mean}ms 빠른 편)'
        : ' (평균 ${mean}ms 느린 편)';
    parts.add('정박 $percent%$lean');
  }
  return '결과: ${parts.join(' · ')}';
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color),
    ),
  );
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({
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
        backgroundColor: scheme.primaryContainer.withValues(alpha: 0.55),
        foregroundColor: scheme.primary,
        minimumSize: const Size(36, 36),
        maximumSize: const Size(36, 36),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon, size: 20),
    );
  }
}

class _ToggleButton extends StatelessWidget {
  const _ToggleButton({
    required this.on,
    required this.enabled,
    required this.iconOn,
    required this.iconOff,
    required this.tooltip,
    required this.onTap,
  });
  final bool on, enabled;
  final IconData iconOn, iconOff;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: enabled ? tooltip : '이 기기에서는 아직 쓸 수 없어요',
      onPressed: enabled ? onTap : null,
      style: IconButton.styleFrom(
        backgroundColor: on && enabled
            ? scheme.primary
            : scheme.primaryContainer.withValues(alpha: 0.55),
        foregroundColor: on && enabled ? scheme.onPrimary : scheme.primary,
        minimumSize: const Size(36, 36),
        maximumSize: const Size(36, 36),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(on && enabled ? iconOn : iconOff, size: 20),
    );
  }
}

/// 박자, 코드 하나의 길이, 박자 판정 보정을 고르는 창.
Future<void> showPracticeSettings(
  BuildContext context,
  PracticeController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final latencyMs = (c.latency * 1000).round();
        return SafeArea(
          // 화면이 낮으면 창 안에서 스크롤돼요.
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _Label('박자'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (text, beats) in const [
                      ('2/4', 2),
                      ('3/4', 3),
                      ('4/4', 4),
                      ('6/8', 6),
                    ])
                      ChoiceChip(
                        label: Text(text),
                        selected: c.beatsPerBar == beats,
                        onSelected: (_) => c.setBeatsPerBar(beats),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                const _Label('코드 하나를 치는 길이'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (text, beats) in [
                      ('1박', 1),
                      ('2박', 2),
                      ('한 마디', c.beatsPerBar),
                      ('두 마디', c.beatsPerBar * 2),
                    ])
                      ChoiceChip(
                        label: Text(text),
                        selected: c.beatsPerChord == beats,
                        onSelected: (_) => c.setBeatsPerChord(beats),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '악보에 코드 길이가 적혀 있지 않아서, 모든 코드를 같은 길이로 따라가요. '
                  '어긋나면 ◀ ▶ 버튼으로 맞춰 주세요.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                const _Label('다음 코드로 넘어가는 때'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (text, bySound) in const [
                      ('정해진 박자가 지나면', false),
                      ('다음 코드가 들리면', true),
                    ])
                      ChoiceChip(
                        label: Text(text),
                        selected: c.followBySound == bySound,
                        onSelected: (_) => c.setFollowBySound(bySound),
                      ),
                  ],
                ),
                if (c.followBySound && !c.micOn) ...[
                  const SizedBox(height: 6),
                  Text(
                    '마이크 판정을 켜야 소리를 듣고 넘어가요.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                const _Label('코드 판정 방식'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (text, mode) in const [
                      ('AI 모델 (줄마다 진단)', JudgeMode.model),
                      ('규칙 (비교용)', JudgeMode.rules),
                    ])
                      ChoiceChip(
                        label: Text(text),
                        selected: c.judgeMode == mode,
                        onSelected: (_) => c.setJudgeMode(mode),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                const _Label('박자 판정 보정'),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 8,
                  children: [
                    _SmallButton(
                      icon: Icons.remove,
                      tooltip: '보정 줄이기',
                      onTap: () => c.setLatency((latencyMs - 10) / 1000),
                    ),
                    SizedBox(
                      width: 84,
                      child: Text(
                        '${latencyMs}ms',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    _SmallButton(
                      icon: Icons.add,
                      tooltip: '보정 늘리기',
                      onTap: () => c.setLatency((latencyMs + 10) / 1000),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton(
                      onPressed: c.running
                          ? null
                          : () => showLatencyCalibration(context, c),
                      child: const Text('자동으로 맞추기'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '"자동으로 맞추기"를 누르고 메트로놈에 맞춰 8번 치면 이 기기에 맞는 값을 재 줘요. '
                  '정박에 쳤는데도 계속 "느림"으로 나오면 값을 늘리고, "빠름"으로 나오면 줄여 주세요.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// 박자 보정 자동 맞추기: 메트로놈에 맞춰 박마다 한 번씩 치면 기기의 지연을 재요.
Future<void> showLatencyCalibration(
  BuildContext context,
  PracticeController controller,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final status = await controller.startCalibration();
  if (status != MicStatus.ok || !context.mounted) {
    controller.cancelCalibration();
    if (status != MicStatus.ok) {
      messenger.showSnackBar(
        const SnackBar(content: Text('마이크를 켤 수 없어서 잴 수 없어요.')),
      );
    }
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (context) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        const needed = LatencyCalibrator.needed;
        return AlertDialog(
          title: const Text('박자 보정 자동 맞추기'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (c.calibrating) ...[
                const Text('메트로놈 소리에 맞춰 박마다 한 번씩 줄을 쳐 주세요.'),
                const SizedBox(height: 16),
                LinearProgressIndicator(value: c.calibrationHits / needed),
                const SizedBox(height: 8),
                Text('${c.calibrationHits} / $needed'),
              ] else if (c.calibrationOk == true)
                Text('맞췄어요. 보정값은 ${(c.latency * 1000).round()}ms예요.')
              else if (c.calibrationOk == false)
                const Text('치는 박자가 고르지 않아서 재지 못했어요. 다시 해 보세요.')
              else
                const Text('재는 것을 멈췄어요.'),
            ],
          ),
          actions: [
            if (!c.calibrating && c.calibrationOk != true)
              TextButton(
                onPressed: c.startCalibration,
                child: const Text('다시 하기'),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(c.calibrating ? '그만두기' : '닫기'),
            ),
          ],
        );
      },
    ),
  );
  controller.cancelCalibration();
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
    ),
  );
}
