import 'package:material_ui/material_ui.dart';

import 'change_drill.dart';
import 'change_drill_sheet.dart';
import 'practice_coach.dart';
import 'practice_controller.dart';
import 'string_probe_sheet.dart';

/// 연습이 끝나면 나오는 결과 창: 이번 결과, 지난번과 견주기, 다음 연습 하나,
/// 이 곡에서 자주 막히는 곳, 더 연습하면 좋은 코드.
///
/// 기타 조율이 눈에 띄게 틀어져 있을 때 보여 줄 말. 괜찮으면 null.
///
/// [cents]: 표준 조율보다 얼마나 높은지 (센트. 100센트 = 반음).
/// 판정은 이미 그만큼 맞춰서 하지만, 조율하는 편이 듣기에도 좋으니 알려 줘요.
String? tuningHint(int cents) {
  if (cents.abs() < tuningHintCents) return null;
  return '기타 조율이 전체적으로 ${cents.abs()}센트쯤 ${cents > 0 ? '높아요' : '낮아요'}. '
      '판정은 그만큼 맞춰서 했어요. 조율하면 소리가 더 잘 어울려요.';
}

/// 조율이 이만큼(센트) 넘게 틀어졌을 때부터 알려 줘요.
const tuningHintCents = 15;

/// [onMove]: 악보의 다른 자리로 옮기기 직전에 불러요 (화면이 그 자리를 따라가게).
Future<void> showCoachSheet(
  BuildContext context, {
  required PracticeController controller,
  required PracticeHistory history,
  required String songId,
  SessionRecord? session,
  VoidCallback? onMove,
}) {
  final host = context;
  final scheme = Theme.of(context).colorScheme;
  final c = controller;
  final advice = session == null ? null : CoachAdvice.forSession(session);
  final next = NextAction.choose(
    c: c,
    history: history,
    songId: songId,
    session: session,
  );
  final before = session == null ? null : history.previousOf(session);
  final compare = before == null ? null : AttemptCompare(before, session!);
  final spots = history.weakSpots(songId, c.steps);
  final weak = history.weakChords();
  String percent(double? rate) =>
      rate == null ? '-' : '${(rate * 100).round()}%';

  // 이번에 친 범위. 곡 전체가 아니면 어디였는지 알려 줘요.
  String? range;
  if (session != null && session.from != null && c.steps.isNotEmpty) {
    final from = session.from!, to = session.to!;
    if (from > 0 || to < c.steps.length - 1) {
      range = from == to ? '${from + 1}번째' : '${from + 1}~${to + 1}번째';
    }
  }
  final loop = c.loop;
  final laps = loop == null
      ? 0
      : c.passes
            .where((p) => p.complete && p.from == loop.$1 && p.to == loop.$2)
            .length;

  /// 그 자리를 구간으로 잡고 악보를 그 자리로 옮겨요.
  void goTo(BuildContext sheet, (int, int) target) {
    Navigator.of(sheet).pop();
    onMove?.call();
    c.setLoop(target.$1, target.$2);
  }

  /// [index]번 칸으로 넘어가는 전환을 번갈아 치는 훈련으로 할 수 있는지.
  bool canDrill(int index) =>
      c.audio.canListen &&
      index > 0 &&
      !c.steps[index].isRest &&
      !c.steps[index - 1].isRest &&
      c.shownChord(index) != c.shownChord(index - 1) &&
      ChangeDrill.problem(
            c.shownChord(index - 1),
            c.shownChord(index),
            soundShift: c.soundShift,
          ) ==
          null;

  /// 이 곡에서 그 코드가 처음 나오는 칸. 없으면 null.
  int? firstStepOf(String chord) {
    for (var i = 0; i < c.steps.length; i++) {
      if (!c.steps[i].isRest && c.shownChord(i) == chord) return i;
    }
    return null;
  }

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
            if (session != null) ...[
              const SizedBox(height: 2),
              Text(
                [
                  ?range,
                  session.steady
                      ? '${session.bpm.round()} BPM'
                      : '도중에 빠르기를 바꿈 (끝: ${session.bpm.round()} BPM)',
                  if (laps > 0) '이 구간 $laps바퀴째',
                  if (!session.complete) '중간에 멈춤',
                ].join(' · '),
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ],
            if (tuningHint(c.tuning.cents) case final hint?) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.tune, size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      hint,
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            if (session == null)
              Text(
                spots.isEmpty && weak.isEmpty
                    ? '아직 기록이 없어요. 마이크 판정을 켜고 연습하면 결과가 쌓여요.'
                    : '이번에는 아직 판정한 것이 없어요. 아래는 지난 연습에서 모은 기록이에요.',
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
                    // 일부만 들렸으면 맞은 비율 대신 실제로 판정한 수를 알려 줘요.
                    note: session.chords == 0
                        ? ''
                        : !session.observedEnough
                        ? '${session.playable}개 중 ${session.chords}개 판정'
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
                    label: '코드 바꾸기',
                    value: session.starts == 0
                        ? '-'
                        : '${session.starts - session.lateStarts}'
                              '/${session.starts}',
                    note: session.starts == 0 ? '' : '제때 바꿈',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (compare != null && compare.detail.isNotEmpty)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${compare.headline}  ',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: compare.trend > 0
                              ? const Color(0xFF2E8B57)
                              : scheme.onSurface,
                        ),
                      ),
                      TextSpan(text: compare.detail),
                    ],
                  ),
                  style: const TextStyle(fontSize: 13),
                )
              else if (session.complete)
                Text(
                  '같은 곳을 같은 빠르기로 다시 치면 지난번과 견줘 드려요.',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
            if (next != null || advice != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '다음 연습',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(next?.reason ?? advice!.message),
                    if (next != null) ...[
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                          onMove?.call();
                          next.run(c);
                        },
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.play_arrow, size: 20),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                next.label,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (spots.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                '이 곡에서 자주 막히는 곳',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              for (final w in spots)
                _Row(
                  name: NextAction.spotName(c, w.index),
                  text:
                      '${NextAction.weakText(w)}'
                      '${w.places > 1 ? ' · ${w.places}곳' : ''}',
                  action: '악보에서 보기',
                  onTap: () => goTo(context, w.loopIn(c.steps.length)),
                  more: canDrill(w.index) ? '1분 훈련' : null,
                  onMore: () {
                    Navigator.of(context).pop();
                    showChangeDrillAt(host, c, w.index);
                  },
                ),
            ],
            if (weak.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                '더 연습하면 좋은 코드',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              for (final e in weak)
                _Row(
                  name: e.key,
                  text:
                      '${e.value.tries}번 가운데 ${e.value.good}번 맞음'
                      '${e.value.worstString == null ? '' : ' · ${e.value.worstString}번 줄이 자주 안 울려요'}',
                  action: firstStepOf(e.key) == null ? null : '한 줄씩 확인',
                  onTap: firstStepOf(e.key) == null
                      ? null
                      : () {
                          final at = firstStepOf(e.key)!;
                          Navigator.of(context).pop();
                          showStringProbe(host, c, index: at);
                        },
                ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// 약점 한 줄: 이름, 설명, 그리고 누르면 하는 일.
class _Row extends StatelessWidget {
  const _Row({
    required this.name,
    required this.text,
    required this.action,
    required this.onTap,
    this.more,
    this.onMore,
  });
  final String name, text;
  final String? action;
  final VoidCallback? onTap;

  /// 둘째로 할 수 있는 일 (없으면 null).
  final String? more;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: name,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: scheme.primary,
                      ),
                    ),
                    TextSpan(text: '  $text'),
                  ],
                ),
                style: const TextStyle(fontSize: 13.5),
              ),
            ),
            if (more != null) ...[
              const SizedBox(width: 8),
              InkWell(
                onTap: onMore,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Text(
                    '$more ›',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ),
            ],
            if (action != null) ...[
              const SizedBox(width: 8),
              Text(
                '$action ›',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: scheme.primary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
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
