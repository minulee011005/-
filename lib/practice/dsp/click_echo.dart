import 'dart:math' as math;
import 'dart:typed_data';

/// 메트로놈 소리가 스피커에서 나와 마이크로 되돌아오기까지 걸린 시간을 재요.
///
/// 이 시간이 곧 "이 기기에서 소리가 늦게 들어오는 정도"예요: 친 사람은 스피커에서 나온
/// 메트로놈을 듣고 거기에 맞춰 치고, 그 소리는 메트로놈의 되울림과 똑같은 길로 들어오니까요.
/// 친 박자에서 찾는 값([TimingScore.estimate])과 달리 눈금 한 칸만큼 헷갈리지 않고,
/// 사람이 늘 늦게 치는 버릇과도 섞이지 않아요.
///
/// 메트로놈은 기타 소리를 분석하는 대역 밖의 높은 음 하나로 짧게 울려요
/// (web/practice.js 의 click: 첫 박 3520Hz, 나머지 2637Hz, 0.05초). 그래서
/// - 그 음에만 힘이 몰려 있고 (피크 소리나 스트로크는 옆 음에도 같이 힘이 있어요)
/// - 0.03초 안에 사라지고 (기타 줄의 배음은 훨씬 오래 울려요)
/// - 박마다 똑같은 만큼 늦게 오는 (사람이 친 것은 몇십 ms씩 흔들려요)
/// 소리만 되울림으로 봐요. 이어폰을 쓰거나 메트로놈 소리가 작아서 안 들리면 아무것도
/// 찾지 못하고, 그러면 앱은 이 값 없이 전처럼 판정해요.
class ClickEcho {
  /// 메트로놈의 음 높이 (web/practice.js 의 click()과 짝이에요).
  static const normalHz = 2637.0;
  static const accentHz = 3520.0;

  /// 견줘 볼 옆 음들. 메트로놈 음만 울리면 여기에는 힘이 거의 없어요.
  static const _probes = [2100.0, normalHz, 3050.0, accentHz, 4100.0];

  /// 이보다 늦게 되돌아오는 소리는 찾지 않아요 (초).
  static const maxDelay = 0.5;

  /// 박마다 잰 값이 이 안에서 같아야 믿어요 (초).
  static const tolerance = 0.004;

  /// 최근 [window]박 가운데 [needed]박에서 같은 값이 나와야 해요.
  static const window = 4;
  static const needed = 3;

  /// 이보다 작은 소리는 되울림으로 보지 않아요 (진폭, 1이 가장 큰 소리).
  /// 마이크가 소리를 작게 받는 기기에서는 메트로놈 소리도 그만큼 작게 들어와요. 그래서
  /// 연주 소리를 키워서 듣고 있으면 ([add]의 gain) 이 기준도 그만큼 낮춰요.
  static const _floor = 0.0015;
  double _floorNow = _floor;

  /// 옆 음보다 이만큼(힘의 배수) 커야 "한 음만 울린다"로 봐요.
  static const _tonal = 8.0;

  /// 울리기 전보다 이만큼(힘의 배수) 커져야 해요.
  static const _rise = 20.0;

  /// 0.03초 뒤에는 이만큼(힘의 배수) 줄어 있어야 해요. 기타 줄의 배음은 이렇게 빨리 꺼지지
  /// 않아요. 10으로 두면 깨끗한 소리에서는 같지만, 방이 조금만 울려도 (바로 온 소리가 울림
  /// 전체보다 6dB 넘게 크지 않으면) 메트로놈 뒤에 울림이 남아 있어서 못 찾았어요.
  /// (녹음으로 잰 것: tool/eval_echo.dart 의 ECHO_ROOM)
  static const _fall = 2.0;

  static const _keep = 64; // 기억해 두는 조각 수 (0.13초)
  static const _ahead = 15; // 봉우리 뒤로 더 지켜보는 조각 수 (0.03초)

  double _rate = 0;
  int _hop = 0;
  List<Float64List> _cos = const [], _sin = const [];
  double _norm = 1;

  int _nextBlock = 0;
  bool _started = false;

  // 조각마다의 힘: [0] 보통 박의 음, [1] 첫 박의 음, 그리고 각각의 옆 음.
  final _power = [Float64List(_keep), Float64List(_keep)];
  final _beside = [Float64List(_keep), Float64List(_keep)];
  int _count = 0; // 지금까지 본 조각 수
  static const _never = -(1 << 40);
  final _lastBurst = [_never, _never];

  final _bursts = <_Burst>[];
  final _beats = <_Beat>[];

  double? _delay;
  int _locks = 0;

  /// 찾은 지연(초). 아직 못 찾았으면 null.
  double? get delay => _delay;

  /// 지금까지 값을 찾은 (또는 다시 확인한) 횟수.
  int get locks => _locks;

  /// 최근에 소리가 난 박 가운데, 되울림을 기다릴 만큼 기다린 박의 수와 그 가운데
  /// 되울림이 들린 박의 수.
  (int, int) get heardOf {
    var done = 0, heard = 0;
    for (final b in _beats) {
      if (!b.done) continue;
      done++;
      if (b.delay != null) heard++;
    }
    return (heard, done);
  }

  /// 처음부터 다시 재요.
  void reset() {
    _started = false;
    _count = 0;
    _lastBurst.fillRange(0, 2, _never);
    _bursts.clear();
    _beats.clear();
    _delay = null;
    _locks = 0;
  }

  /// 메트로놈 소리를 낸 박을 알려 줘요. [time]: 그 박의 시각, [accent]: 첫 박(높은 음)인지,
  /// [interval]: 한 박의 길이(초).
  void beat(double time, {required bool accent, required double interval}) {
    _beats.add(_Beat(time, accent, math.min(maxDelay, interval * 0.9)));
    if (_beats.length > 16) _beats.removeAt(0);
  }

  void _prepare(double rate) {
    _rate = rate;
    _hop = math.max(8, (rate * 0.002).round());
    final n = _hop * 3;
    var sum = 0.0;
    final hann = Float64List(n);
    for (var i = 0; i < n; i++) {
      hann[i] = 0.5 - 0.5 * math.cos(2 * math.pi * (i + 0.5) / n);
      sum += hann[i];
    }
    _norm = 2 / sum;
    _cos = [
      for (final hz in _probes)
        Float64List.fromList([
          for (var i = 0; i < n; i++)
            hann[i] * math.cos(2 * math.pi * hz * i / rate),
        ]),
    ];
    _sin = [
      for (final hz in _probes)
        Float64List.fromList([
          for (var i = 0; i < n; i++)
            hann[i] * math.sin(2 * math.pi * hz * i / rate),
        ]),
    ];
    _started = false;
    _count = 0;
  }

  double _powerAt(Float32List samples, int at, int probe) {
    final c = _cos[probe], s = _sin[probe];
    var re = 0.0, im = 0.0;
    for (var i = 0; i < c.length; i++) {
      final v = samples[at + i];
      re += v * c[i];
      im += v * s[i];
    }
    return (re * re + im * im) * _norm * _norm;
  }

  /// 마이크에서 방금 들어온 소리를 넣어요. [endTime]: 마지막 샘플의 시각(초).
  ///
  /// [gain]: 판정할 때 이 소리를 몇 배로 키워서 듣고 있는지 ([InputLevel.gain]). 넣는 소리는
  /// 키우기 전의 것이어야 해요 (배수가 바뀌는 순간을 메트로놈 소리로 잘못 보지 않게).
  void add(
    Float32List samples,
    double endTime,
    double sampleRate, {
    double gain = 1,
  }) {
    _floorNow = _floor / gain;
    if (sampleRate != _rate) _prepare(sampleRate);
    final end = (endTime * sampleRate).round();
    final first = end - samples.length;
    final size = _hop * 3;
    if (!_started || _nextBlock * _hop < first || _nextBlock * _hop > end) {
      // 처음이거나, 사이가 비었거나, 시계가 되돌아갔어요. 이어 붙이지 않고 새로 봐요.
      _nextBlock = (first / _hop).ceil();
      _started = true;
      _count = 0;
      _lastBurst.fillRange(0, 2, _never);
    }
    while (_nextBlock * _hop + size <= end) {
      final at = _nextBlock * _hop - first;
      final p = [
        for (var i = 0; i < _probes.length; i++) _powerAt(samples, at, i),
      ];
      final slot = _count % _keep;
      _power[0][slot] = p[1];
      _beside[0][slot] = math.max(p[0], p[2]);
      _power[1][slot] = p[3];
      _beside[1][slot] = math.max(p[2], p[4]);
      _count++;
      _nextBlock++;
      if (_count > 40) {
        _look(0);
        _look(1);
      }
    }
    _match(endTime);
  }

  /// [kind]의 음이 [_ahead]조각 전에 짧게 울렸는지 봐요.
  void _look(int kind) {
    final power = _power[kind];
    double p(int back) => power[(_count - 1 - back) % _keep];
    final peak = p(_ahead);
    if (peak < _floorNow * _floorNow) return;
    final block = _nextBlock - 1 - _ahead; // 봉우리 조각의 번호
    if (block - _lastBurst[kind] < 40) return;
    // 가장 크게 울린 조각이어야 해요.
    for (var d = 1; d <= 2; d++) {
      if (p(_ahead - d) > peak || p(_ahead + d) >= peak) return;
    }
    // 그 음에만 힘이 몰려 있어야 해요.
    if (peak < _tonal * _beside[kind][(_count - 1 - _ahead) % _keep]) return;
    // 갑자기 울렸다가 (그 전 0.01~0.04초의 평균보다 훨씬 크고)
    var before = 0.0;
    for (var d = 5; d <= 20; d++) {
      before += p(_ahead + d);
    }
    if (peak < _rise * before / 16) return;
    // 곧 사라져야 해요.
    if (p(0) * _fall > peak || p(3) * _fall > peak) return;

    // 울리기 시작한 때: 봉우리의 4분의 1 크기를 넘어선 곳 (조각 가운데의 시각).
    var start = _ahead.toDouble();
    for (var d = 4; d >= 0; d--) {
      final now = p(_ahead + d);
      if (now >= peak / 4) {
        final prev = p(_ahead + d + 1);
        final part = now > prev ? (peak / 4 - prev) / (now - prev) : 1.0;
        start = _ahead + d + 1 - part.clamp(0.0, 1.0);
        break;
      }
    }
    final at = (_nextBlock - 1 - start) * _hop + _hop * 1.5;
    _lastBurst[kind] = block;
    _bursts.add(_Burst(at / _rate, kind == 1));
    if (_bursts.length > 24) _bursts.removeAt(0);
  }

  /// 들린 소리를 박과 짝지어요.
  void _match(double now) {
    var changed = false;
    for (final b in _beats) {
      if (b.done) continue;
      for (final u in _bursts) {
        if (u.used || u.accent != b.accent) continue;
        final d = u.time - b.time;
        if (d < -0.003 || d > b.wait) continue;
        u.used = true;
        b.delay = d;
        break;
      }
      // 되울림인지 알아보는 데 0.03초를 더 지켜봐야 해서, 그만큼 더 기다려요.
      if (b.delay != null || now > b.time + b.wait + 0.06) {
        b.done = true;
        changed = true;
      }
    }
    if (changed) _decide();
  }

  void _decide() {
    final done = [
      for (final b in _beats)
        if (b.done) b,
    ];
    if (done.length < needed) return;
    final recent = done.sublist(math.max(0, done.length - window));
    final found = [
      for (final b in recent)
        if (b.delay != null) b.delay!,
    ]..sort();
    if (found.length < needed) return;
    final middle = found[found.length ~/ 2];
    final close = [
      for (final d in found)
        if ((d - middle).abs() <= tolerance) d,
    ];
    if (close.length < needed) return;
    // 가장 최근의 첫 박(높은 음)에서도 같은 값이 나와야 해요. 한 박 넘게 늦게 되돌아오는
    // 소리는 다음 박의 것처럼 보이는데, 그러면 첫 박 자리에 보통 음이 들려서 걸러져요.
    final accent = done.lastWhere(
      (b) => b.accent,
      orElse: () => _Beat(0, true, 0),
    );
    final heard = accent.delay;
    if (heard == null || (heard - middle).abs() > tolerance) return;
    final value = close.reduce((a, b) => a + b) / close.length;
    _delay = value < 0 ? 0 : value;
    _locks++;
  }
}

class _Burst {
  _Burst(this.time, this.accent);
  final double time;
  final bool accent;
  bool used = false;
}

class _Beat {
  _Beat(this.time, this.accent, this.wait);
  final double time;
  final bool accent;

  /// 이 박의 되울림을 기다리는 시간(초).
  final double wait;
  double? delay;
  bool done = false;
}
