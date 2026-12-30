/// 박자 판정 보정값을 자동으로 재요.
///
/// 메트로놈에 맞춰 박마다 한 번씩 치게 하고, 친 소리가 박보다 얼마나 늦게
/// 들어오는지를 모아요. 그 가운데값이 이 기기의 스피커·마이크 지연이에요.
class LatencyCalibrator {
  /// 필요한 타격 수.
  static const needed = 8;

  /// 타격들이 가운데값에서 흩어진 정도(초)가 이보다 크면 박자가 고르지 않아
  /// 믿을 수 없다고 봐요.
  static const maxSpread = 0.04;

  /// 타격마다, 가장 가까운 박에서 벗어난 시간(초). 늦게 들리면 양수.
  final List<double> offsets = [];

  /// [onset]: 친 시각, [lastBeat]: 가장 최근 박의 시각, [interval]: 한 박 길이(초).
  void addHit({
    required double onset,
    required double lastBeat,
    required double interval,
  }) {
    // 지연은 늘 "늦게 들리는" 쪽이라, 박 뒤로 3/4박까지는 늦은 것으로 보고
    // 그 뒤(다음 박 직전)는 다음 박을 조금 일찍 친 것으로 봐요.
    var offset = (onset - lastBeat) % interval;
    if (offset >= interval * 0.75) offset -= interval;
    offsets.add(offset);
  }

  bool get done => offsets.length >= needed;

  /// 잰 보정값(초). 아직 덜 쳤거나 박자가 고르지 않았으면 null.
  double? get result {
    if (!done) return null;
    final sorted = [...offsets]..sort();
    final median = _middle(sorted);
    final spread = _middle(
      [for (final o in offsets) (o - median).abs()]..sort(),
    );
    return spread > maxSpread ? null : median;
  }

  static double _middle(List<double> sorted) {
    final n = sorted.length;
    return n.isOdd ? sorted[n ~/ 2] : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2;
  }
}
