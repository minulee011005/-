import 'dart:math' as math;
import 'dart:typed_data';

/// 줄을 친 순간(소리가 갑자기 커지는 순간)을 찾아요.
///
/// 마이크의 최근 소리 창을 계속 넘겨주면, 지난번 이후 새로 들어온 부분만
/// 짧은 구간(약 5ms)으로 나눠 세기를 보고, 직전 0.06초 평균보다 확 커진
/// 순간을 돌려줘요. 앞 코드가 아직 울리는 중에 다시 쳐도 잡히도록, 소리의
/// 변화량을 봐요.
///
/// 메트로놈 소리(2600Hz 이상)가 마이크로 들어와도 "쳤다"고 착각하지 않게,
/// 먼저 [cutoffHz] 아래의 낮은 소리만 남기고 봐요. 기타 줄의 기본음은 모두
/// 그 아래에 있어요.
///
/// 그래도 메트로놈이 기타보다 훨씬 크게 들어오면 (휴대폰은 스피커가 마이크 바로 옆에
/// 있어요) 갑자기 울리는 소리라서 낮은 쪽에도 힘이 조금 새요. 그래서 커진 순간에 높은
/// 소리가 낮은 소리보다 [highOnly]배 넘게 크면 친 것으로 보지 않아요.
class OnsetDetector {
  OnsetDetector(this.sampleRate, {this.ratio = 2.2, this.floor = 3e-5})
    : hop = math.max(64, (sampleRate * 0.005).round()),
      _alpha = 1 - math.exp(-2 * math.pi * cutoffHz / sampleRate);

  /// 이보다 높은 소리는 걸러내요.
  static const cutoffHz = 800.0;

  final double sampleRate;

  /// 직전 평균의 몇 배가 되면 "쳤다"고 볼지.
  final double ratio;

  /// 이보다 작은 소리(낮은 소리만 남긴 뒤의 세기 제곱 평균)는 무시해요.
  final double floor;

  /// 높은 소리의 세기가 낮은 소리의 이 배수를 넘으면 기타를 친 것이 아니에요 (메트로놈,
  /// 손뼉, "스" 소리). 기타 스트로크는 밝은 통기타도 30배를 안 넘고, 메트로놈만 들린
  /// 순간은 1000배를 넘어요 (녹음으로 잰 것: tool/eval_onsets.dart, tool/eval_practice.dart 의
  /// PRACTICE_CLICK=20).
  static const highOnly = 100.0;
  final double _alpha;

  // 낮은 소리만 남기는 거름망 (같은 것을 네 번 겹쳐서 가파르게).
  double _f1 = 0, _f2 = 0, _f3 = 0, _f4 = 0;

  /// 세기를 재는 한 구간의 샘플 수.
  final int hop;

  /// 연속으로 잡히지 않게 두는 최소 간격(초).
  static const refractory = 0.09;

  /// 직전 평균을 낼 때 보는 구간 수 (약 0.06초).
  static const _history = 12;

  /// 지금 세기로 보는 구간 수 (약 0.015초). 낮은 줄은 한 번 떨리는 데 0.012초쯤
  /// 걸려서, 이보다 짧게 보면 울리는 중에도 세기가 출렁여 친 것으로 착각해요.
  static const _now = 3;

  double? _lastEnd;
  double _acc = 0, _accDiff = 0, _accHigh = 0;

  /// 방금 구간과 그 앞 구간의 높은 소리 세기.
  double _highNow = 0, _highBefore = 0;
  int _accCount = 0;
  double _prevSample = 0;
  final _recent = Float64List(_history + _now);
  int _recentCount = 0;
  double _lastOnset = -1;

  void reset() {
    _lastEnd = null;
    _acc = 0;
    _accDiff = 0;
    _accHigh = 0;
    _highNow = _highBefore = 0;
    _accCount = 0;
    _prevSample = 0;
    _f1 = _f2 = _f3 = _f4 = 0;
    _recentCount = 0;
    _lastOnset = -1;
  }

  /// 지금부터 들어오는 소리가 그 전보다 [by]배 크게 들어와요 (들어오는 소리를 키우는 배수를
  /// 바꿨을 때). 기억해 둔 것을 같은 배수로 맞춰서, 갑자기 커진 것을 "쳤다"로 보지 않아요.
  void rescale(double by) {
    final power = by * by;
    _f1 *= by;
    _f2 *= by;
    _f3 *= by;
    _f4 *= by;
    _prevSample *= by;
    _acc *= power;
    _accDiff *= power;
    _accHigh *= power;
    _highNow *= power;
    _highBefore *= power;
    for (var i = 0; i < _recent.length; i++) {
      _recent[i] *= power;
    }
  }

  /// [window]: 가장 최근 소리, [endTime]: 그 창의 마지막 샘플 시각(초).
  /// 새로 찾은 타격 시각들을 돌려줘요.
  List<double> process(Float32List window, double endTime) {
    final last = _lastEnd;
    _lastEnd = endTime;
    if (last == null) return const [];
    var fresh = ((endTime - last) * sampleRate).round();
    if (fresh <= 0) return const [];
    if (fresh > window.length) {
      // 중간에 놓친 소리가 있으면 이어 붙이지 않고 새로 시작해요.
      fresh = window.length;
      _acc = 0;
      _accDiff = 0;
      _accHigh = 0;
      _accCount = 0;
    }

    final onsets = <double>[];
    final begin = window.length - fresh;
    for (var i = begin; i < window.length; i++) {
      _f1 += _alpha * (window[i] - _f1);
      _f2 += _alpha * (_f1 - _f2);
      _f3 += _alpha * (_f2 - _f3);
      _f4 += _alpha * (_f3 - _f4);
      final x = _f4;
      final d = x - _prevSample;
      _prevSample = x;
      _acc += x * x;
      _accDiff += d * d;
      final high = window[i] - _f2;
      _accHigh += high * high;
      if (++_accCount < hop) continue;
      final energy = _acc / hop;
      final change = _accDiff / hop;
      _highBefore = _highNow;
      _highNow = _accHigh / hop;
      _acc = 0;
      _accDiff = 0;
      _accHigh = 0;
      _accCount = 0;

      _recent[_recentCount++ % _recent.length] = change;
      // 가장 최근 [_now]개 구간과, 그 앞 [_history]개 구간의 평균을 비교해요.
      var current = 0.0, before = 0.0;
      var beforeCount = 0;
      final filled = math.min(_recentCount, _recent.length);
      for (var k = 1; k <= filled; k++) {
        final v = _recent[(_recentCount - k) % _recent.length];
        if (k <= _now) {
          current += v;
        } else {
          before += v;
          beforeCount++;
        }
      }
      current /= math.min(filled, _now);
      if (beforeCount > 0) before /= beforeCount;

      // 이 구간이 시작된 시각
      final t = endTime - (window.length - 1 - i + hop) / sampleRate;
      if (energy > floor &&
          current > before * ratio &&
          t - _lastOnset > refractory &&
          math.max(_highNow, _highBefore) <= highOnly * energy) {
        onsets.add(t);
        _lastOnset = t;
      }
    }
    return onsets;
  }
}
