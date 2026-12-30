import 'dart:math' as math;

/// 박자 판정 결과.
enum TimingVerdict {
  /// 정박
  onTime,

  /// 조금 빨라요
  early,

  /// 조금 느려요
  late,

  /// 박자에서 많이 벗어났어요
  off,
}

class TimingJudgement {
  const TimingJudgement(this.offset, this.verdict);

  /// 가장 가까운 박자 눈금에서 벗어난 정도(초). 음수면 빨리 친 것.
  final double offset;
  final TimingVerdict verdict;

  int get offsetMs => (offset * 1000).round();
}

/// 줄을 친 순간이 메트로놈 박자에 맞는지 판정해요.
class TimingJudge {
  /// 정박으로 봐 주는 범위(초).
  static const goodWindow = 0.05;

  /// 조금 빠름/느림으로 봐 주는 범위(초).
  static const fairWindow = 0.1;

  /// [onset]: 친 시각, [lastBeat]: 가장 최근 박의 시각, [interval]: 한 박 길이(초).
  /// [subdivision]: 한 박을 몇으로 나눠 볼지. 2면 8분음표 눈금이에요
  /// (다운·업 스트로크를 섞어 쳐도 틀렸다고 하지 않게).
  static TimingJudgement judge({
    required double onset,
    required double lastBeat,
    required double interval,
    int subdivision = 2,
  }) {
    final grid = interval / subdivision;
    var offset = (onset - lastBeat) % grid;
    if (offset >= grid / 2) offset -= grid;

    // 빠른 곡에서는 눈금이 촘촘해서, 범위를 눈금 간격에 맞춰 줄여요.
    final good = math.min(goodWindow, grid * 0.2);
    final fair = math.min(fairWindow, grid * 0.35);
    final abs = offset.abs();
    final verdict = abs <= good
        ? TimingVerdict.onTime
        : abs <= fair
        ? (offset < 0 ? TimingVerdict.early : TimingVerdict.late)
        : TimingVerdict.off;
    return TimingJudgement(offset, verdict);
  }
}
