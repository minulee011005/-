// "이 기기에서 늘 밀리는 정도"를 찾아서 쓰는 부분을 확인해요 (다시 검토해서 고친 것들).
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/practice/timing_judge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show FakeAudio, addStrum, sampleRate, stepsOf;

TimingJudgement hit(double offset, double grid) {
  final o = TimingJudge.wrap(offset, grid);
  return TimingJudgement(o, TimingJudge.verdictOf(o, grid), grid: grid);
}

/// 기기가 알려 주는 스피커 지연을 바꿀 수 있는 가짜 소리.
class LatencyAudio extends FakeAudio {
  double reported = 0;
  @override
  double get outputLatency => reported;
}

/// 120 BPM, 코드마다 2박(1초). 박마다 [perBeat]번씩 쳐요. 소리가 전부 [delay]초 늦게 들어와요.
Float32List strums(int chords, double delay, {int perBeat = 1}) {
  const names = ['C', 'G', 'Am', 'F'];
  final signal = Float32List((sampleRate * (chords + 3.5)).round());
  final gap = 0.5 / perBeat;
  for (var s = 0; s < chords; s++) {
    for (var k = 0; k < 2 * perBeat; k++) {
      final at = 2.0 + s + k * gap + delay;
      addStrum(
        signal,
        names[s % 4],
        at: at,
        gain: 0.25,
        until: at + gap - 0.01,
      );
    }
  }
  return signal;
}

String sheet(int chords) => [
  for (var s = 0; s < chords; s++) '[${const ['C', 'G', 'Am', 'F'][s % 4]}]',
].join(' ');

void run(PracticeController c, FakeAudio audio, double until) {
  c.start();
  var beat = 0;
  for (var t = 0.0; t < until && c.running; t += 0.015) {
    while (beat * 0.5 <= t) {
      audio.onBeat?.call(beat, beat * 0.5);
      beat++;
    }
    audio.now = t;
    c.listenNow();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('밀린 정도 찾기', () {
    test('8분음표에 16분음표를 섞어 쳐도, 더 많이 친 쪽을 눈금으로 본다', () {
      const grid = 0.3; // 100 BPM
      for (final d in [-0.04, 0.0, 0.05, 0.12]) {
        final score = TimingScore.of([
          for (var i = 0; i < 12; i++) hit(d, grid),
          for (var i = 0; i < 6; i++) hit(d + grid / 2, grid),
        ]);
        expect(score.shift, closeTo(d, 0.005), reason: '$d초 밀림');
        expect(score.counted, 12, reason: '$d초 밀림');
        expect(score.between, 6, reason: '$d초 밀림');
      }
    });

    test('16분음표로만 고르게 치면 반 칸까지만 알 수 있다', () {
      const grid = 0.3;
      final found = TimingScore.estimate([
        for (var i = 0; i < 10; i++) hit(0.03, grid),
        for (var i = 0; i < 10; i++) hit(0.03 + grid / 2, grid),
      ])!;
      expect(found.period, closeTo(grid / 2, 1e-9));
      expect(found.shift, closeTo(0.03, 0.005));
    });

    test('조금만 모여 있는 것은, 칠 때마다 다시 보는 쪽(더 엄격한 기준)에서는 안 믿는다', () {
      const grid = 0.25;
      // 0.1초 언저리에 고르게 넓게 퍼져 있어요 (±66ms).
      final hits = [
        for (var i = 0; i < 12; i++) hit(0.1 + (i - 5.5) * 0.012, grid),
      ];
      expect(TimingScore.estimate(hits), isNotNull);
      expect(TimingScore.estimate(hits, notByChance: 6), isNull);
    });

    test('가를 수 없는 값들 가운데 전에 찾아 둔 값과 가까운 쪽으로 읽는다', () {
      expect(TimingScore.nearest(-0.0375, 0.1875, 0.15), closeTo(0.15, 1e-9));
      expect(TimingScore.nearest(0.02, 0.25, 0), closeTo(0.02, 1e-9));
      // 160 BPM에서 0.15초 밀린 것은 혼자 보면 0.0375초 이른 것으로 읽혀요.
      const grid = 0.1875;
      final hits = [for (var i = 0; i < 16; i++) hit(0.15, grid)];
      expect(TimingScore.of(hits).shift, closeTo(-0.0375, 0.003));
      final score = TimingScore.of(hits, fallbackShift: 0.14);
      expect(score.shift, closeTo(0.15, 0.003));
      expect(score.meanOffset, closeTo(0.15, 0.003));
      expect(score.onTime, 16);
    });

    test('빠르기를 바꿔 가며 친 것이 섞여 있어도, 찾아 둔 값(초)으로 다 같이 본다', () {
      for (final bpm in [80.0, 90.0, 100.0]) {
        final hits = [
          for (var i = 0; i < 16; i++) hit(0.15, 30 / bpm),
          for (var i = 0; i < 16; i++) hit(0.15, 0.25),
        ];
        final score = TimingScore.of(hits, fallbackShift: 0.15);
        expect(score.counted, 32, reason: '$bpm + 120 BPM');
        expect(score.onTime, 32, reason: '$bpm + 120 BPM');
        expect(score.shift, closeTo(0.15, 0.005), reason: '$bpm + 120 BPM');
      }
    });

    test('16분음표 눈금에서 찾은 값은 반 칸까지만 안다고 알려 준다', () {
      const grid = 0.3;
      // 박과 그 사이사이를 2:1이 아니라 1:2로 (당김음) 쳐도, 아는 것은 반 칸까지예요.
      final found = TimingScore.estimate([
        for (var i = 0; i < 8; i++) hit(0.01, grid),
        for (var i = 0; i < 16; i++) hit(0.01 + grid / 2, grid),
      ])!;
      expect(found.period, closeTo(grid / 2, 1e-9));
    });

    test('16분음표를 섞어 "반 칸 옆"을 더 많이 쳐도, 코드가 바뀐 칸의 첫 타격이 있는 쪽을 박으로 본다', () {
      const grid = 0.3;
      for (final d in [-0.03, 0.0, 0.04]) {
        // 박과 그 사이사이를 1:2로, 1:3으로 (한쪽이 뚜렷하게 많아서 그쪽만으로도 모여 보여요).
        for (final many in [12, 18]) {
          final hits = [
            for (var i = 0; i < 6; i++) hit(d, grid),
            for (var i = 0; i < many; i++) hit(d + grid / 2, grid),
          ];
          expect(
            TimingScore.estimate(hits)!.shift,
            closeTo(d + grid / 2, 0.005),
            reason: '첫 타격을 모르면 많이 친 쪽 ($d, $many)',
          );
          final found = TimingScore.estimate(hits, starts: [d, d + 0.01, d])!;
          expect(found.shift, closeTo(d, 0.005), reason: '$d, $many');
          expect(found.period, closeTo(grid, 1e-9), reason: '$d, $many');
        }
      }
    });

    test('첫 타격이 많이 친 쪽에 있으면 그대로 둔다 (기기 지연이 반 칸쯤인 것)', () {
      const grid = 0.3;
      final hits = [
        for (var i = 0; i < 12; i++) hit(0.15, grid),
        for (var i = 0; i < 6; i++) hit(0.0, grid),
      ];
      final found = TimingScore.estimate(
        hits,
        starts: [0.15, 0.16, 0.14, 0.0],
      )!;
      expect(found.shift, closeTo(0.15, 0.005));
    });

    test('첫 타격으로는 덜 밀린 쪽으로만 옮긴다 (코드를 늘 반 칸 늦게 바꾸는 사람)', () {
      const grid = 0.3;
      // 박과 그 사이사이를 2:1로, 1:1로 치면서 코드는 늘 반 칸 늦게 바꿔요.
      for (final half in [6, 12]) {
        final hits = [
          for (var i = 0; i < 12; i++) hit(0.0, grid),
          for (var i = 0; i < half; i++) hit(0.15, grid),
        ];
        final found = TimingScore.estimate(hits, starts: [0.15, 0.15, 0.16])!;
        expect(found.shift, closeTo(0.0, 0.005), reason: '$half');
      }
      // 한쪽만 많이 쳐서 그쪽이 눈금으로 보일 때도.
      final found = TimingScore.estimate(
        [
          for (var i = 0; i < 30; i++) hit(0.0, grid),
          for (var i = 0; i < 10; i++) hit(0.15, grid),
        ],
        starts: [0.15, 0.15, 0.16],
      )!;
      expect(found.shift, closeTo(0.0, 0.005));
    });

    test('첫 타격이 두 번뿐이거나 양쪽에 갈려 있으면 그것으로 가르지 않는다', () {
      const grid = 0.3;
      final hits = [
        for (var i = 0; i < 6; i++) hit(0.0, grid),
        for (var i = 0; i < 12; i++) hit(0.15, grid),
      ];
      for (final starts in [
        [0.0, 0.01],
        [0.0, 0.0, 0.0, 0.15, 0.15],
      ]) {
        final found = TimingScore.estimate(hits, starts: starts)!;
        expect(found.shift, closeTo(0.15, 0.005), reason: '$starts');
        expect(found.period, closeTo(grid / 2, 1e-9), reason: '$starts');
      }
    });

    test('한쪽만 많이 쳐서 그쪽이 눈금으로 보일 때도, 첫 타격 세 번이 뚜렷하게 반대쪽이어야 옮긴다', () {
      const grid = 0.3;
      final hits = [
        for (var i = 0; i < 10; i++) hit(0.0, grid),
        for (var i = 0; i < 30; i++) hit(0.15, grid),
      ];
      for (final starts in [
        [0.0, 0.01],
        [0.0, 0.0, 0.0, 0.15, 0.15],
      ]) {
        final found = TimingScore.estimate(hits, starts: starts)!;
        expect(found.shift, closeTo(0.15, 0.005), reason: '$starts');
      }
      final found = TimingScore.estimate(hits, starts: [0.0, 0.0, 0.01, 0.15])!;
      expect(found.shift, closeTo(0.0, 0.005));
    });

    test('기기가 반 칸 늦는데 8분음표로만 치면, 반대쪽에 어쩌다 친 것 때문에 옮기지 않는다', () {
      const grid = 0.3;
      // 반대쪽(0초 자리)에는 세 번뿐: 앞 칸 끝의 16분음표가 늦게 들어온 것.
      final hits = [
        for (var i = 0; i < 30; i++) hit(0.15, grid),
        for (var i = 0; i < 3; i++) hit(0.0, grid),
      ];
      final found = TimingScore.estimate(hits, starts: [0.0, 0.0, 0.0])!;
      expect(found.shift, closeTo(0.15, 0.005));
    });

    test('8분음표로만 치는 사람이 코드를 늘 반 칸 늦게 바꿔도, 그쪽을 박으로 보지 않는다', () {
      const grid = 0.3;
      // 반 칸 옆에는 늦게 바꾼 첫 타격 세 번뿐이에요.
      final hits = [
        for (var i = 0; i < 30; i++) hit(0.0, grid),
        for (var i = 0; i < 3; i++) hit(0.15, grid),
      ];
      final found = TimingScore.estimate(hits, starts: [0.15, 0.15, 0.15])!;
      expect(found.shift, closeTo(0.0, 0.005));
    });

    test('몇 번 안 친 바퀴는 찾아 둔 값을 받아서 쓴다', () {
      const grid = 0.25;
      final results = [
        StepResult()
          ..timings.addAll([for (var i = 0; i < 8; i++) hit(0.14, grid)]),
      ];
      expect(PracticeSummary.of(results).onTimeStrums, 0);
      final summary = PracticeSummary.of(results, shift: 0.14);
      expect(summary.strums, 8);
      expect(summary.onTimeStrums, 8);
    });
  });

  group('스윙', () {
    /// [bpm]에서 박마다 박과 "엔"을 쳐요. "엔"은 [swing](눈금 간격의 비율)만큼 늦춰서,
    /// 전체는 [delay]초 늦게.
    List<TimingJudgement> shuffle(
      double bpm,
      double swing, {
      int beats = 16,
      double delay = 0,
      double jitter = 0,
    }) {
      final interval = 60 / bpm, grid = interval / 2;
      final random = math.Random(1);
      double wobble() =>
          jitter == 0 ? 0 : (random.nextDouble() * 2 - 1) * jitter;
      return [
        for (var b = 0; b < beats; b++) ...[
          TimingJudge.judge(
            onset: 10 + b * interval + delay + wobble(),
            lastBeat: 10 + b * interval,
            interval: interval,
          ),
          TimingJudge.judge(
            onset: 10 + b * interval + grid * (1 + swing) + delay + wobble(),
            lastBeat: 10 + b * interval,
            interval: interval,
          ),
        ],
      ];
    }

    test('뒤 박을 늘 같은 만큼 늦춰 치면 그 자리를 기준으로 본다', () {
      for (final bpm in [90.0, 100.0, 120.0, 140.0]) {
        final score = TimingScore.of(shuffle(bpm, 1 / 3));
        expect(score.swing, closeTo(1 / 3, 0.02), reason: '$bpm BPM');
        expect(score.shift.abs(), lessThan(0.005), reason: '$bpm BPM');
        expect(score.counted, 32, reason: '$bpm BPM');
        expect(score.onTime, 32, reason: '$bpm BPM');
        expect(score.meanOffset.abs(), lessThan(0.005), reason: '$bpm BPM');
      }
    });

    test('기기 지연이 커서 박과 "엔"이 바뀌어 적혀도 같다', () {
      // 120 BPM에서 0.17초 늦으면, 박에 친 것이 "엔" 눈금에 더 가까워요.
      final score = TimingScore.of(shuffle(120, 1 / 3, delay: 0.17));
      expect(score.swing, closeTo(1 / 3, 0.02));
      expect(score.shift, closeTo(0.17, 0.005));
      expect(score.onTime, 32);
    });

    test('기기 지연이 얼마든 스윙을 똑같이 알아본다', () {
      // 박에 친 것과 "엔"에 친 것이 같은 눈금에 가깝게 적히는 지연(120 BPM에서 40~125ms)도.
      for (var delay = 0.0; delay <= 0.25; delay += 0.0125) {
        final score = TimingScore.of(
          shuffle(120, 1 / 3, delay: delay, jitter: 0.02),
        );
        expect(score.swing, closeTo(1 / 3, 0.06), reason: '$delay초');
        expect(score.onTime, greaterThanOrEqualTo(30), reason: '$delay초');
      }
    });

    test('박마다 한 번씩 들쭉날쭉하게 친 것은, 기기 지연이 얼마든 스윙으로 보지 않는다', () {
      // 지연이 눈금 반 칸 언저리면 친 것의 절반은 박, 절반은 "엔"으로 적혀요.
      // 그걸 두 무리로 보고 서로 당겨 놓으면 흐트러진 연주가 정박으로 둔갑해요.
      for (final jitter in [0.04, 0.07]) {
        int? atZero;
        for (var delay = 0.0; delay <= 0.25; delay += 0.0125) {
          final random = math.Random(5);
          final hits = [
            for (var b = 0; b < 32; b++)
              TimingJudge.judge(
                onset:
                    10 +
                    b * 0.5 +
                    delay +
                    (random.nextDouble() * 2 - 1) * jitter,
                lastBeat: 10 + b * 0.5,
                interval: 0.5,
              ),
          ];
          final score = TimingScore.of(hits);
          expect(score.swing, 0, reason: '$jitter, $delay초');
          atZero ??= score.onTime;
          expect(
            score.onTime,
            inInclusiveRange(atZero - 3, atZero + 3),
            reason: '$jitter, $delay초',
          );
        }
      }
    });

    test('몇 번 안 친 바퀴도, 스윙으로 치고 있던 것을 알면 그 자리를 기준으로 본다', () {
      for (final bpm in [100.0, 120.0, 140.0]) {
        for (final beats in [4, 6, 7]) {
          final lap = shuffle(bpm, 1 / 3, beats: beats);
          // 모르면 절반만 정박이에요.
          expect(
            TimingScore.of(lap).onTime,
            lessThan(lap.length),
            reason: '$bpm BPM, $beats박',
          );
          final score = TimingScore.of(
            lap,
            fallbackSwing: 1 / 3,
            fallbackSwingAt: 0,
          );
          expect(score.counted, lap.length, reason: '$bpm BPM, $beats박');
          expect(score.onTime, lap.length, reason: '$bpm BPM, $beats박');
          expect(
            score.shift.abs(),
            lessThan(0.01),
            reason: '$bpm BPM, $beats박',
          );
        }
      }
      // 지연이 있는 기기에서도 (찾아 둔 값과 같이 넘겨요).
      final lap = shuffle(120, 1 / 3, beats: 4, delay: 0.14);
      final score = TimingScore.of(
        lap,
        fallbackShift: 0.14,
        fallbackSwing: 1 / 3,
        fallbackSwingAt: 0.14,
      );
      expect(score.onTime, 8);
      final summary = PracticeSummary.of(
        [StepResult()..timings.addAll(lap)],
        shift: 0.14,
        swing: 1 / 3,
        swingAt: 0.14,
      );
      expect(summary.onTimeStrums, 8);
    });

    test('화면에 바로 보여 주는 값도 스윙을 맞춰서 낸다', () {
      final lap = shuffle(120, 1 / 3, beats: 4, delay: 0.14);
      for (final t in lap) {
        expect(
          TimingScore.centered(t, 0.14, swing: 1 / 3, swingAt: 0.14).abs(),
          lessThan(0.005),
        );
      }
    });

    test('똑바로 친 8분음표는 스윙으로 보지 않는다', () {
      final score = TimingScore.of(shuffle(120, 0, jitter: 0.02));
      expect(score.swing, 0);
      expect(score.onTime, 32);
    });

    test('뒤 박이 조금 늦는 정도(눈금의 18% 미만)는 스윙이 아니라 조금 늦은 것', () {
      // 120 BPM에서 "엔"만 30ms 늦게.
      final score = TimingScore.of(shuffle(120, 0.12));
      expect(score.swing, 0);
      expect(score.counted, 32);
    });

    test('뒤 박이 들쭉날쭉하면 스윙으로 보지 않는다', () {
      final random = math.Random(3);
      const grid = 0.25;
      final hits = [
        for (var i = 0; i < 16; i++) hit(0, grid),
        for (var i = 0; i < 16; i++)
          TimingJudgement(
            TimingJudge.wrap(random.nextDouble() * grid, grid),
            TimingVerdict.off,
            grid: grid,
            offBeat: true,
          ),
      ];
      expect(TimingScore.of(hits).swing, 0);
    });

    test('스윙으로 쳐도 흐트러진 것은 정박으로 세지 않는다', () {
      final score = TimingScore.of(shuffle(100, 1 / 3, jitter: 0.09));
      expect(score.onTime, lessThan(score.counted * 0.75));
    });
  });

  group('연습 화면에서', () {
    Future<(PracticeController, LatencyAudio)> make(
      int chords,
      double delay, {
      int perBeat = 1,
    }) async {
      final audio = LatencyAudio()
        ..signal = strums(chords, delay, perBeat: perBeat);
      final c = PracticeController(
        audio: audio,
        steps: stepsOf(sheet(chords)),
        bpm: 120,
        beatsPerChord: 2,
        judgeMode: JudgeMode.rules,
      );
      await c.setMic(true);
      return (c, audio);
    }

    test('박마다 한 번씩만 쳐도 (앞 칸의 끝 스트로크가 없어도) 밀린 만큼 빼고 "늦게 바꿈"을 본다', () async {
      final (c, audio) = await make(16, 0.17);
      run(c, audio, 19.4);
      expect(c.timingShift, closeTo(0.17, 0.03));
      // 밀린 정도를 알기 전에 "늦게 바꿈"으로 적힌 앞쪽 칸도 끝날 때 다시 봐요.
      expect(c.summary!.starts, 15);
      expect(c.summary!.lateStarts, 0);
      for (var s = 1; s < 16; s++) {
        expect(c.results[s]!.startBeats!.abs(), lessThan(0.2), reason: '$s번 칸');
      }
    });

    test('박, "이", "아"만 치는 16분음표 주법 (뒤 16분이 더 많음)도 반 칸 밀린 것으로 읽지 않는다', () async {
      // 120 BPM, 코드마다 2박. 박마다 박·0.125초·0.375초에 쳐요 ("엔"은 안 쳐요).
      const names = ['C', 'G', 'Am', 'F'];
      Float32List pattern({int? lateAt}) {
        final signal = Float32List((sampleRate * 19.5).round());
        for (var s = 0; s < 16; s++) {
          for (var k = 0; k < 2; k++) {
            for (final (at, len) in [
              (0.0, 0.06),
              (0.125, 0.06),
              (0.375, 0.06),
            ]) {
              // 늦게 바꾼 칸은 첫 박의 박과 "이"를 못 쳐요.
              if (s == lateAt && k == 0 && at < 0.3) continue;
              final t = 2.0 + s + k * 0.5 + at;
              addStrum(signal, names[s % 4], at: t, gain: 0.25, until: t + len);
            }
          }
        }
        return signal;
      }

      Future<PracticeController> play(Float32List signal) async {
        final audio = LatencyAudio()..signal = signal;
        final c = PracticeController(
          audio: audio,
          steps: stepsOf(sheet(16)),
          bpm: 120,
          beatsPerChord: 2,
          judgeMode: JudgeMode.rules,
        );
        // 박자 보정을 맞춰 둔 기기예요. 기기 지연을 모르면 첫 타격으로 가리지 않아요
        // (first_hit_vote_test.dart).
        c.setLatency(0);
        await c.setMic(true);
        run(c, audio, 19.4);
        return c;
      }

      final c = await play(pattern());
      expect(c.timingShift.abs(), lessThan(0.03));
      expect(c.summary!.lateStarts, 0);

      // 그래서 12번 칸을 0.375초 늦게 바꾸면 "늦게 바꿈"으로 잡혀요.
      final late = await play(pattern(lateAt: 12));
      expect(late.timingShift.abs(), lessThan(0.03));
      expect(late.results[12]!.lateStart, isTrue);
      expect(late.summary!.lateStarts, 1);
    });

    test('코드가 바뀐 칸의 첫 타격만, 그 칸의 첫 박 가까이에서 친 것만 적어 둔다', () async {
      // 코드가 두 칸마다 바뀌어요 (C C G G Am Am F F …): 바뀌는 곳은 7번.
      Future<PracticeController> play(
        double delay, {
        double reported = 0,
      }) async {
        const names = ['C', 'C', 'G', 'G', 'Am', 'Am', 'F', 'F'];
        final signal = Float32List((sampleRate * 19.5).round());
        for (var s = 0; s < 16; s++) {
          for (var k = 0; k < 4; k++) {
            final at = 2.0 + s + k * 0.25 + delay;
            addStrum(signal, names[s % 8], at: at, gain: 0.25, until: at + 0.2);
          }
        }
        final audio = LatencyAudio()
          ..signal = signal
          ..reported = reported;
        final c = PracticeController(
          audio: audio,
          steps: stepsOf(
            [for (var s = 0; s < 16; s++) '[${names[s % 8]}]'].join(' '),
          ),
          bpm: 120,
          beatsPerChord: 2,
          judgeMode: JudgeMode.rules,
        );
        await c.setMic(true);
        run(c, audio, 19.4);
        return c;
      }

      // 제때, 조금 일찍(첫 박 바로 앞에서), 그리고 소리가 0.3초 늦게 들어오는 기기
      // (앞 칸의 끝 스트로크가 칸이 넘어간 뒤에 들어와요).
      for (final (delay, reported) in [(0.0, 0.0), (-0.02, 0.0), (0.3, 0.3)]) {
        final c = await play(delay, reported: reported);
        final why = '$delay초, 알려 준 지연 $reported초: ${c.recentStarts}';
        expect(c.recentStarts, hasLength(7), reason: why);
        for (final at in c.recentStarts) {
          expect(at, closeTo(delay - reported, 0.04), reason: why);
        }
      }
    });

    test('박자 보정이나 빠르기를 바꾸면 적어 둔 첫 타격도 버린다', () async {
      final (c, audio) = await make(16, 0.0, perBeat: 2);
      run(c, audio, 10);
      expect(c.recentStarts, isNotEmpty);
      c.setBpm(100);
      expect(c.recentStarts, isEmpty);

      final (c2, audio2) = await make(16, 0.0, perBeat: 2);
      run(c2, audio2, 10);
      expect(c2.recentStarts, isNotEmpty);
      c2.setLatency(0.05);
      expect(c2.recentStarts, isEmpty);
    });

    test('16분음표로 치는 동안 조금씩 달라지는 값을 따라 반 칸씩 옮겨 가지 않는다', () async {
      // 120 BPM (눈금 0.25초, 반 칸 0.125초). 먼저 8분음표로 제때 쳐서 밀림 0을 찾고,
      // 그 뒤로는 16분음표로 치면서 전체가 +0.04초, -0.05초, -0.015초, +0.025초로 달라져요.
      // 방금 읽은 값에 이어 붙이면 0.04 → 0.075 → 0.11 → 0.15초로 한 칸 가까이 옮겨 가요.
      // (코드가 안 바뀌는 곡이라, 코드가 바뀐 칸의 첫 타격으로 가릴 수도 없어요.)
      final signal = Float32List((sampleRate * 40.0).round());
      for (var s = 0; s < 36; s++) {
        final offset = s < 8
            ? 0.0
            : const [0.04, -0.05, -0.015, 0.025][(s - 8) ~/ 7];
        final perBeat = s < 8 ? 2 : 4;
        for (var k = 0; k < 2 * perBeat; k++) {
          final at = 2.0 + s + k * 0.5 / perBeat + offset;
          addStrum(signal, 'C', at: at, gain: 0.25, until: at + 0.09);
        }
      }
      final audio = LatencyAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf([for (var s = 0; s < 36; s++) '[C]'].join(' ')),
        bpm: 120,
        beatsPerChord: 2,
        judgeMode: JudgeMode.rules,
      );
      await c.setMic(true);
      final seen = <double>[];
      c.start();
      var beat = 0;
      for (var t = 0.0; t < 39.4 && c.running; t += 0.015) {
        while (beat * 0.5 <= t) {
          audio.onBeat?.call(beat, beat * 0.5);
          beat++;
        }
        audio.now = t;
        c.listenNow();
        if (seen.isEmpty || (seen.last - c.timingShift).abs() > 0.02) {
          seen.add(c.timingShift);
        }
      }
      expect(c.recentStarts, isEmpty);
      expect(c.timingShift, closeTo(0.025, 0.03), reason: '$seen');
      for (final shift in seen) {
        expect(shift.abs(), lessThan(0.09), reason: '$seen');
      }
    });

    test('정말 늦게 바꾼 칸은 밀린 만큼 빼고 봐도 "늦게 바꿈"으로 남는다', () async {
      final audio = LatencyAudio();
      final signal = strums(16, 0.17);
      // 3번 칸(5.0초~)의 소리를 지우고, 첫 박을 0.3초 늦게 쳐요.
      for (
        var i = (5.1 * sampleRate).round();
        i < (6.1 * sampleRate).round();
        i++
      ) {
        signal[i] = 0;
      }
      addStrum(signal, 'F', at: 5.0 + 0.3 + 0.17, gain: 0.25, until: 5.65);
      addStrum(signal, 'F', at: 5.5 + 0.17, gain: 0.25, until: 6.15);
      audio.signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf(sheet(16)),
        bpm: 120,
        beatsPerChord: 2,
        judgeMode: JudgeMode.rules,
      );
      await c.setMic(true);
      run(c, audio, 19.4);
      expect(c.results[3]!.lateStart, isTrue);
      expect(c.summary!.lateStarts, 1);
    });

    test('화면에 바로 보여 주는 판정도 밀린 만큼 맞춰서 보여 준다', () async {
      final (c, audio) = await make(8, 0.14, perBeat: 2);
      c.start();
      var beat = 0;
      TimingJudgement? last;
      for (var t = 0.0; t < 9.4 && c.running; t += 0.015) {
        while (beat * 0.5 <= t) {
          audio.onBeat?.call(beat, beat * 0.5);
          beat++;
        }
        audio.now = t;
        c.listenNow();
        if (t > 8 && c.lastTiming != null) last = c.lastTiming;
      }
      expect(last, isNotNull);
      expect(last!.verdict, TimingVerdict.onTime);
      expect(last.offset.abs(), lessThan(0.03));
    });

    test('박자 보정을 바꾸면 찾아 둔 값을 버린다', () async {
      final (c, audio) = await make(8, 0.14, perBeat: 2);
      run(c, audio, 11.4);
      expect(c.timingShift, closeTo(0.14, 0.02));
      c.setLatency(0.14);
      expect(c.timingShift, 0);
    });

    test('기기가 알려 주는 스피커 지연이 달라지면 찾아 둔 값을 버린다', () async {
      final (c, audio) = await make(8, 0.14, perBeat: 2);
      run(c, audio, 11.4);
      expect(c.timingShift, closeTo(0.14, 0.02));
      // 같은 지연으로 다시 시작하면 그대로 써요.
      c.start();
      expect(c.timingShift, closeTo(0.14, 0.02));
      c.stop();
      audio.reported = 0.14;
      c.start();
      expect(c.latency, 0.14);
      expect(c.timingShift, 0);
    });

    test('빠르기를 올려도 찾아 둔 값과 이어지게 읽는다 (눈금 한 칸 차이로 뒤집히지 않는다)', () async {
      // 80 BPM에서 0.15초 밀린 것을 찾고, 160 BPM으로 올려요. 160 BPM의 눈금(0.1875초)만
      // 보면 0.15초는 0.0375초 이른 것과 가를 수 없어요.
      final signal = Float32List((sampleRate * 40).round());
      final audio = LatencyAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf(sheet(8)),
        bpm: 80,
        beatsPerChord: 2,
        judgeMode: JudgeMode.rules,
      );
      await c.setMic(true);
      const names = ['C', 'G', 'Am', 'F'];
      // 80 BPM: 한 박 0.75초. 예비박 4박 뒤(3.0초)부터 8분음표로.
      for (var s = 0; s < 8; s++) {
        for (var k = 0; k < 4; k++) {
          final at = 3.0 + s * 1.5 + k * 0.375 + 0.15;
          addStrum(signal, names[s % 4], at: at, gain: 0.25, until: at + 0.36);
        }
      }
      c.start();
      var beat = 0;
      for (var t = 0.0; t < 15.4 && c.running; t += 0.015) {
        while (beat * 0.75 <= t) {
          audio.onBeat?.call(beat, beat * 0.75);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }
      expect(c.running, isFalse);
      expect(c.timingShift, closeTo(0.15, 0.02));

      // 160 BPM: 한 박 0.375초. 20초부터 다시 시작해요.
      c.setBpm(160);
      for (var s = 0; s < 8; s++) {
        for (var k = 0; k < 4; k++) {
          final at = 20 + 1.5 + s * 0.75 + k * 0.1875 + 0.15;
          addStrum(signal, names[s % 4], at: at, gain: 0.25, until: at + 0.17);
        }
      }
      c.start();
      beat = 0;
      for (var t = 20.0; t < 28.4 && c.running; t += 0.015) {
        while (20 + beat * 0.375 <= t) {
          audio.onBeat?.call(beat, 20 + beat * 0.375);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }
      expect(c.running, isFalse);
      expect(c.timingShift, closeTo(0.15, 0.03));
      expect(c.summary!.meanOffsetMs, closeTo(150, 30));
    });

    /// [from]초부터 한 박이 [interval]초인 박을 넣으면서 [until]초까지 돌려요.
    void drive(
      PracticeController c,
      FakeAudio audio,
      double interval,
      double until, {
      double from = 0,
    }) {
      c.start();
      var beat = 0;
      for (var t = from; t < until && c.running; t += 0.015) {
        while (from + beat * interval <= t) {
          audio.onBeat?.call(beat, from + beat * interval);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }
    }

    test('당김음으로 치는 동안 잘못 읽힌 값은, 똑바로 치면 바로 고쳐진다', () async {
      // 100 BPM (한 박 0.6초, 16분음표 0.15초), 코드마다 2박. 처음 10코드는 박마다
      // "박, 이, 아"(셋 중 둘이 8분음표 눈금 사이)로, 그 뒤 18코드는 8분음표로 쳐요.
      const names = ['C', 'G', 'Am', 'F'];
      final signal = Float32List((sampleRate * 40).round());
      for (var s = 0; s < 28; s++) {
        for (var b = 0; b < 2; b++) {
          final beat = 2.4 + s * 1.2 + b * 0.6;
          for (final at in s < 10 ? [0.0, 0.15, 0.45] : [0.0, 0.3]) {
            addStrum(
              signal,
              names[s % 4],
              at: beat + at,
              gain: 0.25,
              until: beat + at + 0.14,
            );
          }
        }
      }
      final audio = LatencyAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf(sheet(28)),
        bpm: 100,
        beatsPerChord: 2,
        judgeMode: JudgeMode.rules,
      );
      await c.setMic(true);
      drive(c, audio, 0.6, 2.4 + 28 * 1.2 + 0.5);
      expect(c.running, isFalse);
      expect(c.timingShift.abs(), lessThan(0.06));
      // 당김음으로 친 것이 "요즘 친 48번"에서 다 빠진 뒤의 칸들은 (8분음표로 12코드 뒤)
      // "늦게 바꿈"도, 반 박 이르게 바꾼 것으로도 적히지 않아요.
      for (var i = 24; i < 28; i++) {
        expect(c.results[i]!.lateStart, isFalse, reason: '$i번 칸');
        expect(c.results[i]!.startBeats!.abs(), lessThan(0.2), reason: '$i번 칸');
      }
    });

    test('아무 때나 치다가 잘못 잡힌 값도, 박에 맞춰 치면 고쳐진다', () async {
      for (var seed = 0; seed < 6; seed++) {
        final random = math.Random(seed);
        final signal = Float32List((sampleRate * 46).round());
        var at = 2.0;
        while (at < 21.8) {
          addStrum(signal, 'C', at: at, gain: 0.25, until: at + 0.2);
          at += 0.22 + random.nextDouble() * 0.25;
        }
        for (at = 22.0; at < 41.9; at += 0.25) {
          addStrum(signal, 'C', at: at, gain: 0.25, until: at + 0.24);
        }
        final audio = LatencyAudio()..signal = signal;
        final c = PracticeController(
          audio: audio,
          steps: stepsOf(sheet(20)),
          bpm: 120,
          beatsPerChord: 4,
          judgeMode: JudgeMode.rules,
        );
        await c.setMic(true);
        run(c, audio, 41.9);
        expect(c.timingShift.abs(), lessThan(0.06), reason: '$seed');
      }
    });

    test('빠르기를 바꾼 뒤에도, 앞서 느린 빠르기에서 늦게 바꾼 칸은 "늦게 바꿈"으로 남는다', () async {
      // 60 BPM(한 박 1초, 코드마다 2박)으로 세 칸을 치고 멈춘 뒤 120 BPM으로 이어 쳐요.
      // 소리는 0.17초 늦게 들어와요. 1번 칸은 첫 박을 0.3초 늦게 쳤어요 (기준은 0.25초).
      const names = ['C', 'G', 'Am', 'F'];
      const delay = 0.17;
      final signal = Float32List((sampleRate * 32).round());
      for (var s = 0; s < 3; s++) {
        for (var k = 0; k < 4; k++) {
          var at = 4.0 + s * 2 + k * 0.5;
          if (s == 1 && k == 0) at += 0.3;
          addStrum(
            signal,
            names[s],
            at: at + delay,
            gain: 0.25,
            until: 4.0 + s * 2 + (k + 1) * 0.5 + delay - 0.01,
          );
        }
      }
      final audio = LatencyAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf(sheet(16)),
        bpm: 60,
        beatsPerChord: 2,
        judgeMode: JudgeMode.rules,
      );
      await c.setMic(true);
      drive(c, audio, 1.0, 9.9);
      expect(c.results[1]!.lateStart, isTrue);
      c.stop();
      final resumeAt = c.step;

      c.setBpm(120);
      // 12초부터 다시: 예비박 4박(2초) 뒤 14초부터 남은 칸을 8분음표로.
      for (var s = resumeAt; s < 16; s++) {
        for (var k = 0; k < 4; k++) {
          final at = 14.0 + (s - resumeAt) + k * 0.25 + delay;
          addStrum(signal, names[s % 4], at: at, gain: 0.25, until: at + 0.24);
        }
      }
      drive(c, audio, 0.5, 14.0 + (16 - resumeAt) + 0.5, from: 12);
      expect(c.running, isFalse);
      expect(c.timingShift, closeTo(delay, 0.03));
      // 밀린 만큼(0.17초)을 빼도 0.3초 늦은 것은 늦은 거예요. (120 BPM의 박 길이로
      // 다시 셈하면 0.06초 늦은 것이 돼서 지워져요.)
      expect(c.results[1]!.lateStart, isTrue);
      expect(c.results[1]!.startBeats, closeTo(0.47, 0.06));
    });

    test('아무 때나 치는 소리에는 밀린 정도를 거의 잡지 않는다', () async {
      // 칠 때마다 다시 보는 기준이 느슨하면 100번쯤 칠 때 넷 중 셋이 걸려요.
      var latched = 0;
      for (var seed = 0; seed < 12; seed++) {
        final random = math.Random(seed);
        final signal = Float32List((sampleRate * 36).round());
        var at = 2.0;
        var n = 0;
        while (at < 33) {
          addStrum(signal, 'C', at: at, gain: 0.25, until: at + 0.2);
          at += 0.22 + random.nextDouble() * 0.25;
          n++;
        }
        expect(n, greaterThan(80));
        final audio = LatencyAudio()..signal = signal;
        final c = PracticeController(
          audio: audio,
          steps: stepsOf(sheet(16)),
          bpm: 120,
          beatsPerChord: 4,
          judgeMode: JudgeMode.rules,
        );
        await c.setMic(true);
        run(c, audio, 33.9);
        if (c.timingShift != 0) latched++;
      }
      expect(latched, lessThanOrEqualTo(2));
    });
  });
}
