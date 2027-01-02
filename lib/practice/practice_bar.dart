import 'package:material_ui/material_ui.dart';

import 'audio/practice_audio_base.dart';
import 'change_drill_sheet.dart';
import 'chord_judge.dart';
import 'latency_calibrator.dart';
import 'practice_controller.dart';
import 'string_check.dart';
import 'string_probe_sheet.dart';
import 'strum_row.dart';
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
    // 마이크를 못 켜도 메트로놈과 구간 반복은 그대로 쓸 수 있어요.
    final message = status == MicStatus.ok
        ? (turningOn && controller.sound
              ? '메트로놈 소리는 판정에 섞이지 않게 걸러 들어요. 그래도 판정이 이상하면 이어폰을 써 보세요.'
              : null)
        : '${micProblemText(status)} 마이크 없이도 메트로놈과 구간 반복은 쓸 수 있어요.';
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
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
                const SizedBox(width: 4),
                _ToggleButton(
                  on: c.loop != null || c.selectingLoop,
                  enabled: c.steps.isNotEmpty,
                  iconOn: Icons.repeat_on_outlined,
                  iconOff: Icons.repeat,
                  tooltip: c.loop != null
                      ? '구간 반복 끄기'
                      : c.selectingLoop
                      ? '구간 고르기 그만두기'
                      : '구간 반복: 어려운 부분만 되풀이',
                  onTap: () {
                    if (c.loop != null) {
                      c.clearLoop();
                    } else if (c.selectingLoop) {
                      c.cancelLoopSelection();
                    } else {
                      c.beginLoopSelection();
                    }
                  },
                ),
              ],
            ),
            if (c.strum != null) ...[
              const SizedBox(height: 2),
              StrumRow(
                controller: c,
                onTap: () => showPracticeSettings(context, c),
              ),
            ],
            if (c.selectingLoop || c.loop != null) ...[
              const SizedBox(height: 4),
              _LoopRow(controller: c),
            ],
            const SizedBox(height: 4),
            Row(
              children: [
                _SmallButton(
                  icon: Icons.remove,
                  tooltip: '1 BPM 느리게',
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
                  tooltip: '1 BPM 빠르게',
                  onTap: () => c.setBpm(c.bpm + 1),
                ),
                const SizedBox(width: 8),
                _SpeedMenu(controller: c),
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

/// 지금 빠르기. 누르면 "원래 빠르기의 몇 %"로 바로 바꿀 수 있어요.
class _SpeedMenu extends StatelessWidget {
  const _SpeedMenu({required this.controller});
  final PracticeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final scheme = Theme.of(context).colorScheme;
    final home = c.homeBpm.round();
    final slowed = c.bpm.round() != home;
    return PopupMenuButton<int>(
      tooltip: '빠르기 고르기 (느리게 / 원래 빠르기)',
      padding: EdgeInsets.zero,
      onSelected: (value) {
        if (value == 0) {
          c.setHomeBpm(c.bpm);
        } else {
          c.setSpeed(value);
        }
      },
      itemBuilder: (context) => [
        for (final percent in const [100, 90, 80, 70, 60, 50])
          PopupMenuItem(
            value: percent,
            child: Text(
              percent == 100
                  ? '원래 빠르기 ($home BPM)'
                  : '$percent% (${(home * percent / 100).round()} BPM)',
            ),
          ),
        if (slowed) ...[
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 0,
            child: Text('지금 빠르기(${c.bpm.round()})를 원래 빠르기로'),
          ),
        ],
      ],
      child: SizedBox(
        width: 84,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              children: [
                // 글자가 길어도(240 BPM) 칸을 넘지 않게 줄여서 보여 줘요.
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${c.bpm.round()} BPM',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
                Icon(Icons.arrow_drop_down, size: 18, color: scheme.primary),
              ],
            ),
            if (slowed)
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  '원래 $home의 ${c.speedPercent}%',
                  style: TextStyle(
                    fontSize: 10,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 구간 반복 줄: 구간을 고르는 중이면 안내를, 골랐으면 구간과 빠르기 버튼을 보여 줘요.
class _LoopRow extends StatelessWidget {
  const _LoopRow({required this.controller});
  final PracticeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final scheme = Theme.of(context).colorScheme;
    final loop = c.loop;
    if (loop == null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.tertiaryContainer.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          c.loopAnchor == null
              ? '악보에서 되풀이할 부분의 첫 코드를 눌러 주세요'
              : '이제 마지막 코드를 눌러 주세요 (같은 코드를 또 누르면 그 코드만)',
          style: TextStyle(fontSize: 13, color: scheme.onTertiaryContainer),
        ),
      );
    }
    final slowed = c.speedPercent != 100;
    return Row(
      children: [
        Expanded(
          child: Text(
            loopText(c),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: scheme.onSurface,
            ),
          ),
        ),
        const SizedBox(width: 6),
        _PillButton(
          text: '느리게',
          tooltip: '원래 빠르기에서 10%씩 느리게',
          onTap: c.speedPercent > 50
              ? () => c.setSpeed(((c.speedPercent - 1) ~/ 10) * 10)
              : null,
        ),
        const SizedBox(width: 6),
        _PillButton(
          text: '원래 빠르기',
          tooltip: '원래 빠르기(${c.homeBpm.round()} BPM)로 돌아가기',
          onTap: slowed ? () => c.setSpeed(100) : null,
        ),
      ],
    );
  }
}

/// 구간을 한 줄 글로. 예: "구간 반복 3~4번째 (Am → F)"
String loopText(PracticeController c) {
  final loop = c.loop;
  if (loop == null) return '';
  final (a, b) = loop;
  String name(int i) => c.steps[i].isRest ? '쉼' : c.shownChord(i);
  final range = a == b
      ? '${a + 1}번째 (${name(a)})'
      : '${a + 1}~${b + 1}번째 (${name(a)} → ${name(b)})';
  return '구간 반복 $range';
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.text,
    required this.tooltip,
    required this.onTap,
  });
  final String text, tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
      ),
      child: Text(text),
    ),
  );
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
    // 또렷한 음이 거의 안 들려서 판정하지 못할 때는, 어느 줄이 틀렸다고 하지 않아요.
    final unsure = c.micOn && c.liveChord?.verdict == ChordVerdict.unsure;
    final bad = c.micOn && !unsure
        ? c.liveChord?.badStrings ?? const <StringReading>[]
        : const <StringReading>[];
    // 확실한 문제가 없을 때만, 애매한 줄을 "확인해 보라"고 알려 줘요.
    final weak = c.micOn && bad.isEmpty && !unsure
        ? c.liveChord?.weakStrings ?? const <StringReading>[]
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
        // 여러 줄을 한꺼번에 친 소리로는 "덜 눌렀는지, 안 쳤는지"까지는 알 수 없어요.
        // 누르면 연습을 멈추고 한 줄씩 튕겨서 확인하는 창을 열어요.
        InkWell(
          onTap: bad.isEmpty && weak.isEmpty && !unsure
              ? null
              : () => showStringProbe(context, c),
          child: Text(
            unsure
                ? '소리가 또렷하지 않아요 · 한 줄씩 확인 ›'
                : bad.isNotEmpty
                ? '${stringsText(bad)} · 한 줄씩 확인 ›'
                : weak.isNotEmpty
                ? '${stringsText(weak)} · 한 줄씩 확인 ›'
                : ' ',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: bad.isNotEmpty ? scheme.error : scheme.onSurfaceVariant,
            ),
          ),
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
      StringState.weak => '${s.string}번 줄 약함',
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
  ChordVerdict.unsure => '판정 못 함',
};

Color verdictColor(BuildContext context, ChordVerdict v) => switch (v) {
  ChordVerdict.good => const Color(0xFF2E8B57),
  ChordVerdict.close => const Color(0xFFC98A00),
  ChordVerdict.wrong => Theme.of(context).colorScheme.error,
  ChordVerdict.silent ||
  ChordVerdict.unsure => Theme.of(context).colorScheme.onSurfaceVariant,
};

String timingText(TimingJudgement t) {
  final ms = t.offsetMs;
  final amount = '${ms > 0 ? '+' : ''}${ms}ms';
  return switch (t.verdict) {
    TimingVerdict.onTime => '정박 $amount',
    TimingVerdict.early => '빠름 $amount',
    TimingVerdict.late => '느림 $amount',
    // 8분음표 눈금 사이에서 친 것. 16분음표일 수도 있어서 틀렸다고 하지 않아요.
    TimingVerdict.off => '박 사이 $amount',
  };
}

Color timingColor(BuildContext context, TimingVerdict v) => switch (v) {
  TimingVerdict.onTime => const Color(0xFF2E8B57),
  TimingVerdict.early || TimingVerdict.late => const Color(0xFFC98A00),
  TimingVerdict.off => Theme.of(context).colorScheme.onSurfaceVariant,
};

/// 연습을 끝까지 했을 때의 한 줄 요약.
String summaryText(PracticeSummary s) {
  if (s.judgedChords == 0 && s.strums == 0) {
    return s.unheardChords > 0
        ? '기타 소리를 알아듣지 못했어요. 마이크 가까이에서 치거나, 설정에서 한 줄씩 확인해 보세요.'
        : '끝까지 쳤어요! 마이크를 켜면 코드와 박자를 판정해 드려요.';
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
  if (s.unheardChords > 0) parts.add('못 들은 칸 ${s.unheardChords}');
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
  // 이 창을 닫고 다른 창을 열 때 쓰는, 창 바깥의 화면.
  final host = context;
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
                _Label(
                  c.hasWrittenBeats ? '길이가 안 적힌 코드를 치는 길이' : '코드 하나를 치는 길이',
                ),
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
                  c.allBeatsWritten
                      ? '이 곡은 코드마다 길이가 적혀 있어서, 그 길이대로 따라가요.'
                      : c.hasWrittenBeats
                      ? '길이가 적힌 코드(코드 옆의 작은 숫자)는 그 길이대로, '
                            '나머지는 여기서 고른 길이로 따라가요.'
                      : '악보에 코드 길이가 적혀 있지 않아서, 모든 코드를 같은 길이로 따라가요. '
                            '어긋나면 ◀ ▶ 버튼으로 맞춰 주세요.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                const _Label('스트로크 패턴'),
                StrumPicker(controller: c),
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
                const _Label('줄이 잘 울리는지 확인'),
                OutlinedButton.icon(
                  onPressed: c.audio.canListen
                      ? () {
                          Navigator.of(context).pop();
                          showStringProbe(host, c);
                        }
                      : null,
                  icon: const Icon(Icons.graphic_eq, size: 18),
                  label: Text(
                    c.steps.isEmpty || c.steps[c.step].isRest
                        ? '지금 코드 한 줄씩 확인'
                        : '${c.shownChord(c.step)} 코드 한 줄씩 확인',
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '코드를 잡고 굵은 줄부터 하나씩 튕기면, 어느 줄이 안 울리는지 '
                  '(덜 눌렀는지, 다른 프렛인지) 알려 줘요.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                const _Label('코드 바꾸기 훈련'),
                OutlinedButton.icon(
                  onPressed: c.audio.canListen && c.steps.length > 1
                      ? () {
                          Navigator.of(context).pop();
                          showDrillPicker(host, c);
                        }
                      : null,
                  icon: const Icon(Icons.swap_horiz, size: 18),
                  label: const Text('이 곡의 전환 골라서 1분 훈련'),
                ),
                const SizedBox(height: 6),
                Text(
                  '두 코드를 번갈아 치면 1분에 몇 번 바꾸는지 세어 줘요. '
                  '줄이 다 울리게 잡고 바꾼 것만 세요.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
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
