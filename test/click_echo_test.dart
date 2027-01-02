// 메트로놈 소리가 마이크로 되돌아온 것을 듣고 기기의 지연을 재는 부분을 확인해요.
// 합성한 소리로만 본 것이라, 실제 스피커와 마이크에서 되는지는 기기로 봐야 해요.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/dsp/click_echo.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/practice/timing_judge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tool/eval_echo.dart' show roomClick;
import 'practice_test.dart' show addClick, addStrum, sampleRate, stepsOf;
import 'timing_shift_test.dart' show LatencyAudio, sheet, strums;

/// [signal]을 마이크처럼 0.015초마다 넘겨주고, 박은 [interval]초마다 알려 줘요.
/// [sound]가 false면 박을 알려 주지 않아요 (메트로놈 소리를 끈 것).
ClickEcho listen(
  Float32List signal, {
  double interval = 0.5,
  int beatsPerBar = 4,
  bool sound = true,
  double rate = sampleRate,
  double gain = 1,
}) {
  final echo = ClickEcho();
  final end = signal.length / rate;
  var beat = 0;
  const n = 16384;
  for (var t = 0.0; t < end; t += 0.015) {
    while (beat * interval <= t) {
      if (sound) {
        echo.beat(
          beat * interval,
          accent: beat % beatsPerBar == 0,
          interval: interval,
        );
      }
      beat++;
    }
    final last = (t * rate).round();
    final frame = Float32List(n);
    for (var i = 0; i < n; i++) {
      final src = last - n + i;
      if (src >= 0 && src < signal.length) frame[i] = signal[src];
    }
    echo.add(frame, t, rate, gain: gain);
  }
  return echo;
}

/// [beats]박 동안 박마다 메트로놈 소리가 [delay]초 늦게 들어와요.
Float32List clicks(
  int beats,
  double delay, {
  double interval = 0.5,
  double gain = 0.3,
  int beatsPerBar = 4,
}) {
  final signal = Float32List((sampleRate * (beats * interval + 1)).round());
  for (var b = 0; b < beats; b++) {
    addClick(
      signal,
      at: b * interval + delay,
      accent: b % beatsPerBar == 0,
      gain: gain,
    );
  }
  return signal;
}

void addNoise(Float32List signal, double level, [int seed = 7]) {
  final random = math.Random(seed);
  for (var i = 0; i < signal.length; i++) {
    signal[i] += level * (random.nextDouble() * 2 - 1);
  }
}

/// [signal]에, [from]초부터 박마다(0.5초) 메트로놈 소리가 [delay]초 늦게 들어온 것을 더해요.
/// [skip]: 앞의 몇 박은 안 들려요.
void addClicks(
  Float32List signal,
  double delay, {
  double from = 0,
  int skip = 0,
  double gain = 0.3,
}) {
  for (
    var b = skip;
    from + b * 0.5 + delay + 0.1 < signal.length / sampleRate;
    b++
  ) {
    addClick(
      signal,
      at: from + b * 0.5 + delay,
      accent: b % 4 == 0,
      gain: gain,
    );
  }
}

/// 120 BPM, 코드마다 2박.
Future<(PracticeController, LatencyAudio)> make(
  Float32List signal, {
  JudgeMode mode = JudgeMode.model,
  double reported = 0,
}) async {
  final audio = LatencyAudio()
    ..signal = signal
    ..reported = reported;
  final c = PracticeController(
    audio: audio,
    steps: stepsOf(sheet(16)),
    bpm: 120,
    beatsPerChord: 2,
    judgeMode: mode,
  );
  await c.setMic(true);
  return (c, audio);
}

/// [from]초에 시작해서 [until]초까지 쳐요.
void play(
  PracticeController c,
  LatencyAudio audio,
  double until, {
  double from = 0,
}) {
  c.start();
  var beat = 0;
  for (var t = from; t < until && c.running; t += 0.015) {
    while (from + beat * 0.5 <= t) {
      audio.onBeat?.call(beat, from + beat * 0.5);
      beat++;
    }
    audio.now = t;
    c.listenNow();
  }
}

/// 이미 시작한 연습을 이어서 쳐요 (박 번호는 0초부터 센 것).
void play2(
  PracticeController c,
  LatencyAudio audio, {
  required double from,
  required double until,
}) {
  var beat = (from / 0.5).ceil();
  for (var t = from; t < until && c.running; t += 0.015) {
    while (beat * 0.5 <= t) {
      audio.onBeat?.call(beat, beat * 0.5);
      beat++;
    }
    audio.now = t;
    c.listenNow();
  }
}

int good(PracticeController c) =>
    c.results.values.where((r) => r.chord?.verdict == ChordVerdict.good).length;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('연습 화면에서', () {
    for (final mode in JudgeMode.values) {
      test('$mode: 기기가 알려 주지 않는 큰 지연도 메트로놈 되울림이 들리면 처음부터 맞게 판정한다', () async {
        for (final delay in [0.15, 0.25, 0.28]) {
          final signal = strums(16, delay);
          addClicks(signal, delay);
          final (c, audio) = await make(signal, mode: mode);
          play(c, audio, 19.4);
          expect(c.latency, closeTo(delay, 0.003), reason: '$delay초');
          expect(good(c), 16, reason: '$delay초');
          expect(c.summary!.lateStarts, 0, reason: '$delay초');
          // 기기 지연을 박자 보정으로 뺐으니, 친 박자에서 따로 찾을 밀림은 없어요.
          expect(c.timingShift.abs(), lessThan(0.02), reason: '$delay초');
        }
      });
    }

    test('되울림이 안 들리면 (이어폰) 전과 똑같다: 큰 지연은 찾지 못한다', () async {
      final (c, audio) = await make(strums(16, 0.25));
      play(c, audio, 19.4);
      expect(c.latency, 0);
      expect(c.echoLatency, isNull);
      // 눈금 한 칸(0.25초)만큼 밀린 것은 친 박자만으로는 알 수 없어요.
      expect(good(c), lessThan(8));
    });

    test('박자 보정을 직접 정해 뒀으면 그 값을 그대로 둔다', () async {
      final signal = strums(16, 0.25);
      addClicks(signal, 0.25);
      final (c, audio) = await make(signal);
      c.setLatency(0.05);
      play(c, audio, 19.4);
      expect(c.latency, 0.05);
      expect(c.echoLatency, closeTo(0.25, 0.003));
    });

    test('메트로놈 소리를 꺼 두었으면 비슷한 소리가 들려도 쓰지 않는다', () async {
      final signal = strums(16, 0.25);
      addClicks(signal, 0.25);
      final (c, audio) = await make(signal);
      c.setSound(false);
      play(c, audio, 19.4);
      expect(c.latency, 0);
      expect(c.echoLatency, isNull);
    });

    test('기기가 알려 준 값과 거의 같으면 (12ms 안쪽) 보정을 바꾸지 않는다', () async {
      final signal = strums(16, 0.2);
      addClicks(signal, 0.208);
      final (c, audio) = await make(signal, reported: 0.2);
      play(c, audio, 19.4);
      expect(c.latency, 0.2);
      expect(c.echoLatency, closeTo(0.208, 0.003));
    });

    test('치는 도중에 처음 들렸으면 그 판에서는 바꾸지 않고, 다음에 시작할 때 쓴다', () async {
      final signal = Float32List((sampleRate * 40).round());
      final first = strums(16, 0.2);
      signal.setRange(0, first.length, first);
      // 처음 10박 동안은 메트로놈 소리가 안 들려요 (묻혔어요).
      addClicks(signal, 0.2, skip: 10);
      final (c, audio) = await make(signal);
      play(c, audio, 12);
      expect(c.running, isTrue);
      expect(c.latency, 0, reason: '치는 도중');
      expect(c.echoLatency, closeTo(0.2, 0.003));
      c.stop();
      c.start();
      expect(c.latency, closeTo(0.2, 0.003), reason: '다시 시작할 때');
      c.stop();
    });

    test('구간 반복에서는 다음 바퀴의 예비박에서 쓴다', () async {
      final signal = strums(16, 0.2);
      addClicks(signal, 0.2, skip: 6);
      final (c, audio) = await make(signal);
      c.setLoop(0, 1);
      // 예비박 4박 + 2칸(4박)을 치면 4.0초에 첫 바퀴가 끝나고 다시 예비박을 세요.
      play(c, audio, 3.9);
      expect(c.latency, 0, reason: '첫 바퀴');
      play2(c, audio, from: 3.9, until: 5.5);
      expect(c.latency, closeTo(0.2, 0.003), reason: '다음 바퀴');
    });

    test('치는 도중에 처음 들린 값도 바로 써서, 그 뒤의 코드는 맞게 판정한다', () async {
      for (final mode in JudgeMode.values) {
        final signal = strums(16, 0.25);
        // 처음 12박(예비박 4박 + 4칸) 동안은 메트로놈 소리가 안 들려요.
        addClicks(signal, 0.25, skip: 12);
        final (c, audio) = await make(signal, mode: mode);
        play(c, audio, 19.4);
        // 보정은 그대로 두고 (앞에서 잰 박자와 섞이지 않게) 밀린 정도로 맞춰요.
        expect(c.latency, 0, reason: '$mode');
        expect(c.timingShift, closeTo(0.25, 0.03), reason: '$mode');
        final after = [
          for (var i = 6; i < 16; i++) c.results[i]!.chord!.verdict,
        ];
        expect(
          after.where((v) => v == ChordVerdict.good).length,
          10,
          reason: '$mode: $after',
        );
      }
    });

    test('전에 잰 값은 다음 판에서 보정의 바탕으로만 쓴다 (이어폰을 꽂았을 수 있으니)', () async {
      // 첫 판: 스피커로 들어서 지연 0.02초를 쟀어요.
      final first = Float32List((sampleRate * 4).round());
      addClicks(first, 0.02);
      final (c, audio) = await make(first);
      play(c, audio, 3);
      expect(c.latency, closeTo(0.02, 0.003));
      c.stop();
      // 둘째 판: 블루투스 이어폰 (기기는 지연을 알려 주지 않고, 메트로놈도 안 들려요).
      // 소리가 0.15초 더 늦게 들어와요. 전에 잰 값 언저리로만 읽으면 -0.08초가 돼요.
      final second = Float32List((sampleRate * 26).round());
      const names = ['C', 'G', 'Am', 'F'];
      for (var s = 0; s < 16; s++) {
        for (var k = 0; k < 2; k++) {
          final at = 6.0 + s + k * 0.5 + 0.17;
          addStrum(second, names[s % 4], at: at, gain: 0.25, until: at + 0.49);
        }
      }
      audio.signal = second;
      play(c, audio, 23.4, from: 4);
      expect(c.latency, closeTo(0.02, 0.003));
      expect(c.timingShift, closeTo(0.16, 0.03));
    });

    test('스피커 지연이 달라지면 (블루투스) 되울림으로 잰 나머지를 새 값에 더해서 쓴다', () async {
      final signal = Float32List((sampleRate * 30).round());
      addClicks(signal, 0.2);
      final (c, audio) = await make(signal, reported: 0.05);
      play(c, audio, 3);
      expect(c.latency, closeTo(0.2, 0.003));
      c.stop();
      // 블루투스 이어폰을 연결: 스피커 지연이 0.05 → 0.17초, 메트로놈은 이제 안 들려요.
      final quiet = Float32List((sampleRate * 30).round());
      audio
        ..signal = quiet
        ..reported = 0.17;
      play(c, audio, 6, from: 3.5);
      expect(c.latency, closeTo(0.32, 0.003));
    });
  });

  group('잰 지연을 기준으로 밀린 정도 읽기 (TimingScore.estimate 의 known)', () {
    const grid = 0.25; // 120 BPM의 8분음표
    TimingJudgement hit(double offset) {
      final o = TimingJudge.wrap(offset, grid);
      return TimingJudgement(o, TimingJudge.verdictOf(o, grid), grid: grid);
    }

    test('박 사이를 더 많이 쳐도, 잰 값에 가까운 쪽을 박 위로 본다', () {
      for (final device in [0.0, 0.06, 0.15]) {
        final hits = [
          for (var i = 0; i < 12; i++) hit(device + 0.01),
          for (var i = 0; i < 24; i++) hit(device + 0.01 + grid / 2),
        ];
        // 모르면 많이 친 쪽(반 칸 옆)으로 읽어요.
        expect(
          TimingJudge.wrap(
            TimingScore.estimate(hits)!.shift - device - grid / 2,
            grid,
          ).abs(),
          lessThan(0.02),
          reason: '$device',
        );
        final found = TimingScore.estimate(hits, known: device)!;
        expect(found.shift, closeTo(device + 0.01, 0.005), reason: '$device');
        expect(found.period, grid);
      }
    });

    test('눈금 한 칸씩 차이 나는 값들 가운데 잰 값에 가장 가까운 것으로 읽는다', () {
      final hits = [for (var i = 0; i < 24; i++) hit(0.21)];
      expect(TimingScore.estimate(hits)!.shift, closeTo(-0.04, 0.005));
      expect(
        TimingScore.estimate(hits, known: 0.25)!.shift,
        closeTo(0.21, 0.005),
      );
      expect(
        TimingScore.estimate(hits, known: 0.5)!.shift,
        closeTo(0.46, 0.005),
      );
      expect(
        TimingScore.estimate(hits, known: 0)!.shift,
        closeTo(-0.04, 0.005),
      );
    });

    test('한곳에만 모여 있으면 (8분음표) 잰 값에서 멀어도 반 칸 옆으로 옮기지 않는다', () {
      // 늘 0.08초 늦게 치는 사람 (눈금의 4분의 1보다 더 늦게).
      final hits = [for (var i = 0; i < 24; i++) hit(0.08)];
      expect(TimingScore.estimate(hits, known: 0)!.shift, closeTo(0.08, 0.005));
    });

    test('두 자리에 비슷하게 쳤을 때도 (16분음표) 잰 값 쪽으로, 한 칸까지 아는 것으로', () {
      final hits = [
        for (var i = 0; i < 16; i++) hit(0.16),
        for (var i = 0; i < 16; i++) hit(0.16 + grid / 2),
      ];
      final found = TimingScore.estimate(hits, known: 0.15)!;
      expect(found.shift, closeTo(0.16, 0.005));
      expect(found.period, grid);
      expect(
        TimingScore.estimate(hits, known: 0.03)!.shift,
        closeTo(0.16 - grid / 2, 0.005),
      );
    });
  });

  test('되돌아온 메트로놈 소리에서 지연을 2ms 안쪽으로 잰다', () {
    for (final delay in [0.0, 0.02, 0.085, 0.15, 0.25, 0.4]) {
      final echo = listen(clicks(8, delay));
      expect(echo.delay, isNotNull, reason: '$delay초');
      expect(echo.delay!, closeTo(delay, 0.002), reason: '$delay초');
    }
  });

  test('예비박 네 번이면 찾는다', () {
    final echo = listen(clicks(4, 0.18));
    expect(echo.delay, closeTo(0.18, 0.002));
  });

  test('두 번만 들렸으면 아직 믿지 않는다', () {
    expect(listen(clicks(2, 0.18)).delay, isNull);
  });

  test('작게 들려도 (방의 바닥 소리보다 크면) 찾는다', () {
    final signal = clicks(8, 0.12, gain: 0.01);
    addNoise(signal, 0.002);
    expect(listen(signal).delay, closeTo(0.12, 0.003));
  });

  test('마이크가 소리를 작게 받는 기기: 연주를 키워 듣는 만큼 "너무 작은 소리"의 기준도 낮춘다', () {
    final signal = clicks(8, 0.12, gain: 0.0005);
    addNoise(signal, 0.00002);
    expect(listen(signal).delay, isNull);
    expect(listen(signal, gain: 20).delay, closeTo(0.12, 0.003));
  });

  test('방이 울려도 찾는다 (바로 온 소리와 울림 전체의 크기가 같거나, 울림이 더 클 때도)', () {
    for (final (rt60, direct) in [(0.4, 0.0), (0.6, -3.0)]) {
      final signal = Float32List((sampleRate * 6).round());
      for (var b = 0; b < 10; b++) {
        final wave = roomClick(sampleRate, b % 4 == 0, rt60, direct);
        final start = ((b * 0.5 + 0.18) * sampleRate).round();
        for (var i = 0; i < wave.length && start + i < signal.length; i++) {
          signal[start + i] += 0.1 * wave[i];
        }
      }
      expect(
        listen(signal).delay,
        closeTo(0.18, 0.003),
        reason: '울림 $rt60초, 바로 온 소리 ${direct}dB',
      );
    }
  });

  test('3/4박자, 다른 빠르기, 48000Hz에서도 찾는다', () {
    final waltz = listen(clicks(9, 0.1, beatsPerBar: 3), beatsPerBar: 3);
    expect(waltz.delay, closeTo(0.1, 0.002));
    final fast = listen(clicks(16, 0.2, interval: 0.3), interval: 0.3);
    expect(fast.delay, closeTo(0.2, 0.002));

    // 같은 소리를 48000Hz로 만들어요.
    const rate = 48000.0;
    final signal = Float32List((rate * 5).round());
    for (var b = 0; b < 8; b++) {
      final start = ((b * 0.5 + 0.13) * rate).round();
      final w = 2 * math.pi * (b % 4 == 0 ? 3520 : 2637) / rate;
      for (var i = start; i < start + 0.06 * rate; i++) {
        final t = (i - start) / rate;
        final env = t < 0.002 ? t / 0.002 : math.exp(-(t - 0.002) * 170);
        signal[i] += 0.3 * env * math.sin(w * (i - start));
      }
    }
    expect(listen(signal, rate: rate).delay, closeTo(0.13, 0.002));
  });

  test('기타를 같이 쳐도 메트로놈 소리가 들리면 찾는다', () {
    const names = ['C', 'G', 'Am', 'F'];
    final signal = clicks(16, 0.16, gain: 0.1);
    for (var b = 0; b < 16; b++) {
      // 박마다 조금씩 다르게 (±20ms) 쳐요.
      final at = b * 0.5 + 0.16 + 0.02 * math.sin(b * 1.7);
      addStrum(signal, names[b ~/ 4], at: at, gain: 0.25, until: at + 0.45);
    }
    expect(listen(signal).delay, closeTo(0.16, 0.003));
  });

  group('되울림이 아닌 소리는 믿지 않는다', () {
    test('메트로놈 소리가 안 들리면 (이어폰) 아무것도 찾지 않는다', () {
      const names = ['C', 'G', 'Am', 'F'];
      final signal = Float32List((sampleRate * 9).round());
      for (var b = 0; b < 16; b++) {
        final at = b * 0.5 + 0.1;
        addStrum(signal, names[b ~/ 4], at: at, gain: 0.25, until: at + 0.45);
      }
      addNoise(signal, 0.003);
      expect(listen(signal).delay, isNull);
    });

    test('메트로놈과 같은 높이의 음이 박마다 오래 울리는 것 (기타 줄의 배음)', () {
      final signal = Float32List((sampleRate * 9).round());
      for (var b = 0; b < 16; b++) {
        final start = ((b * 0.5 + 0.2) * sampleRate).round();
        final hz = b % 4 == 0 ? 3520 : 2637;
        for (var i = start; i < start + 0.4 * sampleRate; i++) {
          final t = (i - start) / sampleRate;
          signal[i] +=
              0.1 *
              math.exp(-t * 8) *
              (1 - math.exp(-t * 900)) *
              math.sin(2 * math.pi * hz * t);
        }
      }
      expect(listen(signal).delay, isNull);
    });

    test('박마다 나는 짧은 잡음 (피크 소리처럼 여러 음에 힘이 퍼진 소리)', () {
      final random = math.Random(3);
      final signal = Float32List((sampleRate * 9).round());
      for (var b = 0; b < 16; b++) {
        final start = ((b * 0.5 + 0.2) * sampleRate).round();
        for (var i = start; i < start + 0.02 * sampleRate; i++) {
          final t = (i - start) / sampleRate;
          signal[i] += 0.3 * math.exp(-t * 200) * (random.nextDouble() * 2 - 1);
        }
      }
      expect(listen(signal).delay, isNull);
    });

    test('박마다 들리지만 그때그때 다른 만큼 늦는 소리 (사람이 낸 소리)', () {
      final signal = Float32List((sampleRate * 9).round());
      for (var b = 0; b < 16; b++) {
        addClick(
          signal,
          at: b * 0.5 + 0.2 + 0.012 * math.sin(b * 2.3),
          accent: b % 4 == 0,
          gain: 0.3,
        );
      }
      expect(listen(signal).delay, isNull);
    });

    test('첫 박과 나머지 박의 음 높이가 메트로놈과 다르면 (높은 음만 계속)', () {
      final signal = Float32List((sampleRate * 9).round());
      for (var b = 0; b < 16; b++) {
        addClick(signal, at: b * 0.5 + 0.2, accent: true, gain: 0.3);
      }
      // 네 박에 한 번(첫 박)만 맞아서, 값을 정하지 못해요.
      expect(listen(signal).delay, isNull);
    });

    test('서서히 커지다가 뚝 끊기는 같은 높이의 음 (갑자기 울리지 않은 소리)', () {
      final signal = Float32List((sampleRate * 9).round());
      for (var b = 0; b < 16; b++) {
        final end = ((b * 0.5 + 0.2) * sampleRate).round();
        final hz = b % 4 == 0 ? 3520 : 2637;
        final length = (0.15 * sampleRate).round();
        for (var i = end - length; i < end; i++) {
          final t = (i - (end - length)) / sampleRate;
          signal[i] += 0.3 * (t / 0.15) * math.sin(2 * math.pi * hz * t);
        }
      }
      expect(listen(signal).delay, isNull);
    });

    test('박보다 먼저 들리는 소리 (되울림은 메트로놈보다 먼저 올 수 없다)', () {
      final signal = Float32List((sampleRate * 9).round());
      for (var b = 1; b < 16; b++) {
        addClick(signal, at: b * 0.5 - 0.1, accent: b % 4 == 0, gain: 0.3);
      }
      expect(listen(signal).delay, isNull);
    });

    test('너무 작은 소리 (진폭 0.0015 아래)', () {
      expect(listen(clicks(8, 0.1, gain: 0.0004)).delay, isNull);
    });

    test('메트로놈 소리를 꺼 두었으면 찾지 않는다', () {
      expect(listen(clicks(8, 0.1), sound: false).delay, isNull);
    });
  });

  test('한 박보다 늦게 되돌아오는 소리는 찾지 않는다 (틀린 값을 내지 않는다)', () {
    // 200 BPM (한 박 0.3초)에서 0.29초 늦게.
    final echo = listen(clicks(16, 0.29, interval: 0.3), interval: 0.3);
    expect(echo.delay, isNull);
  });

  test('한 박 넘게 늦으면 다음 박의 것처럼 보여도, 첫 박의 높은 음이 어긋나서 걸러진다', () {
    for (final bar in [2, 3, 4, 6]) {
      final echo = listen(
        clicks(24, 0.31, interval: 0.3, beatsPerBar: bar),
        interval: 0.3,
        beatsPerBar: bar,
      );
      expect(echo.delay, isNull, reason: '한 마디 $bar박');
    }
  });

  test('들리다가 안 들리게 되면 (이어폰을 꽂음) 들린 박의 수로 알 수 있다', () {
    final signal = clicks(8, 0.1);
    final echo = listen(signal);
    expect(echo.heardOf.$1, greaterThanOrEqualTo(7));
    final quiet = listen(Float32List((sampleRate * 5).round()));
    expect(quiet.heardOf.$1, 0);
    expect(quiet.heardOf.$2, greaterThanOrEqualTo(8));
  });
}
