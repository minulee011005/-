import 'dart:math' as math;
import 'dart:typed_data';

import 'note_spectrum.dart';

/// 소리 조각을 12개 음이름(C, C#, … B)별 세기로 바꿔요.
///
/// 실제 분석은 [NoteSpectrum]이 하고, 여기서는 옥타브를 접어 12칸으로 모아요.
class Chroma {
  /// [samples]의 음이름별 세기 (합이 1). 소리가 거의 없으면 null.
  static Float64List? fromSamples(
    Float32List samples,
    double sampleRate, {
    double silenceRms = 0.004,
  }) =>
      NoteSpectrum.analyze(samples, sampleRate, silenceRms: silenceRms)?.chroma;

  /// 제자리 FFT (길이는 2의 거듭제곱).
  static void fft(Float64List re, Float64List im) {
    final n = re.length;
    for (var i = 1, j = 0; i < n; i++) {
      var bit = n >> 1;
      for (; j & bit != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final tr = re[i];
        re[i] = re[j];
        re[j] = tr;
        final ti = im[i];
        im[i] = im[j];
        im[j] = ti;
      }
    }
    for (var len = 2; len <= n; len <<= 1) {
      final ang = -2 * math.pi / len;
      final wRe = math.cos(ang), wIm = math.sin(ang);
      final half = len >> 1;
      for (var i = 0; i < n; i += len) {
        var curRe = 1.0, curIm = 0.0;
        for (var j = 0; j < half; j++) {
          final a = i + j, b = a + half;
          final xr = re[b] * curRe - im[b] * curIm;
          final xi = re[b] * curIm + im[b] * curRe;
          re[b] = re[a] - xr;
          im[b] = im[a] - xi;
          re[a] += xr;
          im[a] += xi;
          final nextRe = curRe * wRe - curIm * wIm;
          curIm = curRe * wIm + curIm * wRe;
          curRe = nextRe;
        }
      }
    }
  }
}
