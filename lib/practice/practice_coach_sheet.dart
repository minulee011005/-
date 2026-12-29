import 'package:material_ui/material_ui.dart';

import 'practice_coach.dart';
import 'practice_controller.dart';

/// 연습이 끝나면 나오는 결과 창: 이번 결과, 다음 연습 추천, 약한 코드.
Future<void> showCoachSheet(
  BuildContext context, {
  required PracticeController controller,
  required PracticeHistory history,
  SessionRecord? session,
}) {
  final scheme = Theme.of(context).colorScheme;
  final advice = session == null ? null : CoachAdvice.forSession(session);
  final weak = history.weakChords();
  String percent(double? rate) =>
      rate == null ? '-' : '${(rate * 100).round()}%';

  return showModalBottomSheet<void>(
    context: context,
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
              '연습 결과',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            if (session == null)
              Text(
                '아직 기록이 없어요. 마이크 판정을 켜고 연습하면 결과가 쌓여요.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              )
            else ...[
              Row(
                children: [
                  _Stat(
                    label: '코드',
                    value: session.chords == 0
                        ? '-'
                        : '${session.goodChords}/${session.chords}',
                    note: session.chords == 0
                        ? ''
                        : '${percent(session.goodChords / session.chords)} 맞음',
                  ),
                  const SizedBox(width: 10),
                  _Stat(
                    label: '박자',
                    value: session.strums == 0
                        ? '-'
                        : percent(session.onTime / session.strums),
                    note: session.strums == 0 ? '' : '정박',
                  ),
                  const SizedBox(width: 10),
                  _Stat(
                    label: '빠르기',
                    value: '${session.bpm.round()}',
                    note: 'BPM',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(advice!.message),
                    if (advice.suggestedBpm != null) ...[
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: () {
                          controller.setBpm(advice.suggestedBpm!);
                          Navigator.of(context).pop();
                        },
                        child: Text(
                          '${advice.suggestedBpm!.round()} BPM으로 바꾸기',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (weak.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                '더 연습하면 좋은 코드',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              for (final e in weak)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: e.key,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: scheme.primary,
                          ),
                        ),
                        TextSpan(
                          text:
                              '  ${e.value.tries}번 가운데 ${e.value.good}번 맞음'
                              '${e.value.worstString == null ? '' : ' · ${e.value.worstString}번 줄이 자주 안 울려요'}',
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.note});
  final String label, value, note;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            Text(
              value,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            Text(
              note.isEmpty ? ' ' : note,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
