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

  /// 분석에 쓰는 샘플 수 (44100Hz에서 0.37초).
  static const windowSize = 16384;

  /// 분석하는 길이(초). 샘플레이트가 낮은 기기(블루투스 이어폰 마이크는 16000Hz나 24000Hz로
  /// 들어오기도 해요)에서 [windowSize]개를 그대로 쓰면 1초 가까운 소리를 한꺼번에 보게 돼서,
  /// 코드를 바꾼 뒤에도 한참 동안 앞 코드가 섞여 들려요. 그래서 그런 기기에서는 이 길이만큼만
  /// 보고, 남는 자리는 0으로 채워요.
  static const windowSeconds = windowSize / 44100;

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
  ///
  /// [tuning]을 주면 기타 조율이 틀어진 만큼을 되돌려서 음을 나눠요
  /// (이 조각도 [tuning]의 어림에 보태요).
  static NoteSpectrum? analyze(
    Float32List samples,
    double sampleRate, {
    double silenceRms = silence,
    Tuning? tuning,
  }) {
    // n: FFT 크기, length: 그 가운데 실제 소리가 든 샘플 수.
    var n = 1;
    while (n * 2 <= samples.length && n < windowSize) {
      n *= 2;
    }
    if (n < 1024) return null;
    var length = n;
    final wanted = (windowSeconds * sampleRate).round();
    if (wanted < length) {
      length = wanted;
      n = 1024;
      while (n < length) {
        n *= 2;
      }
    }
    final start = samples.length - length;

    final re = Float64List(n);
    final im = Float64List(n);
    for (var i = 0; i < length; i++) {
      re[i] =
          samples[start + i] *
          (0.5 - 0.5 * math.cos(2 * math.pi * i / (length - 1)));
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
    final strength = math.sqrt(2 * power / 0.375 / n / length);
    if (peak <= 0 || strength < silenceRms) return null;

    // 봉우리마다 (MIDI 음 번호(소수), 크기)를 모아요.
    final floor = peak * peakFloor;
    final peakMidi = <double>[];
    final peakSize = <double>[];
    for (var k = lo; k <= hi; k++) {
      final m = mag[k];
      if (m < floor || m <= mag[k - 1] || m < mag[k + 1]) continue;
      // 포물선 보간으로 봉우리의 정확한 주파수를 구해요.
      final a = mag[k - 1], c = mag[k + 1];
      final denom = a - 2 * m + c;
      final delta = denom == 0 ? 0.0 : 0.5 * (a - c) / denom;
      final hz = (k + delta) * binHz;
      peakMidi.add(69 + 12 * math.log(hz / 440) / math.ln2);
      peakSize.add(m);
    }
    if (tuning != null && strength >= silence) {
      tuning.addPeaks(peakMidi, peakSize);
    }
    final offset = tuning?.offset ?? 0.0;

    final notes = Float64List(size);
    var total = 0.0;
    for (var i = 0; i < peakMidi.length; i++) {
      final midi = peakMidi[i] - offset;
      final nearest = midi.round();
      if ((midi - nearest).abs() > maxDetune) continue;
      if (nearest < lowMidi || nearest > highMidi) continue;
      notes[nearest - lowMidi] += peakSize[i];
      total += peakSize[i];
    }
    if (total <= 0) return null;
    for (var i = 0; i < size; i++) {
      notes[i] /= total;
    }
    // 한 창을 쓴 사인파의 봉우리 크기는 진폭 × (소리가 든 샘플 수) / 4예요.
    return NoteSpectrum(notes, strength, total * 4 / length);
  }
}

/// 기타 전체가 표준 조율에서 얼마나 높거나 낮은지를, 치는 소리를 들으면서 어림해요.
///
/// 조율이 30센트쯤만 틀어져도 음을 반음 칸에 나눠 담을 때 많이 빠져서, 맞게 친 코드를
/// 틀렸다고 하게 돼요 (ml/stress.py 로 잰 것). 그래서 봉우리들이 반음 칸에서 한쪽으로
/// 벗어난 정도를 모아 두었다가 그만큼 되돌려요.
///
/// 줄 하나만 틀어진 것은 못 잡아요. 그건 실제로 틀린 소리예요.
class Tuning {
  double _re = 0, _im = 0, _frames = 0;

  /// 이만큼의 조각을 듣기 전에는 어림하지 않아요 (0으로 둬요).
  static const minFrames = 12.0;

  /// 이보다 많이 쌓이면 절반으로 줄여서, 도중에 조율을 고쳐도 천천히 따라가요.
  static const maxFrames = 600.0;

  /// 봉우리들이 이만큼도 한쪽으로 모이지 않으면 믿지 않아요 (0~1).
  static const minAgreement = 0.3;

  /// 한 조각 안의 봉우리들이 이만큼도 한쪽으로 모이지 않으면 그 조각은 세지 않아요 (0~1).
  ///
  /// 기타를 멈춘 사이의 방 안 소음은 봉우리가 제각각이라 0.1을 넘지 않고, 기타 소리는
  /// 대개 0.4~0.8이에요 (실제 녹음으로 잰 값). 이런 조각까지 세면 소음이 이어지는 동안
  /// 모인 비율이 계속 내려가서, 잘 어림해 둔 값을 버리게 돼요.
  static const minFrameAgreement = 0.2;

  /// 한 조각의 봉우리들 ([midi]: 소수점까지의 MIDI 음 번호, [size]: 크기)을 보태요.
  void addPeaks(List<double> midi, List<double> size) {
    var re = 0.0, im = 0.0, total = 0.0;
    for (var i = 0; i < midi.length; i++) {
      // 벗어난 정도는 ±0.5에서 이어지므로 원 위의 평균으로 구해요.
      final angle = 2 * math.pi * (midi[i] - midi[i].round());
      re += size[i] * math.cos(angle);
      im += size[i] * math.sin(angle);
      total += size[i];
    }
    if (total <= 0) return;
    re /= total;
    im /= total;
    if (re * re + im * im < minFrameAgreement * minFrameAgreement) return;
    _re += re;
    _im += im;
    _frames += 1;
    if (_frames > maxFrames) {
      _re /= 2;
      _im /= 2;
      _frames /= 2;
    }
  }

  /// 표준 조율보다 얼마나 높은지 (반음 단위, -0.5~0.5). 아직 모르면 0.
  double get offset {
    if (_frames < minFrames) return 0;
    final length = math.sqrt(_re * _re + _im * _im);
    if (length < minAgreement * _frames) return 0;
    return math.atan2(_im, _re) / (2 * math.pi);
  }

  /// [offset]을 센트(반음의 1/100)로.
  int get cents => (offset * 100).round();

  void reset() {
    _re = 0;
    _im = 0;
    _frames = 0;
  }
}
