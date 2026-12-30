import 'dart:js_interop';

import 'practice_audio_base.dart';
import 'practice_audio_stub.dart' show TimerPracticeAudio;

@JS('yjPractice')
external _Practice? get _practice;

extension type _Practice(JSObject _) implements JSObject {
  external bool supported();
  external double latency();
  external void start(
    double bpm,
    int beatsPerBar,
    bool sound,
    JSFunction onBeat,
  );
  external void setBpm(double bpm);
  external void setBeatsPerBar(int beatsPerBar);
  external void setSound(bool on);
  external void stop();
  external JSPromise<JSString> startMic();
  external void stopMic();
  external JSFloat32Array? read();
  external double readTime();
  external double sampleRate();
}

/// 웹: web/practice.js 가 있으면 브라우저 소리 기능을 쓰고, 없으면 소리 없이 박자만 세요.
PracticeAudio createPracticeAudio() {
  try {
    final p = _practice;
    if (p != null && p.supported()) return _WebPracticeAudio(p);
  } catch (_) {}
  return TimerPracticeAudio();
}

class _WebPracticeAudio implements PracticeAudio {
  _WebPracticeAudio(this._js);
  final _Practice _js;

  @override
  bool get canPlaySound => true;

  @override
  bool get canListen => true;

  @override
  double get outputLatency {
    try {
      return _js.latency();
    } catch (_) {
      return 0;
    }
  }

  @override
  void start({
    required double bpm,
    required int beatsPerBar,
    required bool sound,
    required void Function(int beat, double time) onBeat,
  }) {
    _js.start(
      bpm,
      beatsPerBar,
      sound,
      ((JSNumber beat, JSNumber time) {
        onBeat(beat.toDartInt, time.toDartDouble);
      }).toJS,
    );
  }

  @override
  void setBpm(double bpm) => _js.setBpm(bpm);

  @override
  void setBeatsPerBar(int beatsPerBar) => _js.setBeatsPerBar(beatsPerBar);

  @override
  void setSound(bool on) => _js.setSound(on);

  @override
  void stop() => _js.stop();

  @override
  Future<MicStatus> startMic() async {
    try {
      final r = (await _js.startMic().toDart).toDart;
      return switch (r) {
        'ok' => MicStatus.ok,
        'denied' => MicStatus.denied,
        'unsupported' => MicStatus.unsupported,
        _ => MicStatus.error,
      };
    } catch (_) {
      return MicStatus.error;
    }
  }

  @override
  void stopMic() => _js.stopMic();

  @override
  AudioFrame? read() {
    try {
      final data = _js.read();
      if (data == null) return null;
      return AudioFrame(data.toDart, _js.readTime(), _js.sampleRate());
    } catch (_) {
      return null;
    }
  }
}
