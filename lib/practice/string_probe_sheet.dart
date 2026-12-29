import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../chord/chord_shapes.dart';
import '../widgets/chord_diagram.dart';
import 'audio/practice_audio_base.dart';
import 'practice_controller.dart';
import 'string_probe.dart';

/// 마이크를 못 켰을 때 보여 줄 말. 켜졌으면 null.
String? micProblemText(MicStatus status) => switch (status) {
  MicStatus.ok => null,
  MicStatus.denied =>
    kIsWeb
        ? '마이크를 쓸 수 없어요. 브라우저 주소창의 자물쇠 그림에서 마이크 사용을 허락해 주세요.'
        : '마이크를 쓸 수 없어요. 휴대폰 설정에서 이 앱의 마이크 사용을 허락해 주세요.',
  MicStatus.unsupported => '이 기기에서는 아직 마이크 판정을 쓸 수 없어요.',
  MicStatus.error => '마이크를 켜지 못했어요. 마이크가 연결돼 있는지, 다른 앱이 쓰고 있지 않은지 확인해 주세요.',
};

/// [index]번 칸(안 주면 지금 칸)의 코드를 한 줄씩 튕겨서 확인하는 창.
Future<void> showStringProbe(
  BuildContext context,
  PracticeController controller, {
  int? index,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final at = index ?? controller.step;
  if (controller.steps.isEmpty) return;
  final known =
      !controller.steps[at].isRest &&
      ChordShapes.lookup(controller.shownChord(at)) != null;
  if (!known) {
    messenger.showSnackBar(
      const SnackBar(content: Text('이 코드는 운지를 몰라서 한 줄씩 확인할 수 없어요.')),
    );
    return;
  }
  final status = await controller.startProbe(at);
  if (status != MicStatus.ok || !context.mounted) {
    controller.endProbe();
    final message = micProblemText(status);
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final probe = controller.probe;
        if (probe == null) return const SizedBox.shrink();
        return SafeArea(
          child: _ProbeBody(probe: probe, controller: controller),
        );
      },
    ),
  );
  controller.endProbe();
}

class _ProbeBody extends StatelessWidget {
  const _ProbeBody({required this.probe, required this.controller});
  final StringProbe probe;
  final PracticeController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final frets = ChordShapes.lookup(probe.chord)?.frets;
    final current = probe.current;
    final problems = probe.problems;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${probe.chord} 한 줄씩 확인',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            current == null
                ? (problems.isEmpty
                      ? '모든 줄이 잘 울려요. 이제 한꺼번에 쳐 보세요.'
                      : '아래 줄을 고친 뒤, 그 줄을 눌러 다시 확인해 보세요.')
                : probe.listening
                ? '듣고 있어요…'
                : probe.unclear
                ? '잘 안 들렸어요. $current번 줄을 한 번 더 튕겨 주세요.'
                : '코드를 잡은 채로 $current번 줄만 튕겨 주세요.',
            style: TextStyle(
              color: current == null && problems.isEmpty
                  ? const Color(0xFF2E8B57)
                  : scheme.onSurface,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ChordDiagram(chord: probe.chord, width: 96, showName: false),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  children: [
                    for (final string in probe.strings)
                      _StringRow(
                        string: string,
                        fret: frets == null ? null : frets[6 - string],
                        reading: probe.readings[string],
                        current: string == current,
                        listening: string == current && probe.listening,
                        onRetry: () {
                          probe.retry(string);
                          controller.refresh();
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
          for (final p in problems) ...[
            const SizedBox(height: 6),
            Text(
              probeAdvice(p, frets == null ? null : frets[6 - p.string]),
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '조용한 곳에서, 한 번에 한 줄만 쳐야 정확해요.',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton(
                onPressed: () {
                  probe.restart();
                  controller.refresh();
                },
                child: const Text('처음부터'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('닫기'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StringRow extends StatelessWidget {
  const _StringRow({
    required this.string,
    required this.fret,
    required this.reading,
    required this.current,
    required this.listening,
    required this.onRetry,
  });
  final int string;
  final int? fret;
  final ProbeReading? reading;
  final bool current, listening;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = reading;
    final (icon, color, text) = r == null
        ? (
            current
                ? (listening ? Icons.hearing : Icons.play_arrow)
                : Icons.radio_button_unchecked,
            current ? scheme.primary : scheme.outline,
            current ? (listening ? '듣는 중' : '튕겨 주세요') : '',
          )
        : switch (r.state) {
            ProbeState.ok => (
              Icons.check_circle,
              const Color(0xFF2E8B57),
              '잘 울려요',
            ),
            ProbeState.wrongPitch => (
              Icons.error,
              scheme.error,
              r.offset > 0 ? '음이 높아요' : '음이 낮아요',
            ),
            ProbeState.otherString => (
              Icons.help,
              const Color(0xFFC98A00),
              '다른 줄 소리',
            ),
            ProbeState.muted => (Icons.error, scheme.error, '안 울려요'),
          };
    final where = fret == null
        ? ''
        : fret == 0
        ? '개방'
        : '$fret프렛';
    return InkWell(
      onTap: r == null ? null : onRetry,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: current
            ? BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(8),
              )
            : null,
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Text(
              '$string번 줄',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 6),
            Text(
              where,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const Spacer(),
            Flexible(
              flex: 3,
              child: Text(
                text,
                textAlign: TextAlign.end,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: color),
              ),
            ),
            if (r != null) ...[
              const SizedBox(width: 2),
              Icon(Icons.refresh, size: 14, color: scheme.onSurfaceVariant),
            ],
          ],
        ),
      ),
    );
  }
}

/// 문제가 있는 줄에 해 줄 말. [fret]: 그 줄에서 누르는 프렛 (0이면 개방, 모르면 null).
String probeAdvice(ProbeReading p, int? fret) {
  final s = '${p.string}번 줄';
  switch (p.state) {
    case ProbeState.ok:
      return '';
    case ProbeState.muted:
      return fret == 0
          ? '$s: 치는 소리만 나고 울리지 않아요. 다른 손가락이 이 줄에 닿아 있는지 봐 주세요.'
          : '$s: 치는 소리만 나고 울리지 않아요. 손가락 끝을 세워서 프렛 바로 뒤를 꾹 누르고, '
                '옆 손가락이 이 줄에 닿지 않는지 봐 주세요.';
    case ProbeState.wrongPitch:
      final n = p.offset.abs();
      return fret == 0
          ? '$s: 음이 ${p.offset > 0 ? '높아요' : '낮아요'}. 이 줄은 누르지 않는 줄이에요. '
                '손가락이 닿아 있지 않다면 튜닝을 확인해 주세요.'
          : p.offset > 0
          ? '$s: 음이 높아요. $n프렛 낮은 칸(머리 쪽)을 눌러야 해요.'
          : '$s: 음이 낮아요. $n프렛 높은 칸(몸통 쪽)을 눌러야 해요.';
    case ProbeState.otherString:
      return '$s: 이 코드의 다른 줄 소리가 났어요. $s만 다시 튕겨 주세요.';
  }
}
