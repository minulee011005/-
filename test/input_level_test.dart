// 마이크가 소리를 작게 받는 기기 (브라우저에 "크기를 알아서 맞추지 말라"고 해 두었어요).
// 판정에는 "이보다 작으면 조용한 것"이라는 기준이 있어서, 그런 기기에서는 제대로 쳐도 전부
// "못 들음"이 됐어요. 작게 들어온 연주는 알맞은 크기로 키워서 판정해요 (InputLevel).
// 잡음이나 짧게 두드리는 소리를 키워서 "쳤다"고 하면 안 돼요.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/dsp/input_level.dart';
import 'package:korean_chord_app/practice/dsp/onset_detector.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart'
    show FakeAudio, addClick, addStrum, sampleRate, stepsOf;

const chords = ['C', 'G', 'Am', 'F'];

/// 흰 잡음 (크기 [level], RMS).
void addNoise(Float32List signal, double level, {int seed = 3}) {
  final random = math.Random(seed);
  for (var i = 0; i < signal.length; i++) {
    signal[i] += level * math.sqrt(3) * (random.nextDouble() * 2 - 1);
  }
}

/// 120 BPM, 예비박 뒤 2.0초부터 C G Am F 를 2초씩. 앞의 [played]개 코드만 박마다 쳐요.
Float32List song(double gain, {int played = 4}) {
  final signal = Float32List((sampleRate * 12).round());
  for (var k = 0; k < played; k++) {
    for (var b = 0; b < 4; b++) {
      final at = 2.0 + k * 2 + b * 0.5;
      addStrum(
        signal,
        chords[k],
        at: at,
        gain: gain,
        until: 2.0 + k * 2 + 1.97,
      );
    }
  }
  return signal;
}

Future<PracticeController> practise(
  Float32List signal, {
  void Function(PracticeController c, double t)? each,
}) async {
  final audio = FakeAudio()..signal = signal;
  final c = PracticeController(
    audio: audio,
    steps: stepsOf('[C] [G] [Am] [F]'),
    bpm: 120,
  );
  await c.setMic(true);
  c.start();
  var beat = 0;
  for (var t = 0.0; t < 11.5 && c.running; t += 0.015) {
    while (beat * 0.5 <= t) {
      audio.onBeat?.call(beat, beat * 0.5);
      beat++;
    }
    audio.now = t;
    c.listenNow();
    each?.call(c, t);
  }
  expect(c.running, isFalse);
  return c;
}

List<ChordVerdict?> verdicts(PracticeController c) => [
  for (var i = 0; i < 4; i++) c.results[i]?.chord?.verdict,
];

/// [signal]을 마이크처럼 0.015초마다 넘겨주고, 끝났을 때의 배수를 돌려줘요.
double gainAfter(Float32List signal) {
  final audio = FakeAudio()..signal = signal;
  final level = InputLevel();
  final end = signal.length / sampleRate;
  while (audio.now < end) {
    audio.now += 0.015;
    final frame = audio.read()!;
    level.add(frame.samples, frame.endTime, frame.sampleRate);
  }
  return level.gain;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('보통 크기로 들어오는 연주는 건드리지 않는다 (줄이지도 않는다)', () {
    // 크게 들어온 것, 녹음들의 보통 크기, 녹음들 가운데 작은 편.
    for (final gain in [0.3, 0.05, 0.03]) {
      final signal = song(gain)..let((s) => addNoise(s, 0.00002));
      expect(gainAfter(signal), 1, reason: '크기 $gain');
    }
  });

  test('100분의 1 크기로 들어온 연주도 맞게 판정한다', () async {
    // 마이크 자체의 잡음이 아주 조금 있어요.
    final signal = song(0.003)..let((s) => addNoise(s, 0.00002));
    final c = await practise(signal);
    expect(verdicts(c), List.filled(4, ChordVerdict.good));
    expect(c.inputGain, greaterThan(5));
    // 배수를 바꾸는 순간을 "쳤다"로 세지 않아요: 박마다 한 번씩 16번 쳤어요.
    expect(c.summary!.strums, inInclusiveRange(12, 16));
  });

  test('잡음만 들릴 때는 키우지 않는다', () async {
    final signal = Float32List((sampleRate * 12).round());
    addNoise(signal, 0.003);
    expect(gainAfter(signal), 1);
    // 마이크가 늦게 켜져서 처음 3초는 아무 소리도 없었어도 (그 0을 방의 잡음으로 알면 안 돼요).
    final late = Float32List.fromList(signal)
      ..fillRange(0, (sampleRate * 3).round(), 0);
    expect(gainAfter(late), 1);
    final c = await practise(signal);
    expect(c.summary!.judgedChords, 0);
    expect(c.summary!.strums, 0);
  });

  test('짧게 두드리는 소리는 기준으로 삼지 않는다', () {
    final signal = Float32List((sampleRate * 12).round());
    addNoise(signal, 0.00002);
    final random = math.Random(1);
    for (var t = 2.1; t < 11; t += 0.37) {
      final start = (t * sampleRate).round();
      for (var i = 0; i < 2000; i++) {
        signal[start + i] +=
            0.01 * (random.nextDouble() * 2 - 1) * math.exp(-i / 300);
      }
    }
    expect(gainAfter(signal), 1);
  });

  test('치다가 멈추면, 키운 잡음을 연주로 듣지 않는다', () async {
    // 방의 잡음이 제법 있어요. 앞의 두 코드만 작게 치고 멈췄어요.
    final signal = song(0.003, played: 2)..let((s) => addNoise(s, 0.001));
    final c = await practise(signal);
    expect(c.inputGain, greaterThan(1.5));
    expect(verdicts(c).sublist(0, 2), [ChordVerdict.good, ChordVerdict.good]);
    // 안 친 두 칸은 "틀림"이 아니라 "못 들음".
    expect(c.summary!.judgedChords, 2);
    expect(c.summary!.unheardChords, 2);
  });

  test('방의 잡음이 크면 잡음이 조용한 기준을 넘지 않는 데까지만 키운다', () {
    final quietRoom = song(0.003)..let((s) => addNoise(s, 0.00002));
    final noisyRoom = song(0.003)..let((s) => addNoise(s, 0.003));
    final inQuiet = gainAfter(quietRoom), inNoisy = gainAfter(noisyRoom);
    expect(inQuiet, greaterThan(5));
    expect(inNoisy, inExclusiveRange(1.5, inQuiet * 0.85));
    // 그 잡음의 낮은 소리(800Hz 아래)만 남긴 크기를 재서, 키운 뒤의 크기를 봐요.
    final noise = Float32List((sampleRate * 2).round());
    addNoise(noise, 0.003);
    final alpha = 1 - math.exp(-2 * math.pi * InputLevel.cutoffHz / sampleRate);
    var f1 = 0.0, f2 = 0.0, f3 = 0.0, f4 = 0.0, sum = 0.0;
    for (final v in noise) {
      f1 += alpha * (v - f1);
      f2 += alpha * (f1 - f2);
      f3 += alpha * (f2 - f3);
      f4 += alpha * (f3 - f4);
      sum += f4 * f4;
    }
    final low = math.sqrt(sum / noise.length);
    expect(
      inNoisy * low,
      inInclusiveRange(InputLevel.quiet * 0.8, InputLevel.quiet * 1.5),
    );
  });

  test('메트로놈 소리가 크게 들어와도 연주 크기에 맞춘다', () {
    final alone = song(0.003)..let((s) => addNoise(s, 0.00002));
    final withClicks = song(0.003)..let((s) => addNoise(s, 0.00002));
    for (var b = 0; b < 24; b++) {
      addClick(withClicks, at: b * 0.5, accent: b % 4 == 0, gain: 0.3);
    }
    expect(gainAfter(withClicks), closeTo(gainAfter(alone), 0.01));
  });

  test('작게 들어온 메트로놈 되울림도 찾는다 (연주를 키워 듣는 만큼 기준을 낮춰서)', () async {
    // 메트로놈 소리가 0.1초 늦게, 되울림의 보통 기준(0.0015)보다 작게 들어와요.
    Float32List signal(bool played) {
      final out = song(0.001, played: played ? 4 : 0)
        ..let((s) => addNoise(s, 0.00002));
      for (var b = 0; b < 24; b++) {
        addClick(out, at: b * 0.5 + 0.1, accent: b % 4 == 0, gain: 0.0012);
      }
      return out;
    }

    final c = await practise(signal(true));
    expect(c.inputGain, greaterThan(5));
    expect(c.echoLatency, closeTo(0.1, 0.005));
    // 연주가 없으면 키우지 않으니 기준도 그대로예요.
    final silent = await practise(signal(false));
    expect(silent.inputGain, 1);
    expect(silent.echoLatency, isNull);
  });

  test('연습을 다시 시작해도 배수는 그대로, 마이크를 끄면 처음부터', () async {
    final signal = song(0.003)..let((s) => addNoise(s, 0.00002));
    final c = await practise(signal);
    final gain = c.inputGain;
    expect(gain, greaterThan(5));
    c.start();
    c.listenNow();
    expect(c.inputGain, gain);
    c.stop();
    await c.setMic(false);
    expect(c.inputGain, 1);
  });

  test('배수를 바꾸는 순간을 친 것으로 보지 않는다', () {
    // 줄 하나가 계속 울리고 있는데 (110Hz), 1초부터 8배로 키워서 넘겨줘요.
    List<double> onsets({required bool told}) {
      final detector = OnsetDetector(sampleRate);
      final found = <double>[];
      const n = 16384;
      var gain = 1.0;
      for (var t = 0.4; t < 2; t += 0.015) {
        final end = (t * sampleRate).round();
        final next = t >= 1 ? 8.0 : 1.0;
        if (next != gain) {
          if (told) detector.rescale(next / gain);
          gain = next;
        }
        final window = Float32List(n);
        for (var i = 0; i < n; i++) {
          final at = (end - n + i) / sampleRate;
          window[i] = gain * 0.01 * math.sin(2 * math.pi * 110 * at);
        }
        found.addAll(detector.process(window, t));
      }
      // 맨 처음(소리가 들어오기 시작한 때)에 잡히는 것은 빼요.
      found.removeWhere((at) => at < 0.9);
      return found;
    }

    expect(onsets(told: false), isNotEmpty);
    expect(onsets(told: true), isEmpty);
  });
}

extension<T> on T {
  T let(void Function(T) f) {
    f(this);
    return this;
  }
}
