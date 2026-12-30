import 'dart:typed_data';

/// 마이크를 켰을 때의 결과.
enum MicStatus { ok, denied, unsupported, error }

/// 마이크에서 방금 들어온 소리.
class AudioFrame {
  const AudioFrame(this.samples, this.endTime, this.sampleRate);

  /// 가장 최근 소리 (-1 ~ 1). 맨 뒤가 가장 최근이에요.
  final Float32List samples;

  /// 마지막 샘플의 시각(초). 메트로놈 박자 시각과 같은 시계예요.
  final double endTime;
  final double sampleRate;
}

/// 메트로놈 소리와 마이크를 다루는 부분.
///
/// 웹에서는 브라우저의 소리 기능(web/practice.js)을 쓰고,
/// 그 밖에서는 소리 없이 박자만 세요 (practice_audio_stub.dart).
abstract class PracticeAudio {
  /// 메트로놈 소리를 낼 수 있는지.
  bool get canPlaySound;

  /// 마이크로 소리를 들을 수 있는지.
  bool get canListen;

  /// 스피커로 소리가 나갈 때까지 걸리는 시간(초) 추정값.
  double get outputLatency;

  /// 메트로놈을 시작해요. 박마다 [onBeat](몇 번째 박, 그 박의 시각)을 불러요.
  void start({
    required double bpm,
    required int beatsPerBar,
    required bool sound,
    required void Function(int beat, double time) onBeat,
  });

  /// 다음 박부터 새 빠르기로 쳐요.
  void setBpm(double bpm);
  void setBeatsPerBar(int beatsPerBar);
  void setSound(bool on);
  void stop();

  Future<MicStatus> startMic();
  void stopMic();

  /// 마이크의 가장 최근 소리. 마이크가 꺼져 있으면 null.
  AudioFrame? read();
}
