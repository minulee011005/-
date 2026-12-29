import 'dart:math' as math;
import 'dart:typed_data';

/// 메트로놈 소리를 이어지는 소리 데이터로 만들어요 (휴대폰 앱용).
///
/// 웹은 브라우저가 박마다 소리를 예약해 주지만, 휴대폰 앱은 스피커로 보낼
/// 소리 데이터를 직접 이어 붙여야 해요. 박의 위치를 샘플 번호로 세기 때문에
/// 화면이 버벅여도 박 간격이 흔들리지 않아요.
class ClickTrack {
  ClickTrack({this.sampleRate = 44100})
    : _normal = _click(sampleRate, 2637, 0.3),
      _accent = _click(sampleRate, 3520, 0.5);

  final int sampleRate;

  /// 빠르기. 바꾸면 아직 만들지 않은 다음 박부터 반영돼요.
  double bpm = 90;
  int beatsPerBar = 4;

  /// 끄면 박은 세지만 소리는 넣지 않아요.
  bool sound = true;

  final Int16List _normal;
  final Int16List _accent;

  int _frame = 0;
  double _nextBeat = 0;
  int _beat = 0;

  /// 아직 다 울리지 않은 소리: (시작한 샘플 번호, 소리 모양)
  final List<(int, Int16List)> _ringing = [];

  /// 지금까지 만든 샘플 수.
  int get frames => _frame;

  /// 처음부터 다시 세요. 첫 박은 [leadSeconds] 뒤에 와요.
  void reset({double leadSeconds = 0.15}) {
    _frame = 0;
    _beat = 0;
    _nextBeat = leadSeconds * sampleRate;
    _ringing.clear();
  }

  /// 다음 [count]개 샘플을 만들어요.
  ///
  /// [beats]에는 이 조각 안에서 시작하는 박을 (몇 번째 박, 샘플 번호)로 넣어요.
  Int16List next(int count, List<(int, int)> beats) {
    final out = Int16List(count);
    final end = _frame + count;
    while (_nextBeat < end) {
      final at = math.max(_frame, _nextBeat.round());
      beats.add((_beat, at));
      if (sound) {
        _ringing.add((at, _beat % beatsPerBar == 0 ? _accent : _normal));
      }
      _beat++;
      _nextBeat += 60 / bpm * sampleRate;
    }
    for (final (start, shape) in _ringing) {
      final from = math.max(start, _frame);
      final to = math.min(start + shape.length, end);
      for (var i = from; i < to; i++) {
        final v = out[i - _frame] + shape[i - start];
        out[i - _frame] = v.clamp(-32768, 32767);
      }
    }
    _ringing.removeWhere((r) => r.$1 + r.$2.length <= end);
    _frame = end;
    return out;
  }

  /// 짧은 "틱" 소리. 웹(web/practice.js)과 같은 높이예요: 기타 소리를 분석하는
  /// 대역(2000Hz 아래) 밖이라, 스피커에서 나온 메트로놈이 마이크로 들어가도
  /// 코드·박자 판정에 섞이지 않아요.
  static Int16List _click(int rate, double hz, double peak) {
    final length = (rate * 0.06).round();
    final attack = rate * 0.002;
    final decay = rate * 0.048;
    final out = Int16List(length);
    for (var i = 0; i < length; i++) {
      final envelope = i < attack
          ? i / attack
          : math.pow(0.0003, (i - attack) / decay).toDouble();
      final fade = i > length - 32 ? (length - i) / 32 : 1.0;
      final v = math.sin(2 * math.pi * hz * i / rate) * peak * envelope * fade;
      out[i] = (v * 32767).round();
    }
    return out;
  }
}
