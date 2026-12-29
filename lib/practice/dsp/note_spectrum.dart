import 'dart:math' as math;
import 'dart:typed_data';

import 'chroma.dart';

/// 소리 조각을 음 하나하나(옥타브까지 구분)의 세기로 바꿔요.
///
/// 순서: 한(Hann) 창 → FFT → 봉우리만 골라서 → 가까운 반음에 더하기.
/// 학습용 Python 코드(ml/features.py)가 이 계산을 똑같이 따라 해요.
/// 여기를 고치면 그쪽도 같이 고치고 모델을 다시 학습해야 해요.
class NoteSpectrum {
  const NoteSpectrum(this.notes, this.strength, [this.scale = 0]);

  /// 분석에 쓰는 샘플 수 (약 0.35초).
  static const windowSize = 16384;

  /// 분석하는 주파수 범위. 메트로놈 소리(2600Hz 이상)는 이 밖이에요.
  static const minHz = 77.0;
  static const maxHz = 2000.0;

  /// [notes]의 첫 칸과 마지막 칸의 MIDI 음 번호 (D#2 ~ B6).
  static const lowMidi = 39;
  static const highMidi = 95;
  static const size = highMidi - lowMidi + 1;

  /// 소리 크기(RMS)가 이보다 작으면 조용한 것으로 봐요.
  static const silence = 0.004;

  /// 봉우리로 치는 최소 크기 (가장 큰 봉우리 대비).
  static const peakFloor = 0.03;

  /// 반음에서 이만큼(반음 단위) 넘게 벗어난 봉우리는 버려요.
  static const maxDetune = 0.4;

  /// 음마다의 세기 (합이 1). `notes[i]`는 MIDI 음 번호 `lowMidi + i`.
  final Float64List notes;

  /// 분석 범위 안 소리의 크기(RMS).
  final double strength;

  /// `notes[i] * scale`이 그 음의 실제 크기예요 (사인파의 진폭과 비슷한 값).
  /// [notes]는 합이 1이라 "아까보다 커졌는지"를 알 수 없어서 따로 둬요.
  final double scale;

  /// 음마다의 실제 크기. 앞에 친 줄이 아직 울리는 것과 새로 친 것을 가를 때 써요.
  Float64List get levels {
    final out = Float64List(size);
    for (var i = 0; i < size; i++) {
      out[i] = notes[i] * scale;
    }
    return out;
  }

  /// 12개 음이름(C=0)별 세기 (합이 1).
  Float64List get chroma {
    final out = Float64List(12);
    for (var i = 0; i < size; i++) {
      out[(lowMidi + i) % 12] += notes[i];
    }
    return out;
  }

  /// [samples]의 맨 뒤 [windowSize]개를 분석해요. 소리가 거의 없으면 null.
  static NoteSpectrum? analyze(
    Float32List samples,
    double sampleRate, {
    double silenceRms = silence,
  }) {
    var n = 1;
    while (n * 2 <= samples.length && n < windowSize) {
      n *= 2;
    }
    if (n < 1024) return null;
    final start = samples.length - n;

    final re = Float64List(n);
    final im = Float64List(n);
    for (var i = 0; i < n; i++) {
      re[i] =
          samples[start + i] *
          (0.5 - 0.5 * math.cos(2 * math.pi * i / (n - 1)));
    }
    Chroma.fft(re, im);

    final binHz = sampleRate / n;
    final lo = math.max(2, (minHz / binHz).floor());
    final hi = math.min(n ~/ 2 - 2, (maxHz / binHz).ceil());
    final mag = Float64List(hi + 2);
    var peak = 0.0, power = 0.0;
    for (var k = lo - 1; k <= hi + 1; k++) {
      final p = re[k] * re[k] + im[k] * im[k];
      power += p;
      mag[k] = math.sqrt(p);
      if (mag[k] > peak) peak = mag[k];
    }
    // 0.375는 한 창이 줄인 만큼을 되돌리는 값이에요.
    final strength = math.sqrt(2 * power / 0.375) / n;
    if (peak <= 0 || strength < silenceRms) return null;

    final notes = Float64List(size);
    final floor = peak * peakFloor;
    var total = 0.0;
    for (var k = lo; k <= hi; k++) {
      final m = mag[k];
      if (m < floor || m <= mag[k - 1] || m < mag[k + 1]) continue;
      // 포물선 보간으로 봉우리의 정확한 주파수를 구해요.
      final a = mag[k - 1], c = mag[k + 1];
      final denom = a - 2 * m + c;
      final delta = denom == 0 ? 0.0 : 0.5 * (a - c) / denom;
      final hz = (k + delta) * binHz;
      final midi = 69 + 12 * math.log(hz / 440) / math.ln2;
      final nearest = midi.round();
      if ((midi - nearest).abs() > maxDetune) continue;
      if (nearest < lowMidi || nearest > highMidi) continue;
      notes[nearest - lowMidi] += m;
      total += m;
    }
    if (total <= 0) return null;
    for (var i = 0; i < size; i++) {
      notes[i] /= total;
    }
    // 한 창을 쓴 사인파의 봉우리 크기는 진폭 × n / 4예요.
    return NoteSpectrum(notes, strength, total * 4 / n);
  }
}
