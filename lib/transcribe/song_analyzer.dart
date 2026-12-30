import 'dart:math' as math;
import 'dart:typed_data';

import '../practice/dsp/chroma.dart';
import '../practice/dsp/note_spectrum.dart';

/// 음원을 분석한 결과: 빠르기와 마디마다의 코드.
class SongAnalysis {
  const SongAnalysis({
    required this.bpm,
    required this.chords,
    required this.beatsPerChord,
    required this.beatTimes,
    required this.beatChords,
    this.startBeat = 0,
  });

  /// 곡의 빠르기.
  final double bpm;

  /// 악보에 적을 코드들. 코드 하나가 [beatsPerChord]박이에요.
  /// 같은 코드가 이어져도 칸마다 따로 적어요 (연습 모드가 한 칸씩 따라가도록).
  final List<String> chords;

  /// 코드 하나의 길이(박). 한 마디에 코드가 자주 바뀌는 곡은 2, 아니면 4.
  final int beatsPerChord;

  /// 박마다의 시각(초)과 그 박의 코드 (쉬는 박은 'N.C.').
  final List<double> beatTimes;
  final List<String> beatChords;

  /// [chords]의 첫 코드가 시작하는 박의 번호 ([beatTimes]에서의 순서).
  final int startBeat;

  /// 곡 등록 화면에 넣을 악보 글. 한 줄에 [perLine]개씩.
  String toSheet({int perLine = 4}) {
    final lines = <String>[];
    for (var i = 0; i < chords.length; i += perLine) {
      lines.add(
        chords
            .sublist(i, math.min(i + perLine, chords.length))
            .map((c) => '[$c]')
            .join(' '),
      );
    }
    return lines.join('\n');
  }
}

/// 음원(노래 파일이나 기타 녹음)에서 빠르기와 코드 진행을 뽑아요.
///
/// 1. 소리가 커지는 순간들의 간격으로 빠르기와 박 위치를 찾고
/// 2. 박마다 음이름별 세기를 구해 24개 코드(장·단 3화음)와 견준 뒤
/// 3. 코드가 너무 자주 바뀌지 않게 앞뒤를 보고 다듬어요.
///
/// 결과는 초안이에요. 7코드 같은 꾸밈은 못 잡고, 틀린 마디는 직접 고쳐야 해요.
class SongAnalyzer {
  static const minBpm = 60.0;
  static const maxBpm = 190.0;

  /// 코드가 바뀔 때 깎는 점수. 크게 하면 코드가 덜 자주 바뀌어요.
  static const changePenalty = 0.2;

  /// 이 음(MIDI 52 = 미3)보다 낮은 음을 베이스로 봐요.
  static const bassTop = 52;

  /// 베이스가 그 코드의 근음일 때 더 주는 점수.
  static const bassWeight = 0.2;

  /// 사람이 보통 박으로 느끼는 빠르기. 여기서 멀수록 점수를 깎아요.
  static const tempoCenter = 120.0;
  static const tempoWidth = 1.0; // 옥타브(2배) 단위

  /// 찾은 빠르기가 이 범위를 벗어나면 두 배나 절반으로 접어요.
  /// 드럼이 섞인 음원은 박을 절반이나 두 배로 잡기 쉬운데, 그때 나오는 값이
  /// 대개 이 범위 밖이에요. (GuitarSet·GTZAN 곡으로 견줘서 고른 값)
  static const foldLowBpm = 80.0;
  static const foldHighBpm = 170.0;

  /// 박 자리를 찾을 때 간격이 일정한 것을 얼마나 중요하게 볼지.
  static const beatTightness = 300.0;

  /// 빠르기 바로잡기에 쓰는 값들.
  /// 후보 빠르기의 박 점수가 1등의 이 배수 이상이어야 후보로 쳐요.
  static const retimeMinScore = 0.2;

  /// 코드가 이만큼은 바뀌어야 믿고 고쳐요.
  static const minChangesToRetime = 4;

  /// 코드 바뀌는 자리가 마디에 맞는 정도(0~1)가 이 이상이고,
  static const retimeMinFit = 0.6;

  /// 지금 빠르기보다 이만큼은 더 잘 맞아야 고쳐요.
  static const retimeMargin = 0.25;

  /// [noteLevels]: 음마다의 세기를 구하는 방법을 바꿔 끼울 수 있어요.
  /// (기타만 녹음한 소리라면 학습 모델이 들은 음을 넣을 수 있어요.)
  /// 돌려주는 목록은 [NoteSpectrum.notes]와 같은 순서(MIDI 39부터)여야 해요.
  static Future<SongAnalysis?> analyze(
    Float32List samples,
    double sampleRate, {
    int beatsPerBar = 4,
    void Function(double progress)? onProgress,
    Float64List Function(NoteSpectrum spectrum)? noteLevels,
  }) async {
    if (samples.length < sampleRate * 4) return null;

    final hop = math.max(64, (sampleRate * 0.0116).round());
    final envelope = onsetEnvelope(samples, hop);
    final hopSeconds = hop / sampleRate;
    final tempos = tempoCandidates(envelope, hopSeconds);
    if (tempos.isEmpty) return null;
    var bpm = tempos.first.$1;
    var track = await _track(
      samples,
      sampleRate,
      trackBeats(envelope, hopSeconds, bpm),
      noteLevels,
      (p) => onProgress?.call(p * 0.9),
    );
    if (track == null) return null;

    // 빠르기 바로잡기: 코드는 보통 마디 첫 박에서 바뀌어요. 지금 빠르기로는
    // 코드 바뀌는 자리가 마디에 안 맞고, 1.5배(또는 2/3배 등) 빠르기로는
    // 잘 맞는다면 그쪽이 진짜 박이에요.
    final changes = <int>[
      for (var b = 1; b < track.$2.length; b++)
        if (track.$2[b] != track.$2[b - 1] &&
            track.$2[b] != noChord &&
            track.$2[b - 1] != noChord)
          b,
    ];
    if (changes.length >= minChangesToRetime && tempos.length > 1) {
      double fit(double ratio) {
        var re = 0.0, im = 0.0;
        for (final b in changes) {
          final angle = 2 * math.pi * b * ratio / beatsPerBar;
          re += math.cos(angle);
          im += math.sin(angle);
        }
        return math.sqrt(re * re + im * im) / changes.length;
      }

      final current = fit(1);
      (double, double)? better;
      var betterFit = 0.0;
      for (final other in tempos.skip(1)) {
        final value = fit(other.$1 / bpm);
        if (value > betterFit) {
          betterFit = value;
          better = other;
        }
      }
      if (better != null &&
          betterFit >= retimeMinFit &&
          betterFit >= current + retimeMargin) {
        final retried = await _track(
          samples,
          sampleRate,
          trackBeats(envelope, hopSeconds, better.$1),
          noteLevels,
          (p) => onProgress?.call(0.9 + p * 0.1),
        );
        if (retried != null) {
          bpm = better.$1;
          track = retried;
        }
      }
    }
    final (beatTimes, states) = track;
    final beatChords = [for (final s in states) chordName(s)];

    // 마디의 첫 박 찾기: 코드가 바뀌는 박이 마디 첫 박에 가장 많이 오는 자리
    var bestPhase = 0, bestScore = -1;
    for (var phase = 0; phase < beatsPerBar; phase++) {
      var score = 0;
      for (var b = math.max(1, phase); b < states.length; b++) {
        if (states[b] != states[b - 1] && (b - phase) % beatsPerBar == 0) {
          score++;
        }
      }
      if (score > bestScore) {
        bestScore = score;
        bestPhase = phase;
      }
    }

    // 한 마디 안에서 코드가 바뀌는 일이 잦으면 코드 하나를 반 마디로 적어요.
    final half = beatsPerBar ~/ 2;
    var bars = 0, split = 0;
    for (
      var b = bestPhase;
      b + beatsPerBar <= states.length;
      b += beatsPerBar
    ) {
      bars++;
      if (half > 0 &&
          _majority(states, b, half) != _majority(states, b + half, half)) {
        split++;
      }
    }
    final beatsPerChord = half > 0 && bars > 0 && split * 4 >= bars
        ? half
        : beatsPerBar;

    final chords = <String>[];
    for (
      var b = bestPhase;
      b + beatsPerChord <= states.length;
      b += beatsPerChord
    ) {
      chords.add(chordName(_majority(states, b, beatsPerChord)));
    }
    // 앞뒤의 조용한 부분은 빼요.
    var startBeat = bestPhase;
    while (chords.isNotEmpty && chords.first == 'N.C.') {
      chords.removeAt(0);
      startBeat += beatsPerChord;
    }
    while (chords.isNotEmpty && chords.last == 'N.C.') {
      chords.removeLast();
    }
    if (chords.isEmpty) return null;

    onProgress?.call(1);
    return SongAnalysis(
      bpm: bpm,
      chords: _spell(chords),
      beatsPerChord: beatsPerChord,
      beatTimes: beatTimes,
      beatChords: beatChords,
      startBeat: startBeat,
    );
  }

  /// 박마다의 코드를 구해요.
  /// 돌려주는 값: (박마다의 시각, 박마다의 코드 번호). 너무 짧으면 null.
  static Future<(List<double>, List<int>)?> _track(
    Float32List samples,
    double sampleRate,
    List<double> beatTimes,
    Float64List Function(NoteSpectrum spectrum)? noteLevels,
    void Function(double progress) onProgress,
  ) async {
    // 마지막 박은 끝나는 시각을 몰라서 빼요.
    final count = beatTimes.length - 1;
    if (count < 8) return null;
    final beats = <Float64List?>[];
    for (var b = 0; b < count; b++) {
      beats.add(
        _beatNotes(
          samples,
          sampleRate,
          beatTimes[b],
          beatTimes[b + 1] - beatTimes[b],
          noteLevels,
        ),
      );
      if (b % 16 == 15) {
        onProgress(b / count);
        await Future<void>.delayed(Duration.zero); // 화면이 멈추지 않게 쉬어 가요
      }
    }
    return (beatTimes.sublist(0, count), smoothChords(beats));
  }

  /// 빠르기를 알 때, 박 하나하나의 시각을 소리에 맞춰 찾아요.
  ///
  /// 박을 똑같은 간격으로만 찍으면 빠르기가 조금만 틀려도 긴 곡에서는 뒤로 갈수록
  /// 밀려요. 그래서 "소리가 커지는 순간에 놓일수록, 간격이 일정할수록" 점수가 높은
  /// 박 자리들을 통째로 골라요 (동적 계획법).
  static List<double> trackBeats(
    Float64List envelope,
    double hopSeconds,
    double bpm,
  ) {
    final n = envelope.length;
    final period = 60 / bpm / hopSeconds; // 박 간격 (구간 수)
    if (n < period * 4) return const [];

    // 크기를 맞춰요 (표준편차 1).
    var mean = 0.0;
    for (final v in envelope) {
      mean += v;
    }
    mean /= n;
    var spread = 0.0;
    for (final v in envelope) {
      spread += (v - mean) * (v - mean);
    }
    spread = math.sqrt(spread / n);
    if (spread <= 0) return const [];

    final score = Float64List(n);
    final from = Int32List(n);
    final nearest = (period / 2).round(), farthest = (period * 2).round();
    // 간격이 박 간격에서 벗어난 만큼 깎는 점수 (간격별로 미리 계산)
    final penalty = Float64List(farthest + 1);
    for (var gap = nearest; gap <= farthest; gap++) {
      final off = math.log(gap / period);
      penalty[gap] = -beatTightness * off * off;
    }
    for (var i = 0; i < n; i++) {
      var best = double.negativeInfinity;
      var bestFrom = -1;
      for (var gap = nearest; gap <= farthest && gap <= i; gap++) {
        final value = score[i - gap] + penalty[gap];
        if (value > best) {
          best = value;
          bestFrom = i - gap;
        }
      }
      final local = envelope[i] / spread;
      if (bestFrom < 0) {
        score[i] = local;
        from[i] = -1;
      } else {
        score[i] = local + best;
        from[i] = bestFrom;
      }
    }

    // 맨 끝 한 박 안에서 점수가 가장 높은 자리부터 거꾸로 따라가요.
    var last = n - 1;
    for (var i = math.max(0, n - period.round()); i < n; i++) {
      if (score[i] > score[last]) last = i;
    }
    final beats = <double>[];
    for (var i = last; i >= 0; i = from[i]) {
      beats.add(i * hopSeconds);
    }
    return beats.reversed.toList();
  }

  /// 소리가 얼마나 갑자기 달라졌는지를 짧은 구간([hop] 샘플)마다 구해요.
  ///
  /// 구간마다 주파수별 세기를 구해서, 앞 구간보다 커진 만큼만 더해요 (spectral flux).
  /// 전체 크기만 보는 것보다, 울리는 소리 위에 새로 친 소리를 잘 찾아요.
  static Float64List onsetEnvelope(Float32List samples, int hop) {
    var size = 2;
    while (size < hop * 2) {
      size *= 2;
    }
    final n = samples.length < size ? 0 : (samples.length - size) ~/ hop + 1;
    final flux = Float64List(n);
    final window = Float64List(size);
    for (var k = 0; k < size; k++) {
      window[k] = 0.5 - 0.5 * math.cos(2 * math.pi * k / size);
    }
    final re = Float64List(size), im = Float64List(size);
    final bins = size ~/ 2;
    var previous = Float64List(bins), current = Float64List(bins);
    for (var i = 0; i < n; i++) {
      final start = i * hop;
      for (var k = 0; k < size; k++) {
        re[k] = samples[start + k] * window[k];
        im[k] = 0;
      }
      Chroma.fft(re, im);
      var sum = 0.0;
      for (var k = 1; k < bins; k++) {
        final level = math.log(
          1 + 1000 * math.sqrt(re[k] * re[k] + im[k] * im[k]) / size,
        );
        current[k] = level;
        if (level > previous[k]) sum += level - previous[k];
      }
      flux[i] = i == 0 ? 0 : sum;
      final swap = previous;
      previous = current;
      current = swap;
    }
    // 주변 평균보다 튀어나온 만큼만 남겨요.
    final envelope = Float64List(n);
    const half = 8;
    var total = 0.0;
    for (var i = 0; i < math.min(half, n); i++) {
      total += flux[i];
    }
    for (var i = 0; i < n; i++) {
      if (i + half < n) total += flux[i + half];
      if (i - half - 1 >= 0) total -= flux[i - half - 1];
      final count = math.min(n - 1, i + half) - math.max(0, i - half) + 1;
      envelope[i] = math.max(0, flux[i] - total / count);
    }
    return envelope;
  }

  /// 빠르기(BPM)와 첫 박의 시각(초). 박을 찾을 수 없으면 null.
  static (double, double)? estimateTempo(
    Float64List envelope,
    double hopSeconds,
  ) => tempoCandidates(envelope, hopSeconds).firstOrNull;

  /// 빠르기 후보들: (BPM, 첫 박의 시각). 맨 앞이 가장 그럴듯한 것이고,
  /// 그 뒤는 헷갈리기 쉬운 빠르기(2/3, 3/4, 4/3, 3/2배) 가운데
  /// 소리에서도 어느 정도 박이 잡히는 것들이에요.
  static List<(double, double)> tempoCandidates(
    Float64List envelope,
    double hopSeconds,
  ) {
    final n = envelope.length;
    final minLag = (60 / maxBpm / hopSeconds).floor();
    final maxLag = (60 / minBpm / hopSeconds).ceil();
    if (n < maxLag * 4) return const [];

    // 간격마다, 그만큼 밀었을 때 얼마나 겹치는지 (자기상관)
    final acf = Float64List(math.min(n ~/ 2, maxLag * 4 + 2));
    for (var lag = 1; lag < acf.length; lag++) {
      var sum = 0.0;
      for (var i = 0; i + lag < n; i++) {
        sum += envelope[i] * envelope[i + lag];
      }
      acf[lag] = sum / (n - lag);
    }
    double at(double lag) {
      final i = lag.floor();
      if (i < 1 || i + 1 >= acf.length) return 0;
      return acf[i] + (acf[i + 1] - acf[i]) * (lag - i);
    }

    var bestLag = 0;
    var bestScore = 0.0;
    final scores = <int, double>{};
    for (var lag = minLag; lag <= maxLag; lag++) {
      final bpm = 60 / (lag * hopSeconds);
      // 두 박·네 박 간격에서도 맞아떨어지는 간격을 더 믿어요.
      // 셋으로 쪼갠 간격이 잘 맞으면 한 박 반(점4분음표)을 박으로 잘못 본 거라 깎아요.
      var score =
          at(lag * 1.0) +
          0.5 * at(lag * 2.0) +
          0.5 * at(lag * 4.0) -
          at(lag / 3);
      if (score < 0) score = 0;
      // 사람이 보통 박으로 느끼는 빠르기(120 안팎)를 조금 더 쳐줘요.
      final octaves = math.log(bpm / tempoCenter) / math.ln2;
      score *= math.exp(-0.5 * (octaves / tempoWidth) * (octaves / tempoWidth));
      scores[lag] = score;
      if (score > bestScore) {
        bestScore = score;
        bestLag = lag;
      }
    }
    if (bestLag == 0 || bestScore <= 0) return const [];

    (double, double) refine(int peak) {
      // 봉우리 양옆 값으로 더 정확한 간격을 구해요.
      var lag = peak.toDouble();
      final a = scores[peak - 1], c = scores[peak + 1];
      if (a != null && c != null) {
        final denom = a - 2 * scores[peak]! + c;
        if (denom != 0) lag += 0.5 * (a - c) / denom;
      }
      // 첫 박: 박 간격으로 훑었을 때 커지는 순간이 가장 많이 걸리는 자리
      var bestPhase = 0.0, bestSum = -1.0;
      for (var phase = 0.0; phase < lag; phase += 1) {
        var sum = 0.0;
        for (var x = phase; x < n - 1; x += lag) {
          final i = x.round();
          sum += math.max(envelope[i], envelope[math.min(n - 1, i + 1)]);
        }
        if (sum > bestSum) {
          bestSum = sum;
          bestPhase = phase;
        }
      }
      return (60 / (lag * hopSeconds), bestPhase * hopSeconds);
    }

    // 빠르기가 ratio배인 언저리(±5%)에서 점수가 가장 높은 간격. 없으면 0.
    int peakNear(double ratio) {
      // 빠르기가 ratio배면 간격은 1/ratio배예요.
      final center = bestLag / ratio;
      var peak = 0;
      for (
        var lag = (center * 0.95).ceil();
        lag <= (center * 1.05).floor();
        lag++
      ) {
        final score = scores[lag];
        if (score != null && (peak == 0 || score > scores[peak]!)) peak = lag;
      }
      return peak;
    }

    // 너무 느리거나 빠르게 나왔으면 두 배·절반 쪽 봉우리로 옮겨요.
    final bestBpm = 60 / (bestLag * hopSeconds);
    final fold = bestBpm < foldLowBpm
        ? 2.0
        : bestBpm > foldHighBpm
        ? 0.5
        : 1.0;
    if (fold != 1) {
      final folded = peakNear(fold);
      if (folded != 0 && scores[folded]! > 0) {
        bestLag = folded;
        bestScore = scores[folded]!;
      }
    }

    final found = [refine(bestLag)];
    for (final ratio in const [2 / 3, 3 / 4, 4 / 3, 3 / 2]) {
      final peak = peakNear(ratio);
      if (peak != 0 && scores[peak]! >= retimeMinScore * bestScore) {
        found.add(refine(peak));
      }
    }
    return found;
  }

  /// 한 박 동안 음마다의 세기 (MIDI [NoteSpectrum.lowMidi]부터). 조용하면 null.
  static Float64List? _beatNotes(
    Float32List samples,
    double sampleRate,
    double start,
    double period,
    Float64List Function(NoteSpectrum spectrum)? noteLevels,
  ) {
    Float64List? sum;
    // 박의 끝, 그리고 박이 길면 가운데쯤에서도 한 번 더 들어요.
    final ends = [start + period, if (period > 0.55) start + period * 0.6];
    for (final end in ends) {
      final to = (end * sampleRate).round();
      final from = to - NoteSpectrum.windowSize;
      if (from < 0 || to > samples.length) continue;
      final spectrum = NoteSpectrum.analyze(
        Float32List.sublistView(samples, from, to),
        sampleRate,
      );
      if (spectrum == null) continue;
      final notes = noteLevels?.call(spectrum) ?? spectrum.notes;
      sum ??= Float64List(notes.length);
      for (var i = 0; i < notes.length; i++) {
        sum[i] += notes[i] * spectrum.strength;
      }
    }
    return sum;
  }

  /// 코드 번호: 0~11 장3화음(근음 C~B), 12~23 단3화음, 24 = 코드 없음.
  static const noChord = 24;

  static String chordName(int state) => state == noChord
      ? 'N.C.'
      : '${_sharpNames[state % 12]}${state >= 12 ? 'm' : ''}';

  static const _sharpNames = [
    'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B', //
  ];
  static const _flatNames = [
    'C', 'Db', 'D', 'Eb', 'E', 'F', 'Gb', 'G', 'Ab', 'A', 'Bb', 'B', //
  ];

  /// 한 박의 소리가 24개 코드와 얼마나 닮았는지.
  ///
  /// 음이름별 세기를 코드 구성음과 견주고(코사인 유사도),
  /// 낮은 음(베이스)이 그 코드의 근음이면 점수를 더 줘요.
  /// Am7(라·도·미·솔)과 C(도·미·솔)처럼 구성음이 겹칠 때 베이스가 갈라 줘요.
  static Float64List chordScores(Float64List? notes) {
    final scores = Float64List(25);
    if (notes == null) {
      scores[noChord] = 1;
      return scores;
    }
    final chroma = Float64List(12), bass = Float64List(12);
    var bassSum = 0.0;
    for (var i = 0; i < notes.length; i++) {
      final midi = NoteSpectrum.lowMidi + i;
      chroma[midi % 12] += notes[i];
      if (midi < bassTop) {
        bass[midi % 12] += notes[i];
        bassSum += notes[i];
      }
    }
    var norm = 0.0;
    for (final v in chroma) {
      norm += v * v;
    }
    norm = math.sqrt(norm);
    if (norm <= 0) {
      scores[noChord] = 1;
      return scores;
    }
    for (var root = 0; root < 12; root++) {
      final base = chroma[root] + chroma[(root + 7) % 12];
      final low = bassSum > 0 ? bassWeight * bass[root] / bassSum : 0.0;
      scores[root] =
          (base + chroma[(root + 4) % 12]) / (norm * math.sqrt(3)) + low;
      scores[root + 12] =
          (base + chroma[(root + 3) % 12]) / (norm * math.sqrt(3)) + low;
    }
    return scores;
  }

  /// 박마다의 점수를 보고, 코드가 너무 자주 바뀌지 않는 가장 그럴듯한 진행을 골라요.
  static List<int> smoothChords(List<Float64List?> beats) {
    final n = beats.length;
    if (n == 0) return const [];
    const states = 25;
    final best = List.generate(n, (_) => Float64List(states));
    final from = List.generate(n, (_) => Int32List(states));
    best[0].setAll(0, chordScores(beats[0]));
    for (var t = 1; t < n; t++) {
      final scores = chordScores(beats[t]);
      // 앞 박에서 가장 좋았던 코드 (다른 코드에서 넘어올 때 쓰려고)
      var top = 0;
      for (var s = 1; s < states; s++) {
        if (best[t - 1][s] > best[t - 1][top]) top = s;
      }
      for (var s = 0; s < states; s++) {
        final stay = best[t - 1][s];
        final change = best[t - 1][top] - changePenalty;
        if (stay >= change) {
          best[t][s] = stay + scores[s];
          from[t][s] = s;
        } else {
          best[t][s] = change + scores[s];
          from[t][s] = top;
        }
      }
    }
    var state = 0;
    for (var s = 1; s < states; s++) {
      if (best[n - 1][s] > best[n - 1][state]) state = s;
    }
    final path = List.filled(n, 0);
    for (var t = n - 1; t >= 0; t--) {
      path[t] = state;
      state = from[t][state];
    }
    return path;
  }

  /// [start]부터 [length]박 가운데 가장 많이 나온 코드 (같으면 먼저 나온 것).
  static int _majority(List<int> states, int start, int length) {
    final counts = <int, int>{};
    for (var b = start; b < start + length && b < states.length; b++) {
      counts[states[b]] = (counts[states[b]] ?? 0) + 1;
    }
    var bestState = states[start], bestCount = 0;
    for (var b = start; b < start + length && b < states.length; b++) {
      if (counts[states[b]]! > bestCount) {
        bestCount = counts[states[b]]!;
        bestState = states[b];
      }
    }
    return bestState;
  }

  /// 플랫 키로 보이면 코드 이름을 플랫(b)으로 바꿔 적어요.
  /// (#이 붙는 근음보다 b가 붙는 쪽이 자연스러운 경우: F, Bb, Eb, Ab 키 등)
  static List<String> _spell(List<String> chords) {
    // 나온 코드들이 가장 잘 들어맞는 장조를 찾아요.
    const diatonic = {0: false, 2: true, 4: true, 5: false, 7: false, 9: true};
    var bestKey = 0, bestScore = -1;
    for (var key = 0; key < 12; key++) {
      var score = 0;
      for (final chord in chords) {
        if (chord == 'N.C.') continue;
        final minor = chord.endsWith('m');
        final root = _sharpNames.indexOf(
          minor ? chord.substring(0, chord.length - 1) : chord,
        );
        if (diatonic[(root - key) % 12] == minor) score++;
      }
      if (score > bestScore) {
        bestScore = score;
        bestKey = key;
      }
    }
    const flatKeys = {5, 10, 3, 8, 1}; // F, Bb, Eb, Ab, Db
    if (!flatKeys.contains(bestKey)) return chords;
    return [
      for (final chord in chords)
        if (chord == 'N.C.')
          chord
        else
          () {
            final minor = chord.endsWith('m');
            final root = _sharpNames.indexOf(
              minor ? chord.substring(0, chord.length - 1) : chord,
            );
            return '${_flatNames[root]}${minor ? 'm' : ''}';
          }(),
    ];
  }
}
