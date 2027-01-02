// "코드가 바뀐 칸의 첫 타격"([starts])으로 박 위를 가리는 규칙은 기기 지연을 알 때만 써요.
// 모를 때 쓰면, 소리가 늦게 들어오는 기기에서 코드 바꾸기 직전의 16분음표가 첫 타격으로
// 읽혀서 제대로 찾은 값을 반 칸 틀리게 옮겨요 (네 번째 검토에서 찾은 것).
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/practice/timing_judge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show addClick, addStrum, sampleRate, stepsOf;
import 'timing_shift_test.dart' show LatencyAudio, run, sheet;

const names = ['C', 'G', 'Am', 'F'];

/// 120 BPM, 코드마다 2박(1초). 칸마다 [pattern](칸 시작에서의 초)에 쳐요. 전체가 [delay]초 늦게.
Float32List played(List<double> pattern, double delay, {int chords = 16}) {
  final signal = Float32List((sampleRate * (chords + 3.5)).round());
  for (var s = 0; s < chords; s++) {
    for (var k = 0; k < pattern.length; k++) {
      final at = 2.0 + s + pattern[k] + delay;
      final next = k + 1 < pattern.length ? pattern[k + 1] : 1.0;
      addStrum(
        signal,
        names[s % 4],
        at: at,
        gain: 0.25,
        until: at + (next - pattern[k]) - 0.02,
      );
    }
  }
  return signal;
}

/// 메트로놈 소리가 [delay]초 늦게 마이크로 되돌아온 것을 더해요. [from]번째 박부터 들려요.
Float32List withClicks(Float32List signal, double delay, {int from = 0}) {
  for (var b = from; b * 0.5 + delay + 0.1 < signal.length / sampleRate; b++) {
    addClick(signal, at: b * 0.5 + delay, accent: b % 4 == 0, gain: 0.3);
  }
  return signal;
}

/// [custom]: 박자 보정을 직접 맞춰 둔 값 (초).
Future<PracticeController> play(
  Float32List signal, {
  double reported = 0,
  double? custom,
  JudgeMode mode = JudgeMode.rules,
  void Function(PracticeController c, double t)? watch,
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
  if (custom != null) c.setLatency(custom);
  await c.setMic(true);
  if (watch == null) {
    run(c, audio, 19.4);
  } else {
    c.start();
    var beat = 0;
    for (var t = 0.0; t < 19.4 && c.running; t += 0.015) {
      while (beat * 0.5 <= t) {
        audio.onBeat?.call(beat, beat * 0.5);
        beat++;
      }
      audio.now = t;
      c.listenNow();
      watch(c, t);
    }
  }
  return c;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // 8분음표로 치다가, 칸의 끝(다음 코드 바로 앞)에 16분음표 하나를 더 넣는 주법:
  // "1 & 2 (e) & a" → 0, 0.25, 0.5, 0.625, 0.75, 0.875초. 박 위(8분음표 눈금)가 4번, 사이가 2번.
  const pickup = [0.0, 0.25, 0.5, 0.625, 0.75, 0.875];

  group('알려 주지 않는 기기 지연 + 코드 바꾸기 직전의 16분음표', () {
    test('기준: 지연을 알려 주면 밀린 정도는 0 언저리', () async {
      final c = await play(played(pickup, 0.15), reported: 0.15);
      expect(c.timingShift.abs(), lessThan(0.03));
    });

    test('기준: [starts] 없이 보면 많이 친 쪽(0.15초)을 눈금으로 본다', () {
      const grid = 0.25;
      TimingJudgement hit(double offset) {
        final o = TimingJudge.wrap(offset, grid);
        return TimingJudgement(o, TimingJudge.verdictOf(o, grid), grid: grid);
      }

      final hits = [
        for (var i = 0; i < 32; i++) hit(0.15),
        for (var i = 0; i < 16; i++) hit(0.15 + grid / 2),
      ];
      expect(TimingScore.estimate(hits)!.shift, closeTo(0.15, 0.005));
    });

    test('지연 0.15초를 알려 주지 않는 기기: 밀린 정도를 0.15초로 찾아야 한다', () async {
      // 앞 칸의 마지막 16분음표(첫 박 0.125초 전)는 0.15초 늦게 들어와서 칸이 넘어간 뒤
      // 0.025초에 들려요. 이것이 "코드가 바뀐 칸의 첫 타격"으로 적혀서, 반 칸 옆(0.025초)이
      // 박 위로 읽혀요.
      final seen = <double>[];
      final c = await play(
        played(pickup, 0.15),
        watch: (c, t) {
          if (seen.isEmpty || (seen.last - c.timingShift).abs() > 0.02) {
            seen.add(c.timingShift);
          }
        },
      );
      expect(
        c.timingShift,
        closeTo(0.15, 0.03),
        reason: 'starts=${c.recentStarts}, 지나온 값=$seen',
      );
    });

    test('알려 주지 않는 지연이 0.07초뿐이어도 (마이크 쪽 지연) 0.07초로 찾아야 한다', () async {
      // 앞 칸의 마지막 16분음표는 첫 박 0.055초 전에 들려요: "첫 박의 8분의 1박 앞부터"에 들어가요.
      final c = await play(played(pickup, 0.07));
      expect(
        c.timingShift,
        closeTo(0.07, 0.03),
        reason: 'starts=${c.recentStarts}',
      );
    });

    test('메트로놈 되울림이 들리면 처음부터 맞게 읽는다 (보정 0.15초, 남은 밀림 0)', () async {
      final c = await play(withClicks(played(pickup, 0.15), 0.15));
      expect(c.latency, closeTo(0.15, 0.003));
      expect(c.timingShift.abs(), lessThan(0.03));
      expect(c.summary!.lateStarts, 0);
    });

    test('치는 도중에 되울림이 들리기 시작해도 그 값 쪽으로 읽는다', () async {
      // 처음 12박(예비박 4 + 4칸)은 메트로놈 소리가 안 들려요.
      final seen = <double>[];
      final c = await play(
        withClicks(played(pickup, 0.15), 0.15, from: 12),
        watch: (c, t) {
          if (t > 9) seen.add(c.timingShift);
        },
      );
      // 치는 도중에는 보정을 바꾸지 않고, 밀린 정도로 맞춰요.
      expect(c.latency, 0);
      expect(
        seen.every((v) => (v - 0.16).abs() < 0.03),
        isTrue,
        reason: '$seen',
      );
      expect(c.summary!.meanOffsetMs! / 1000, closeTo(0.16, 0.03));
    });

    test('같은 기기에서, 화면에 바로 보여 주는 박자 판정이 박 위에서 친 것을 "벗어남"으로 보지 않는다', () async {
      final verdicts = <TimingVerdict, int>{};
      TimingJudgement? last;
      await play(
        played(pickup, 0.15),
        watch: (c, t) {
          final now = c.lastTiming;
          if (t > 12 && now != null && !identical(now, last)) {
            last = now;
            verdicts[now.verdict] = (verdicts[now.verdict] ?? 0) + 1;
          }
        },
      );
      // 여섯 번 가운데 네 번이 박 위(8분음표 눈금)예요. 그것들이 정박으로 보여야 해요.
      final onTime = verdicts[TimingVerdict.onTime] ?? 0;
      final off = verdicts[TimingVerdict.off] ?? 0;
      expect(onTime, greaterThan(off), reason: '$verdicts');
    });
  });

  group('박·"이"·"아"만 치는 주법 (박 사이를 더 많이 쳐요)', () {
    // timing_shift_test.dart 의 같은 주법 (박마다 0, 0.125, 0.375초). 지연 없음.
    Float32List pattern() {
      final signal = Float32List((sampleRate * 19.5).round());
      for (var s = 0; s < 16; s++) {
        for (var k = 0; k < 2; k++) {
          for (final at in [0.0, 0.125, 0.375]) {
            final t = 2.0 + s + k * 0.5 + at;
            addStrum(signal, names[s % 4], at: t, gain: 0.25, until: t + 0.06);
          }
        }
      }
      return signal;
    }

    void agrees(PracticeController c) {
      expect(c.timingShift.abs(), lessThan(0.03)); // 화면: 밀리지 않았다
      final s = c.summary!;
      // 요약도 박 위에서 친 것(셋 중 하나)을 눈금으로 보고, 평균 오차는 0 언저리여야 해요.
      expect(
        s.meanOffsetMs!.abs(),
        lessThan(30),
        reason:
            'strums=${s.strums}, between=${s.betweenStrums}, '
            'onTime=${s.onTimeStrums}, mean=${s.meanOffsetMs}ms, '
            'timingShift=${c.timingShift}',
      );
      expect(s.betweenStrums, greaterThan(s.strums));
    }

    test('박자 보정을 맞춰 둔 기기: 화면의 밀린 정도와 요약의 평균 오차가 같은 쪽을 본다', () async {
      agrees(await play(pattern(), custom: 0));
    });

    test('메트로놈 되울림이 들리는 기기: 화면과 요약이 같은 쪽을 본다', () async {
      agrees(await play(withClicks(pattern(), 0)));
    });

    test('기기 지연을 모르면 (보정도 안 했고 되울림도 안 들림) 많이 친 쪽을 눈금으로 본다', () async {
      // 이 주법에서는 반 칸 틀리게 읽는 거예요. 소리가 늦게 들어오는 기기에서 코드 바꾸기
      // 직전에 친 16분음표와 가를 수 없어서, 모를 때는 첫 타격으로 가리지 않아요.
      final c = await play(pattern());
      expect(c.timingShift, closeTo(0.13, 0.03));
      expect(c.summary!.meanOffsetMs! / 1000, closeTo(0.13, 0.03));
    });
  });
}
