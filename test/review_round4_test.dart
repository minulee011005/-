// 네 번째 검토에서 나온 테스트: 그 밖에 찾은 것들 (하나씩 실패하는 테스트로).
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'late_change_test.dart' show Build, phases, play;
import 'practice_test.dart' show FakeAudio, addStrum, sampleRate, stepsOf;
import 'timing_shift_test.dart' show LatencyAudio, run, sheet;

const names = ['C', 'G', 'Am', 'F'];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('짧은 칸의 끝소리 구간에는 "코드가 바뀐 직후는 뺀다"(_settle)가 적용되지 않는다', () {
    /// 코드마다 1박. 박마다 한 번 쳐요. [delay]초 늦게 들어오고, 그만큼 기기가 알려 줘요.
    Future<PracticeController> oneBeat(
      double bpm,
      double delay,
      JudgeMode mode,
    ) async {
      final interval = 60 / bpm;
      final signal = Float32List((sampleRate * 14).round());
      for (var s = 0; s < 16; s++) {
        final at = 4 * interval + s * interval + delay;
        addStrum(
          signal,
          names[s % 4],
          at: at,
          gain: 0.25,
          until: at + interval - 0.01,
        );
      }
      final audio = LatencyAudio()
        ..signal = signal
        ..reported = delay;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf(sheet(16)),
        bpm: bpm,
        beatsPerChord: 1,
        judgeMode: mode,
      );
      await c.setMic(true);
      c.start();
      var beat = 0;
      for (var t = 0.0; t < 13 && c.running; t += 0.015) {
        while (beat * interval <= t) {
          audio.onBeat?.call(beat, beat * interval);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }
      return c;
    }

    String row(PracticeController c) => [
      for (var i = 0; i < 16; i++) c.results[i]?.chord?.verdict.name[0] ?? '-',
    ].join();

    for (final mode in JudgeMode.values) {
      test('$mode: 제대로 친 1박짜리 코드가, 지연이 큰 기기라고 "다름"·"비슷"이 되지 않는다', () async {
        for (final (bpm, delay) in [(120.0, 0.3), (150.0, 0.3), (170.0, 0.2)]) {
          final c = await oneBeat(bpm, delay, mode);
          final same = await oneBeat(bpm, 0, mode);
          final bad = c.results.values.where(
            (r) =>
                r.chord?.verdict == ChordVerdict.wrong ||
                r.chord?.verdict == ChordVerdict.close,
          );
          final badBefore = same.results.values.where(
            (r) =>
                r.chord?.verdict == ChordVerdict.wrong ||
                r.chord?.verdict == ChordVerdict.close,
          );
          expect(
            bad.length,
            lessThanOrEqualTo(badBefore.length),
            reason:
                '$bpm BPM, 지연 $delay초: ${row(c)} (지연 없는 기기: ${row(same)})',
          );
        }
      });
    }
  });

  group('첫 타격을 적어 둔 박 번호가 다음 연습까지 남는다', () {
    test('두 코드짜리 악보를 다시 시작하면 코드가 바뀐 칸의 첫 타격이 또 적힌다', () async {
      final signal = Float32List((sampleRate * 30).round());
      for (final base in [2.0, 12.0]) {
        for (var s = 0; s < 2; s++) {
          for (var k = 0; k < 4; k++) {
            final at = base + s + k * 0.25;
            addStrum(signal, names[s], at: at, gain: 0.25, until: at + 0.24);
          }
        }
      }
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [G]'),
        bpm: 120,
        beatsPerChord: 2,
        judgeMode: JudgeMode.rules,
      );
      await c.setMic(true);
      void drive(double from, double until) {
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

      drive(0, 4.5);
      expect(c.running, isFalse);
      expect(c.recentStarts, hasLength(1));
      drive(10, 14.5);
      expect(c.running, isFalse);
      expect(c.recentStarts, hasLength(2));
    });
  });

  group('"새 코드가 제때 들렸다"가 잡힌 첫 타격이 늦었던 것까지 덮는다', () {
    /// C가 계속 울리는 채로, G를 [late]초 늦게 쳐요 (late_change_test.dart 의 ringThenLate 와 같고
    /// 늦은 정도만 달라요). 120 BPM에서 "늦게 바꿈"의 기준은 0.125초.
    Build ringThenLate(double late, {double gain = 0.3}) => (s, p) {
      addStrum(s, 'C', at: p + 2.0, gain: 0.3, until: p + 3.0 + late);
      addStrum(s, 'C', at: p + 2.5, gain: 0.3, until: p + 3.0 + late);
      addStrum(s, 'G', at: p + 3.0 + late, gain: gain, until: p + 3.95);
      addStrum(s, 'G', at: p + 3.5, gain: gain, until: p + 3.95);
    };

    test('앞 코드가 울리는 채로 0.15초 늦게 쳤고 그 타격이 잡혔으면 "늦게 바꿈"', () async {
      for (final phase in phases) {
        final c = await play(ringThenLate(0.15), phase: phase);
        final r = c.results[1]!;
        // 첫 타격은 잡혔어요 (0.3박 = 0.15초 뒤). 기준(0.25박)을 넘었어요.
        expect(r.startBeats, closeTo(0.3, 0.03), reason: '$phase');
        expect(r.lateStart, isTrue, reason: '$phase');
      }
    });

    test('박과 소리 조각이 어떻게 맞물리느냐에 따라 결과가 달라지지 않는다', () async {
      for (final (late, gain, delay) in [
        (0.16, 0.38, 0.0),
        (0.18, 0.3, 0.0),
        (0.14, 0.3, 0.2),
        (0.15, 0.38, 0.2),
      ]) {
        final seen = <bool?>{};
        final row = <String>[];
        for (final phase in phases) {
          final c = await play(
            ringThenLate(late, gain: gain),
            phase: phase,
            delay: delay,
          );
          seen.add(c.results[1]!.lateStart);
          row.add(c.results[1]!.lateStart == true ? 'L' : '.');
        }
        expect(
          seen,
          hasLength(1),
          reason: '$late초 늦게, 세기 $gain, 지연 $delay초: ${row.join()}',
        );
      }
    });
  });

  group('(전부터 있던 규칙) 코드 바꾸기 직전의 16분음표가 다음 칸의 첫 타격이 된다', () {
    test('칸 끝에 16분음표를 하나 넣는 주법에서, 늦게 바꾼 칸이 "늦게 바꿈"으로 잡힌다', () async {
      // "1 & 2 (e) & a": 0, 0.25, 0.5, 0.625, 0.75, 0.875초. 12번 칸은 0.5초에야 쳐요.
      const pattern = [0.0, 0.25, 0.5, 0.625, 0.75, 0.875];
      for (final delay in [0.0, 0.3]) {
        final signal = Float32List((sampleRate * 19.5).round());
        for (var s = 0; s < 16; s++) {
          for (var k = 0; k < pattern.length; k++) {
            if (s == 12 && pattern[k] < 0.5) continue;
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
        final audio = LatencyAudio()
          ..signal = signal
          ..reported = delay;
        final c = PracticeController(
          audio: audio,
          steps: stepsOf(sheet(16)),
          bpm: 120,
          beatsPerChord: 2,
        );
        await c.setMic(true);
        run(c, audio, 19.4);
        final r = c.results[12]!;
        expect(
          r.lateStart,
          isTrue,
          reason: '지연 $delay초: startBeats=${r.startBeats}',
        );
      }
    });
  });
}
