import 'change_drill.dart';
import 'practice_coach.dart';
import 'practice_day.dart';
import 'practice_timeline.dart';

/// 오늘의 연습을 짤 때 보는 곡 하나: 제목과 악보의 칸들.
class PlanSong {
  const PlanSong({required this.id, required this.title, required this.steps});
  final String id, title;
  final List<PracticeStep> steps;
}

enum PlanKind {
  /// 두 코드를 번갈아 치는 1분 훈련.
  drill,

  /// 자주 막히는 곳만 느리게 반복.
  spot,

  /// 곡을 처음부터 끝까지.
  song,
}

/// 오늘 하면 좋은 연습 하나.
class PlanItem {
  const PlanItem({
    required this.kind,
    required this.songId,
    required this.title,
    required this.reason,
    this.index,
  });

  final PlanKind kind;
  final String songId;

  /// 예: "G ↔ C 바꾸기 1분 훈련"
  final String title;

  /// 왜 이걸 권하는지.
  final String reason;

  /// 어느 자리인지 (악보의 몇 번째 코드로 넘어가는 전환인지). 곡 전체면 null.
  final int? index;
}

/// 오늘의 연습: 지금까지의 기록에서 가장 도움이 될 것 두세 가지와, 오늘 한 것.
class DailyPlan {
  const DailyPlan({
    required this.items,
    required this.streak,
    required this.practicedToday,
    required this.lapsToday,
    required this.drillsToday,
  });

  /// 권하는 순서대로: 손 풀기(전환 훈련) → 막힌 곳 → 곡 전체.
  final List<PlanItem> items;

  /// 이어서 연습한 날 수 ([PracticeDay.streak]).
  final int streak;
  final bool practicedToday;

  /// 오늘 친 바퀴 수와 오늘 한 전환 훈련 수.
  final int lapsToday, drillsToday;

  /// 이어서 연습한 날을 말로. 기록이 없으면 null.
  String? get streakText {
    if (streak == 0) return null;
    return practicedToday
        ? '$streak일째 이어서 연습하고 있어요'
        : '어제까지 $streak일 이어서 했어요. 오늘 하면 ${streak + 1}일째예요';
  }

  /// 오늘 한 것을 말로. 아직 안 했으면 null.
  String? get todayText {
    if (lapsToday == 0 && drillsToday == 0) return null;
    return '오늘 한 것: ${[if (lapsToday > 0) '연습 $lapsToday바퀴', if (drillsToday > 0) '전환 훈련 $drillsToday번'].join(' · ')}';
  }

  /// [index]번 칸으로 넘어가는 전환의 이름. 예: "후렴 G → C"
  static String spotLabel(List<PracticeStep> steps, int index) {
    String name(int i) => steps[i].isRest ? '쉼' : steps[i].chord;
    final pair = index > 0 ? '${name(index - 1)} → ${name(index)}' : name(0);
    final section = steps[index].section;
    return section == null ? pair : '$section $pair';
  }

  /// [songs]: 지금 목록에 있는 곡들 (id로 찾아요). 목록에 없는 곡의 기록은 쓰지 않아요.
  static DailyPlan build({
    required PracticeHistory history,
    required DrillHistory drills,
    required List<PlanSong> songs,
    int? today,
  }) {
    final day = today ?? PracticeDay.today();
    final byId = {for (final s in songs) s.id: s};

    final days = practicedDays(history, drills);
    var lapsToday = 0, drillsToday = 0;
    for (final s in history.sessions) {
      // 치다 만 것은 한 바퀴가 아니에요.
      if (s.day == day && s.complete) lapsToday++;
    }
    final drilledToday = <String>{};
    drills.results.forEach((key, list) {
      for (final r in list) {
        if (r.day == day) {
          drillsToday++;
          drilledToday.add(key);
        }
      }
    });

    // 남아 있는 기록보다 따로 세어 둔 수가 많으면 (오래된 기록이 밀려났으면) 그쪽이 맞아요.
    final lapsLogged = history.days[day] ?? 0;
    if (lapsLogged > lapsToday) lapsToday = lapsLogged;
    final drillsLogged = drills.days[day] ?? 0;
    if (drillsLogged > drillsToday) drillsToday = drillsLogged;

    // 가장 최근에 연습한 곡부터, 되풀이해서 막히는 곳이 있는 곡을 찾아요.
    PlanSong? weakSong;
    WeakSpot? weak;
    for (final id in history.spots.keys.toList().reversed) {
      final song = byId[id];
      if (song == null) continue;
      final found = history.weakSpots(id, song.steps, limit: 1);
      if (found.isEmpty) continue;
      weakSong = song;
      weak = found.first;
      break;
    }

    final items = <PlanItem>[];
    if (weakSong != null && weak != null) {
      final steps = weakSong.steps;
      final at = weak.index;
      // 그 전환을 번갈아 치는 훈련으로 손을 먼저 풀어요 (오늘 이미 했으면 빼요).
      if (at > 0 && !steps[at].isRest && !steps[at - 1].isRest) {
        final a = steps[at - 1].chord, b = steps[at].chord;
        if (a != b &&
            ChangeDrill.problem(a, b) == null &&
            !drilledToday.contains(DrillHistory.keyOf(a, b))) {
          final best = drills.best(a, b, seconds: 60);
          items.add(
            PlanItem(
              kind: PlanKind.drill,
              songId: weakSong.id,
              title: '$a ↔ $b 바꾸기 1분 훈련',
              reason: best == null
                  ? '〈${weakSong.title}〉에서 자주 막히는 전환이에요. 먼저 이 둘만 번갈아 쳐 봐요.'
                  : '지난 최고 기록은 1분에 ${best.changes}번이에요.',
              index: at,
            ),
          );
        }
      }
      items.add(
        PlanItem(
          kind: PlanKind.spot,
          songId: weakSong.id,
          title: '〈${weakSong.title}〉 ${spotLabel(steps, at)}만 느리게 반복',
          reason: NextAction.weakText(weak),
          index: at,
        ),
      );
    }

    // 마지막으로 연습한 곡을 처음부터 끝까지.
    for (final s in history.sessions.reversed) {
      final song = byId[s.songId];
      if (song == null) continue;
      items.add(
        PlanItem(
          kind: PlanKind.song,
          songId: song.id,
          title: '〈${song.title}〉 처음부터 끝까지',
          reason: song.id == weakSong?.id
              ? '막힌 곳을 연습한 다음, 곡 전체에 이어서 쳐 봐요.'
              : '마지막으로 연습한 곡이에요. 이어서 쳐 봐요.',
        ),
      );
      break;
    }

    return DailyPlan(
      items: items,
      streak: PracticeDay.streak(days, day),
      practicedToday: days.contains(day),
      lapsToday: lapsToday,
      drillsToday: drillsToday,
    );
  }
}

/// 곡 연습이든 전환 훈련이든 한 번이라도 한 날들 ([PracticeDay]).
///
/// 남아 있는 기록과 날마다 따로 세어 둔 것을 합쳐요. 날짜를 모르는 옛 기록(0)은 빼요.
Set<int> practicedDays(PracticeHistory history, DrillHistory drills) => {
  for (final s in history.sessions)
    if (s.day > 0) s.day,
  ...history.days.keys,
  for (final list in drills.results.values)
    for (final r in list)
      if (r.day > 0) r.day,
  ...drills.days.keys,
};
