import 'dart:typed_data';

import 'practice_audio_base.dart';

/// 마이크에서 조각조각 들어오는 소리를 모아 "가장 최근 소리"를 내주는 통 (휴대폰 앱용).
///
/// 조각은 들쭉날쭉한 간격으로 도착해요. 도착한 시각을 그대로 쓰면 박자 판정이
/// 흔들리니까, 지금까지 받은 샘플 수로 시각을 세고 가장 빨리 도착한 조각에 맞춰요.
class MicBuffer {
  MicBuffer({this.size = 16384, this.sampleRate = 44100})
    : _ring = Float32List(size);

  /// 한 번에 내주는 샘플 수 (웹의 WINDOW와 같아요).
  final int size;
  final int sampleRate;

  final Float32List _ring;
  int _count = 0;
  int? _half; // 조각이 홀수 바이트로 끊겼을 때 남은 앞 바이트
  double? _offset; // 첫 샘플의 시각 추정값

  /// 지금까지 받은 샘플 수.
  int get count => _count;

  /// 16비트(작은 쪽 바이트 먼저) 한 채널 소리 조각을 넣어요.
  /// [arrival]은 조각이 도착한 시각(초)이에요.
  void add(Uint8List bytes, double arrival) {
    var i = 0;
    if (_half != null && bytes.isNotEmpty) {
      _push(_half! | (bytes[0] << 8));
      _half = null;
      i = 1;
    }
    for (; i + 1 < bytes.length; i += 2) {
      _push(bytes[i] | (bytes[i + 1] << 8));
    }
    if (i < bytes.length) _half = bytes[i];

    // 늦게 도착하는 일은 있어도 일찍 도착하는 일은 없으니, 가장 이른 값을 믿어요.
    // 소리가 중간에 빠지면 시각이 밀리니까 아주 천천히 따라가게도 해요.
    final candidate = arrival - _count / sampleRate;
    final offset = _offset;
    _offset = offset == null || candidate < offset
        ? candidate
        : offset + (candidate - offset) * 0.002;
  }

  void _push(int raw) {
    final v = raw >= 0x8000 ? raw - 0x10000 : raw;
    _ring[_count % size] = v / 32768;
    _count++;
  }

  /// 가장 최근 [size]개 샘플. 아직 아무것도 못 받았으면 null.
  AudioFrame? read() {
    final offset = _offset;
    if (offset == null || _count == 0) return null;
    final out = Float32List(size);
    final start = _count % size;
    if (_count >= size) {
      out.setRange(0, size - start, _ring, start);
      out.setRange(size - start, size, _ring);
    } else {
      // 아직 덜 찼으면 앞쪽은 조용한 채로 둬요.
      out.setRange(size - _count, size, _ring);
    }
    return AudioFrame(out, offset + _count / sampleRate, sampleRate.toDouble());
  }
}
