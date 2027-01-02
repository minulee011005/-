import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/practice/timing_judge.dart';

import 'practice_test.dart' show FakeAudio, addStrum, sampleRate, stepsOf;

/// 박마다 [interval]초인 메트로놈에서 [at]초에 친 것.
TimingJudgement hit(double at, {double interval = 0.6}) =>
    TimingJudge.judge(onset: at, lastBeat: 0, interval: interval);

void main() {
  group('박자 점수 (TimingScore)', () {
    test('눈금에 맞춰 치면 모두 정박', () {
      final score = TimingScore.of([
        for (var i = 0; i < 16; i++) hit(i * 0.3 + (i.isEven ? 0.01 : -0.01)),
      ]);
      expect(score.counted, 16);
      expect(score.onTime, 16);
      expect(score.between, 0);
      expect(score.shift.abs(), lessThan(0.015));
    });

    test('모두 똑같이 80ms 늦으면 (기기 지연) 밀린 만큼 맞춰서 정박으로 본다', () {
      final score = TimingScore.of([
        for (var i = 0; i < 16; i++) hit(i * 0.3 + 0.08),
      ]);
      expect(score.onTime, 16);
      expect(score.shift, closeTo(0.08, 0.005));
    });

    test('눈금 절반 가까이 밀려도 (140ms) 밀린 만큼을 찾는다', () {
      final score = TimingScore.of([
        for (var i = 0; i < 16; i++) hit(i * 0.3 + 0.14),
      ]);
      expect(score.onTime, 16);
      expect(score.shift, closeTo(0.14, 0.005));
    });

    test('눈금 절반을 넘게 밀리면 (200ms) 일찍 친 것이 아니라 늦은 것으로 읽는다', () {
      // 0.3초 눈금에서 200ms 늦은 것과 100ms 이른 것은 소리로는 같아요.
      // 기기 지연은 늘 늦는 쪽이라 늦은 것으로 읽어요.
      final score = TimingScore.of([
        for (var i = 0; i < 16; i++) hit(i * 0.3 + 0.2),
      ]);
      expect(score.onTime, 16);
      expect(score.shift, closeTo(0.2, 0.005));
      expect(score.meanOffset, closeTo(0.2, 0.005));
    });

    test('조금 일찍 치는 버릇(-40ms)은 일찍으로 읽는다', () {
      final score = TimingScore.of([
        for (var i = 0; i < 16; i++) hit(i * 0.3 - 0.04),
      ]);
      expect(score.shift, closeTo(-0.04, 0.005));
    });

    test('친 횟수가 적으면 밀린 만큼을 맞추지 않는다', () {
      final score = TimingScore.of([
        for (var i = 0; i < 8; i++) hit(i * 0.3 + 0.08),
      ]);
      expect(score.shift, 0);
      expect(score.counted, 8);
      expect(score.onTime, 0);
    });

    test('16분음표 자리에서 친 것은 점수에 넣지 않는다', () {
      // 0.6초 박: 8분음표 눈금 0.3초, 16분음표는 그 사이 0.15초.
      final hits = [
        for (var i = 0; i < 12; i++) hit(i * 0.3),
        for (var i = 0; i < 6; i++) hit(i * 0.6 + 0.15),
      ];
      final score = TimingScore.of(hits);
      expect(score.counted, 12);
      expect(score.onTime, 12);
      expect(score.between, 6);
    });

    test('대부분 정박이고 몇 번만 늦으면 늦은 것은 정박이 아니다', () {
      final score = TimingScore.of([
        for (var i = 0; i < 12; i++) hit(i * 0.3),
        for (var i = 12; i < 16; i++) hit(i * 0.3 + 0.09),
      ]);
      expect(score.counted, 16);
      expect(score.onTime, 12);
      expect(score.shift.abs(), lessThan(0.02));
    });

    test('아무 때나 치면 정박 비율이 낮다', () {
      final random = math.Random(3);
      var rate = 0.0;
      const rounds = 50;
      for (var r = 0; r < rounds; r++) {
        final score = TimingScore.of([
          for (var i = 0; i < 40; i++) hit(random.nextDouble() * 24),
        ]);
        rate += score.onTime / math.max(1, score.counted);
      }
      expect(rate / rounds, lessThan(0.68));
    });

    test('아무 때나 친 것에서는 밀린 정도를 찾지 않는다', () {
      // 우연히 모여 보이는 것을 20번에 한 번쯤으로 막아요 (두 눈금에서 보니 열에 한 번쯤).
      final random = math.Random(7);
      var found = 0;
      const rounds = 400;
      for (var r = 0; r < rounds; r++) {
        final shift = TimingScore.shiftOf([
          for (var i = 0; i < 16; i++) hit(random.nextDouble() * 24),
        ]);
        if (shift != null) found++;
      }
      expect(found / rounds, lessThan(0.15));
    });

    test('밀린 정도를 못 찾았으면 가까운 것들로 슬쩍 옮기지도 않는다', () {
      // 눈금 한 칸(0.3초)에 고르게 퍼지게 쳤어요: 모이는 곳이 없어요.
      final hits = [
        for (var i = 0; i < 16; i++) hit(i * 0.3 + (i % 8) * 0.0375),
      ];
      expect(TimingScore.shiftOf(hits), isNull);
      final score = TimingScore.of(hits);
      expect(score.shift, 0);
      // 한 번씩 따로 본 것과 같아요.
      expect(
        score.onTime,
        hits.where((t) => t.verdict == TimingVerdict.onTime).length,
      );
    });

    test('16분음표 스트로크가 모두 70ms 늦어도 밀린 정도를 찾는다', () {
      // 8분음표 눈금에서 보면 절반이 눈금 사이라 서로 지워져요. 16분음표 눈금에서 찾아요.
      final score = TimingScore.of([
        for (var i = 0; i < 24; i++) hit(i * 0.15 + 0.07),
      ]);
      expect(score.shift, closeTo(0.07, 0.005));
      expect(score.counted, 12);
      expect(score.onTime, 12);
      expect(score.between, 12);
    });

    test('적게 쳐서 밀린 정도를 알 수 없으면 앞서 찾아 둔 값을 쓴다', () {
      final hits = [for (var i = 0; i < 8; i++) hit(i * 0.3 + 0.08)];
      expect(TimingScore.shiftOf(hits), isNull);
      final score = TimingScore.of(hits, fallbackShift: 0.08);
      expect(score.shift, 0.08);
      expect(score.onTime, 8);
      // 이번에 친 것으로 알 수 있으면 그 값이 먼저예요.
      final own = TimingScore.of([
        for (var i = 0; i < 16; i++) hit(i * 0.3),
      ], fallbackShift: 0.08);
      expect(own.shift.abs(), lessThan(0.01));
      expect(own.onTime, 16);
    });

    test('눈금 간격을 모르는 옛 판정은 그대로 센다', () {
      final score = TimingScore.of(const [
        TimingJudgement(0.01, TimingVerdict.onTime),
        TimingJudgement(0.08, TimingVerdict.late),
        TimingJudgement(0.2, TimingVerdict.off),
      ]);
      expect(score.counted, 2);
      expect(score.onTime, 1);
      expect(score.between, 1);
    });
  });

  group('연습 화면에서 기기 지연이 클 때', () {
    // 120 BPM, 코드마다 2박(1초), 8분음표로 쳐요. 소리가 전부 [delay]초 늦게 들어와요.
    Future<PracticeController> play(double delay, {int chords = 8}) async {
      const names = ['C', 'G', 'Am', 'F'];
      final signal = Float32List((sampleRate * (chords + 3.5)).round());
      for (var s = 0; s < chords; s++) {
        for (var k = 0; k < 4; k++) {
          final at = 2.0 + s + k * 0.25 + delay;
          addStrum(signal, names[s % 4], at: at, gain: 0.25, until: at + 0.24);
        }
      }
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf(
          [for (var s = 0; s < chords; s++) '[${names[s % 4]}]'].join(' '),
        ),
        bpm: 120,
        beatsPerChord: 2,
        judgeMode: JudgeMode.rules,
      );
      await c.setMic(true);
      c.start();
      var beat = 0;
      for (var t = 0.0; t < chords + 3.4 && c.running; t += 0.015) {
        while (beat * 0.5 <= t) {
          audio.onBeat?.call(beat, beat * 0.5);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }
      return c;
    }

    test('늘 140ms 늦게 들어와도, 충분히 친 뒤에는 "늦게 바꿈"이라고 하지 않는다', () async {
      final c = await play(0.14);
      expect(c.timingShift, closeTo(0.14, 0.02));
      // 처음 몇 칸은 아직 밀린 정도를 몰라요. 넷째 칸을 지나면 (12번 넘게 침) 알아요.
      for (var s = 5; s < 8; s++) {
        expect(c.results[s]!.lateStart, isFalse, reason: '$s번 칸');
      }
      expect(c.summary!.onTimeStrums, greaterThan(c.summary!.strums * 0.8));
    });

    test('지연이 없으면 밀린 정도는 0에 가깝고 "늦게 바꿈"도 없다', () async {
      final c = await play(0);
      expect(c.timingShift.abs(), lessThan(0.02));
      expect(c.results.values.where((r) => r.lateStart == true), isEmpty);
    });
  });

  group('연습 요약', () {
    test('박 사이에서 친 것은 정박 비율에 넣지 않는다', () {
      final summary = PracticeSummary.of([
        StepResult()
          ..timings.addAll([
            for (var i = 0; i < 8; i++) hit(i * 0.3),
            hit(0.15),
            hit(0.75),
          ]),
      ]);
      expect(summary.strums, 8);
      expect(summary.onTimeStrums, 8);
      expect(summary.betweenStrums, 2);
    });

    test('모두 똑같이 늦으면 정박으로 세고, 얼마나 늦는지는 알려 준다', () {
      final summary = PracticeSummary.of([
        StepResult()
          ..timings.addAll([for (var i = 0; i < 20; i++) hit(i * 0.3 + 0.07)]),
      ]);
      expect(summary.strums, 20);
      expect(summary.onTimeStrums, 20);
      expect(summary.meanOffsetMs, closeTo(70, 5));
    });
  });
}
