import 'package:material_ui/material_ui.dart';

import '../chord/chord_sheet_parser.dart';
import '../models/song.dart';
import 'change_drill.dart';
import 'daily_plan.dart';
import 'growth.dart';
import 'practice_coach.dart';
import 'practice_day.dart';
import 'practice_timeline.dart';

/// 오늘의 연습 창: 이어서 연습한 날, 오늘 한 것, 오늘 하면 좋은 연습 두세 가지.
///
/// [onOpen]: 연습 하나를 고르면 그 곡과 함께 불러요 (곡 화면을 열어서 바로 그 연습을 준비해요).
Future<void> showTodaySheet(
  BuildContext context, {
  required List<Song> songs,
  required void Function(Song song, PlanItem item) onOpen,
}) async {
  final history = await PracticeHistory.load();
  final drills = await DrillHistory.load();
  if (!context.mounted) return;
  final byId = {for (final s in songs) s.id: s};
  final planSongs = [
    for (final s in songs)
      PlanSong(
        id: s.id,
        title: s.title,
        steps: buildPracticeSteps(
          ChordSheetParser.parse(s.sheet),
          beats: s.beats,
        ),
      ),
  ];
  final plan = DailyPlan.build(
    history: history,
    drills: drills,
    songs: planSongs,
  );
  final calendar = PracticeCalendar.of(
    history,
    drills,
    today: PracticeDay.today(),
  );
  // 최근에 연습한 곡부터 셋 (지금 목록에 있는 곡만).
  final growth = [
    for (final g in SongGrowth.recent(
      history,
      count: 6,
      lengths: {for (final s in planSongs) s.id: s.steps.length},
    ))
      if (byId.containsKey(g.songId)) g,
  ].take(3).toList();
  // 최근에 훈련한 전환부터 셋.
  final recent = drills.results.entries.toList().reversed.take(3).toList();
  final scheme = Theme.of(context).colorScheme;
  await showModalBottomSheet<void>(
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
              '오늘의 연습',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            if (plan.streakText case final text?) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    Icons.local_fire_department,
                    size: 18,
                    color: plan.practicedToday
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      text,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
            if (plan.todayText case final text?) ...[
              const SizedBox(height: 4),
              Text(
                text,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ],
            if (calendar.practiced > 0) ...[
              const SizedBox(height: 10),
              _CalendarStrip(calendar),
            ],
            const SizedBox(height: 12),
            if (plan.items.isEmpty)
              Text(
                '곡을 연습한 기록이 아직 없어요. 곡을 하나 열고 연습 모드에서 소리 판정을 켜고 '
                '쳐 보면, 막힌 곳을 찾아서 여기에 오늘 할 연습을 알려 드려요.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              )
            else
              for (final (i, item) in plan.items.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: scheme.primaryContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        final song = byId[item.songId];
                        if (song == null) return;
                        Navigator.of(context).pop();
                        onOpen(song, item);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Icon(switch (item.kind) {
                              PlanKind.drill => Icons.swap_horiz,
                              PlanKind.spot => Icons.repeat,
                              PlanKind.song => Icons.play_arrow,
                            }, color: scheme.primary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${i + 1}. ${item.title}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.reason,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right,
                              color: scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            if (growth.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                '곡마다 얼마나 늘었는지',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 2),
              for (final g in growth)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    final song = byId[g.songId]!;
                    Navigator.of(context).pop();
                    onOpen(
                      song,
                      PlanItem(
                        kind: PlanKind.song,
                        songId: song.id,
                        title: song.title,
                        reason: g.text,
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: byId[g.songId]!.title,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: scheme.primary,
                                  ),
                                ),
                                TextSpan(text: '  ${g.text}'),
                              ],
                            ),
                            style: const TextStyle(fontSize: 13.5),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                '코드 바꾸기 기록',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              for (final e in recent)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: e.key.replaceFirst('|', ' ↔ '),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: scheme.primary,
                          ),
                        ),
                        TextSpan(text: '  ${drillTrend(e.value)}'),
                      ],
                    ),
                    style: const TextStyle(fontSize: 13.5),
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// 한 전환의 훈련 기록을 한 줄로. 예: "1분에 18번 → 24번 (5번 훈련)"
///
/// 길이가 다른 훈련도 견줄 수 있게 1분에 몇 번꼴인지로 말해요.
String drillTrend(List<DrillResult> results) {
  if (results.isEmpty) return '';
  final first = results.first.perMinute.round();
  final last = results.last.perMinute.round();
  return results.length == 1
      ? '1분에 $last번꼴 (1번 훈련)'
      : '1분에 $first번꼴 → $last번꼴 (${results.length}번 훈련)';
}

/// 지난 4주를 하루에 한 칸씩 보여 줘요 (맨 오른쪽이 오늘, 연습한 날은 칠해요).
class _CalendarStrip extends StatelessWidget {
  const _CalendarStrip(this.calendar);
  final PracticeCalendar calendar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final weeks = calendar.days.length ~/ 7;
    final text = '지난 $weeks주 가운데 ${calendar.practiced}일 연습했어요';
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (final (i, done) in calendar.days.indexed)
                Expanded(
                  child: Container(
                    key: ValueKey('calendar-day-$i'),
                    height: 10,
                    // 주마다 조금 띄워요.
                    margin: EdgeInsets.only(right: i % 7 == 6 ? 5 : 2),
                    decoration: BoxDecoration(
                      color: done
                          ? scheme.primary
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            text,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
