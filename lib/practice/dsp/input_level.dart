import 'dart:math' as math;
import 'dart:typed_data';

/// 마이크로 들어오는 소리가 작으면 알맞은 크기로 키워요.
///
/// 판정에는 "이보다 작으면 조용한 것"이라는 기준이 여러 군데 있어요 (음 분석, 친 순간 찾기).
/// 그 기준은 기타 녹음의 보통 크기에 맞춘 것이라, 마이크가 소리를 작게 받는 기기에서는
/// (브라우저에 "크기를 알아서 맞추지 말라"고 해 두었어요) 제대로 쳐도 전부 "못 들음"이 돼요.
/// 그래서 최근에 크게 들린 소리가 [nominal]보다 작으면, 그만큼 키운 것을 판정에 넘겨요.
///
/// 잡음까지 키워서 "소리가 났다"고 하지 않게, 가장 조용했던 때의 크기(방의 잡음)를 함께
/// 보고, 키운 잡음이 [quiet]을 넘지 않는 데까지만 키워요. 보통 크기로 들어오는 소리는
/// 건드리지 않아요 (줄이지는 않아요).
class InputLevel {
  /// 크게 들린 소리(최근 10초 가운데 위에서 10% 자리. 낮은 소리만, 0.2초 넘게 이어진 크기)를
  /// 이 크기(RMS)로 맞춰요.
  static const nominal = 0.02;

  /// 키운 뒤에도 방의 잡음은 이 크기(RMS)를 넘지 않게 해요.
  static const quiet = 0.002;

  /// 가장 많이 키우는 배수 (30dB).
  static const maxGain = 31.6;

  /// 크게 들린 소리가 잡음의 이 배수는 넘어야 "연주하는 소리"로 보고 맞춰요.
  static const _active = 4.0;

  /// 알맞은 배수가 지금 쓰는 배수와 이만큼(배수) 넘게 달라져야 바꿔요. 조금씩 자꾸 바꾸면
  /// 소리가 출렁여요.
  static const _step = 1.25;

  static const _kept = 200; // 기억해 두는 조각 수 (10초)
  final _blocks = Float64List(_kept);
  final _sorted = Float64List(_kept);
  int _count = 0;
  double? _lastEnd;
  double _sum = 0;
  int _filled = 0;
  double _noise = double.infinity;
  double _rate = 0;
  double _f1 = 0, _f2 = 0, _f3 = 0, _f4 = 0;
  final _run = Float64List(4);
  int _runCount = 0;

  /// 크기는 이 아래의 낮은 소리에서만 재요 (친 순간을 찾을 때와 같은 거름망). 판정이 보는
  /// 것이 낮은 소리라서 잡음도 그 안의 것만 문제가 되고, 스피커에서 마이크로 들어오는
  /// 메트로놈 소리(2600Hz 이상)를 연주 소리로 알지 않아요.
  static const cutoffHz = 800.0;

  /// 지금 키우는 배수 (1이면 그대로).
  double get gain => _gain;
  double _gain = 1;

  /// 처음부터 다시 (마이크를 껐다 켤 때).
  void reset() {
    _count = 0;
    _noise = double.infinity;
    _gain = 1;
    resume();
  }

  /// 듣기를 쉬었다가 다시 시작할 때: 배수와 기억해 둔 크기는 두고, 소리만 새로 이어 받아요.
  void resume() {
    _lastEnd = null;
    _sum = 0;
    _filled = 0;
    _f1 = _f2 = _f3 = _f4 = 0;
    _runCount = 0;
  }

  /// 마이크에서 방금 들어온 소리([samples], 마지막 샘플의 시각 [endTime])를 보고 배수를
  /// 정해요. 배수가 바뀌었으면 (새 배수 ÷ 앞 배수)를, 그대로면 1을 돌려줘요.
  double add(Float32List samples, double endTime, double rate) {
    final last = _lastEnd;
    _lastEnd = endTime;
    if (last == null) return 1;
    var fresh = ((endTime - last) * rate).round();
    if (fresh <= 0) return 1;
    if (rate != _rate) {
      _rate = rate;
      _sum = 0;
      _filled = 0;
    }
    if (fresh > samples.length) {
      fresh = samples.length;
      _sum = 0;
      _filled = 0;
    }
    final block = (0.05 * rate).round();
    final alpha = 1 - math.exp(-2 * math.pi * cutoffHz / rate);
    var changed = false;
    for (var i = samples.length - fresh; i < samples.length; i++) {
      _f1 += alpha * (samples[i] - _f1);
      _f2 += alpha * (_f1 - _f2);
      _f3 += alpha * (_f2 - _f3);
      _f4 += alpha * (_f3 - _f4);
      _sum += _f4 * _f4;
      if (++_filled < block) continue;
      final level = math.sqrt(_sum / block);
      _sum = 0;
      _filled = 0;
      // 0.2초 동안 이어진 크기(조각 넷 가운데 가장 작은 것)를 적어요. 기타 소리는 치고
      // 나서도 울리지만, 책상을 두드리는 소리 같은 짧은 잡음은 금방 꺼져요. 그런 소리를
      // 기준으로 키우면 잡음을 "코드를 쳤다"로 듣게 돼요.
      _run[_runCount++ % _run.length] = level;
      var held = level;
      for (var k = 0; k < math.min(_runCount, _run.length); k++) {
        held = math.min(held, _run[k]);
      }
      _blocks[_count++ % _kept] = held;
      changed = true;
      // 방의 잡음: 가장 조용했던 조각. 잡음이 커진 방에도 맞춰 가게 아주 천천히 올려요
      // (5분에 두 배. 빨리 올리면 쉬지 않고 치는 동안 연주 소리를 잡음으로 알게 돼요).
      // 소리가 아예 없는 조각(마이크가 아직 안 켜졌을 때의 0)은 잡음으로 치지 않아요.
      // 그것을 방의 잡음으로 알면 나중에 들어오는 잡음을 마음껏 키우게 돼요.
      if (level >= 1e-7) _noise = math.min(level, _noise * 1.0001155);
    }
    if (!changed) return 1;
    final n = math.min(_count, _kept);
    if (n < 10) return 1;
    _sorted.setRange(0, n, _blocks);
    final view = Float64List.sublistView(_sorted, 0, n)..sort();
    final loud = view[(n * 0.9).floor().clamp(0, n - 1)];
    // 연주하는 소리가 없으면 (조용하거나 잡음뿐) 쓰던 배수를 그대로 둬요.
    if (loud <= 0 || _noise.isInfinite || loud < _noise * _active) return 1;
    var want = (nominal / loud).clamp(1.0, maxGain);
    want = math.min(want, math.max(1.0, quiet / _noise));
    // 조금만 키울 거라면 아예 안 키워요 (보통 크기의 소리는 그대로 둬요).
    if (want < _step) want = 1;
    if (want < _gain * _step && want > _gain / _step) return 1;
    final ratio = want / _gain;
    _gain = want;
    return ratio;
  }

  /// [samples]를 지금 배수만큼 키운 것 (배수가 1이면 그대로 돌려줘요).
  Float32List apply(Float32List samples) {
    if (_gain == 1) return samples;
    final out = Float32List(samples.length);
    for (var i = 0; i < out.length; i++) {
      out[i] = samples[i] * _gain;
    }
    return out;
  }
}
