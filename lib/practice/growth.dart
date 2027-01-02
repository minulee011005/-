import 'change_drill.dart';
import 'daily_plan.dart';
import 'practice_coach.dart';

/// 한 곡이 얼마나 늘었는지를 이 기기의 연습 기록에서 읽어요.
///
/// 견줄 수 있는 기록끼리만 견줘요: 같은 범위(곡 전체든 구간이든)를 끝까지, 한 가지
/// 빠르기로 치고, 코드를 충분히 들은 바퀴만 봐요. 그런 바퀴가 가장 많은 범위 하나를
/// 골라서 말해요 (쉬운 두 마디만 빠르게 친 것을 "곡이 빨라졌다"고 하지 않게).
class SongGrowth {
  const SongGrowth({
    required this.songId,
    required this.laps,
    required this.days,
    this.firstBpm,
    this.bestBpm,
    this.rateBpm,
    this.firstRate,
    this.lastRate,
    this.section = false,
  });

  final String songId;

  /// 기록에 남아 있는, 끝까지 친 바퀴 수 (견줄 수 없는 것까지. 치다 만 것은 빼요).
  final int laps;

  /// 견준 범위가 곡 전체가 아니라 그 안의 한 구간인지 (곡의 길이를 모르면 false).
  final bool section;

  /// 연습한 날 수 (날짜가 적힌 기록만).
  final int days;

  /// 잘 친 바퀴의 빠르기: 맨 처음 잘 쳤을 때와, 지금까지 잘 친 가장 빠른 빠르기.
  /// 잘 친 바퀴가 없으면 null.
  final double? firstBpm, bestBpm;

  /// 같은 빠르기([rateBpm])로 친 바퀴들의 코드 맞은 정도: 처음과 최근.
  /// 그 빠르기로 친 바퀴가 둘이 안 되면 null.
  final double? rateBpm, firstRate, lastRate;

  /// 이만큼 코드를 맞게 쳐야 "잘 친 바퀴"예요 (빠르기를 올리라고 권하는 기준과 같아요).
  static const solidRate = CoachAdvice.raiseChordRate;

  /// 코드 맞은 정도가 이만큼은 달라져야 "올랐다"고 말해요.
  static const minRateGain = 0.05;

  /// 처음과 최근을 견줄 때 이만큼씩 묶어서 평균을 내요 (한 바퀴의 운에 덜 흔들리게).
  static const window = 3;

  bool get fasterNow =>
      firstBpm != null && bestBpm != null && bestBpm! > firstBpm!;

  bool get cleanerNow =>
      firstRate != null &&
      lastRate != null &&
      lastRate! - firstRate! >= minRateGain;

  /// 한 줄로. 늘었다고 말할 것이 없으면 연습한 양만 말해요.
  String get text {
    // 구간만 되풀이한 기록이면 곡 전체가 는 것처럼 말하지 않아요.
    final where = section ? '자주 친 구간에서 ' : '';
    if (fasterNow) {
      return '$where잘 친 빠르기가 ${firstBpm!.round()} → ${bestBpm!.round()}으로 올랐어요';
    }
    if (cleanerNow) {
      return '$where빠르기 ${rateBpm!.round()}에서 코드가 맞은 정도가 '
          '${(firstRate! * 100).round()}% → ${(lastRate! * 100).round()}%로 올랐어요';
    }
    if (laps == 0) return '아직 끝까지 친 바퀴가 없어요';
    final amount = days > 1 ? '$days일 동안 $laps바퀴' : '$laps바퀴';
    return bestBpm != null
        ? '$amount 연습했어요 ($where잘 친 가장 빠른 빠르기 ${bestBpm!.round()})'
        : '$amount 연습했어요';
  }

  /// [sessions]: 이 곡의 기록 (오래된 것부터). 기록이 없으면 null.
  /// [length]: 곡의 코드 칸 수 (알면 곡 전체를 친 것인지 구간인지 가려요).
  static SongGrowth? of(
    String songId,
    List<SessionRecord> sessions, {
    int? length,
  }) {
    final mine = [
      for (final s in sessions)
        if (s.songId == songId) s,
    ];
    if (mine.isEmpty) return null;
    final days = {
      for (final s in mine)
        if (s.day > 0) s.day,
    }.length;

    // 견줄 수 있는 바퀴를 범위별로 모아요.
    final tasks = <String, List<SessionRecord>>{};
    for (final s in mine) {
      if (s.rule != SessionRecord.currentRule ||
          !s.complete ||
          !s.steady ||
          !s.observedEnough ||
          s.chordRate == null ||
          s.from == null) {
        continue;
      }
      (tasks['${s.from}-${s.to}-${s.sig}'] ??= []).add(s);
    }
    // 바퀴가 가장 많은 범위. 같으면 더 최근에 친 쪽 (뒤에 나온 쪽).
    List<SessionRecord> task = const [];
    for (final list in tasks.values) {
      if (list.length >= task.length) task = list;
    }

    double? firstBpm, bestBpm;
    for (final s in task) {
      if (s.chordRate! < solidRate) continue;
      firstBpm ??= s.bpm;
      if (bestBpm == null || s.bpm > bestBpm) bestBpm = s.bpm;
    }

    // 가장 최근 바퀴와 같은 빠르기로 친 바퀴들끼리 처음과 최근을 견줘요.
    double? rateBpm, firstRate, lastRate;
    if (task.isNotEmpty) {
      final bpm = task.last.bpm.round();
      final same = [
        for (final s in task)
          if (s.bpm.round() == bpm) s.chordRate!,
      ];
      if (same.length >= 2) {
        final n = same.length ~/ 2 < window ? same.length ~/ 2 : window;
        double mean(Iterable<double> v) => v.reduce((a, b) => a + b) / n;
        rateBpm = bpm.toDouble();
        firstRate = mean(same.take(n));
        lastRate = mean(same.skip(same.length - n));
      }
    }
    return SongGrowth(
      songId: songId,
      laps: mine.where((s) => s.complete).length,
      days: days,
      section:
          length != null &&
          task.isNotEmpty &&
          !(task.first.from == 0 && task.first.to == length - 1),
      firstBpm: firstBpm,
      bestBpm: bestBpm,
      rateBpm: rateBpm,
      firstRate: firstRate,
      lastRate: lastRate,
    );
  }

  /// 최근에 연습한 곡부터 [count]곡의 성장.
  /// [lengths]: 곡 id → 코드 칸 수 (아는 곡만).
  static List<SongGrowth> recent(
    PracticeHistory history, {
    int count = 3,
    Map<String, int> lengths = const {},
  }) {
    final out = <SongGrowth>[];
    final seen = <String>{};
    for (final s in history.sessions.reversed) {
      if (!seen.add(s.songId)) continue;
      final growth = of(s.songId, history.sessions, length: lengths[s.songId]);
      if (growth != null) out.add(growth);
      if (out.length >= count) break;
    }
    return out;
  }
}

/// 지난 몇 주 동안 연습한 날.
class PracticeCalendar {
  const PracticeCalendar(this.days);

  /// 날마다 연습했는지 (오래된 날부터, 마지막이 오늘).
  final List<bool> days;

  int get practiced => days.where((d) => d).length;

  /// 곡 연습이든 전환 훈련이든 한 날을 연습한 날로 쳐요.
  static PracticeCalendar of(
    PracticeHistory history,
    DrillHistory drills, {
    required int today,
    int length = 28,
  }) {
    final done = practicedDays(history, drills);
    return PracticeCalendar([
      for (var day = today - length + 1; day <= today; day++)
        done.contains(day),
    ]);
  }
}
