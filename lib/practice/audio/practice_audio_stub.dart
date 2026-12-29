import 'dart:async';

import 'practice_audio_base.dart';

PracticeAudio createPracticeAudio() => TimerPracticeAudio();

/// 웹이 아닌 곳(휴대폰 앱, 자동 테스트): 소리 없이 박자만 세요.
/// 휴대폰 앱에서 소리와 마이크를 쓰려면 나중에 따로 구현해야 해요.
class TimerPracticeAudio implements PracticeAudio {
  Timer? _timer;
  double _bpm = 90;
  int _beat = 0;
  double _time = 0;
  void Function(int beat, double time)? _onBeat;

  @override
  bool get canPlaySound => false;

  @override
  bool get canListen => false;

  @override
  double get outputLatency => 0;

  @override
  void start({
    required double bpm,
    required int beatsPerBar,
    required bool sound,
    required void Function(int beat, double time) onBeat,
  }) {
    stop();
    _bpm = bpm;
    _beat = 0;
    _time = 0;
    _onBeat = onBeat;
    _timer = Timer(const Duration(milliseconds: 150), _tick);
  }

  void _tick() {
    final interval = 60 / _bpm;
    _onBeat?.call(_beat++, _time);
    _time += interval;
    if (_onBeat == null) return; // 박을 알리는 도중에 멈췄으면 끝
    _timer = Timer(Duration(microseconds: (interval * 1e6).round()), _tick);
  }

  @override
  void setBpm(double bpm) => _bpm = bpm;

  @override
  void setBeatsPerBar(int beatsPerBar) {}

  @override
  void setSound(bool on) {}

  @override
  void stop() {
    _timer?.cancel();
    _timer = null;
    _onBeat = null;
  }

  @override
  Future<MicStatus> startMic() async => MicStatus.unsupported;

  @override
  void stopMic() {}

  @override
  AudioFrame? read() => null;
}
