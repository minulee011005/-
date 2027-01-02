import 'package:flutter/foundation.dart';

/// 연습한 날을 세는 기준: 기기의 날짜로, 1970-01-01부터 며칠째인지.
///
/// 자정에 날이 바뀌게 기기의 시간대로 세요 (세계 표준시로 세면 한국에서는 오전 9시에 바뀌어요).
class PracticeDay {
  PracticeDay._();

  /// 지금 시각을 알려 주는 것 (테스트에서 바꿔 끼워요).
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static int today() => of(clock());

  static int of(DateTime time) =>
      DateTime.utc(time.year, time.month, time.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;

  /// 연습한 날들([days])로 본, 지금까지 이어진 날 수.
  ///
  /// 오늘 했으면 오늘까지, 오늘은 아직인데 어제 했으면 어제까지를 세요
  /// (오늘 하면 이어지니까 아직 끊긴 것이 아니에요). 그 밖에는 0.
  static int streak(Set<int> days, int today) {
    var day = days.contains(today) ? today : today - 1;
    var count = 0;
    while (days.contains(day)) {
      count++;
      day--;
    }
    return count;
  }
}
