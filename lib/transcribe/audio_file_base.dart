import 'dart:typed_data';

/// 고른 음원 파일을 풀어 놓은 소리.
class PickedAudio {
  const PickedAudio(this.samples, this.sampleRate, this.name);

  /// 한 채널로 합친 소리 (-1 ~ 1).
  final Float32List samples;
  final double sampleRate;

  /// 파일 이름.
  final String name;

  double get seconds => samples.length / sampleRate;
}

/// 파일을 골랐지만 소리로 풀 수 없을 때.
class AudioFileException implements Exception {
  const AudioFileException();
}
