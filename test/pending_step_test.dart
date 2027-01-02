// 네 번째 검토에서 나온 테스트: 끝소리를 듣는 중([_pendingStep])에 일어나는 일들. 판정이 사라지거나 두 번 세지지 않는지.
// ignore_for_file: avoid_print
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show addStrum, sampleRate, stepsOf;
import 'timing_shift_test.dart' show LatencyAudio, sheet, strums;

/// 박과 마이크를 [to]초까지 이어서 넣어 줘요 (120 BPM).
class Driver {
  Driver(this.c, this.audio, {this.interval = 0.5});
  final PracticeController c;
  final LatencyAudio audio;
  final double interval;
  var beat = 0;
  var t = 0.0;
  var origin = 0.0;

  void start() {
    origin = t;
    beat = 0;
    c.start();
  }

  void to(double until) {
    for (; t < until && c.running; t += 0.015) {
      while (origin + beat * interval <= t) {
        audio.onBeat?.call(beat, origin + beat * interval);
        beat++;
      }
      audio.now = t;
      if (c.micOn) c.listenNow();
    }
  }
}

Future<Driver> make(
  Float32List signal, {
  required JudgeMode mode,
  double reported = 0.25,
  String? chords,
  int beats = 2,
  double bpm = 120,
}) async {
  final audio = LatencyAudio()
    ..signal = signal
    ..reported = reported;
  final c = PracticeController(
    audio: audio,
    steps: stepsOf(chords ?? sheet(16)),
    bpm: bpm,
    beatsPerChord: beats,
    judgeMode: mode,
  );
  await c.setMic(true);
  return Driver(c, audio, interval: 60 / bpm);
}

String verdicts(Map<int, StepResult> results, int n) => [
  for (var i = 0; i < n; i++) results[i]?.chord?.verdict.name[0] ?? '-',
].join();

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final mode in JudgeMode.values) {
    group('$mode', () {
      // 3번 칸은 5.0초에 시작해요. 5.1초에는 2번 칸의 끝소리를 듣는 중이에요 (지연 0.25초).
      test('끝소리를 듣는 중에 칸을 옮겨도(nudge) 그 칸의 판정은 남는다', () async {
        for (final delta in [1, -1, 3]) {
          final d = await make(strums(16, 0.25), mode: mode);
          d.start();
          d.to(5.1);
          expect(d.c.step, 3);
          expect(d.c.results[2]?.chord, isNull);
          d.c.nudge(delta);
          expect(
            d.c.results[2]!.chord!.verdict,
            ChordVerdict.good,
            reason: 'nudge($delta)',
          );
          d.c.stop();
          expect(d.c.summary!.judgedChords, 3, reason: 'nudge($delta)');
          expect(d.c.passes.single.summary.judgedChords, 3);
        }
      });

      test('끝소리를 듣는 중에 마이크를 꺼도 그 칸의 판정은 남는다', () async {
        final d = await make(strums(16, 0.25), mode: mode);
        d.start();
        d.to(5.1);
        await d.c.setMic(false);
        d.to(6.2); // 마이크 없이 4번 칸으로
        expect(d.c.step, 4);
        expect(d.c.results[2]!.chord!.verdict, ChordVerdict.good);
        await d.c.setMic(true);
        d.to(9.2);
        d.c.stop();
        print('mic off/on ${mode.name}: ${verdicts(d.c.results, 8)}');
        // 0,1,2는 판정, 3은 마이크가 꺼진 채 지나감, 4는 중간부터 들음.
        expect(d.c.results[5]!.chord!.verdict, ChordVerdict.good);
        expect(d.c.results[6]!.chord!.verdict, ChordVerdict.good);
      });

      test('끝소리를 듣는 중에 판정 방식을 바꿔도 그 칸의 판정은 남는다', () async {
        final d = await make(strums(16, 0.25), mode: mode);
        d.start();
        d.to(5.1);
        d.c.setJudgeMode(
          mode == JudgeMode.model ? JudgeMode.rules : JudgeMode.model,
        );
        expect(d.c.results[2]!.chord!.verdict, ChordVerdict.good);
        d.to(8.2);
        d.c.stop();
        print('mode switch ${mode.name}: ${verdicts(d.c.results, 8)}');
        expect(d.c.results[4]!.chord!.verdict, ChordVerdict.good);
        expect(d.c.results[5]!.chord!.verdict, ChordVerdict.good);
      });

      test('끝소리를 듣는 중에 구간을 정해도 그때까지의 기록에 그 칸의 판정이 들어간다', () async {
        final d = await make(strums(16, 0.25), mode: mode);
        d.start();
        d.to(5.1);
        d.c.setLoop(4, 7);
        expect(d.c.running, isFalse);
        expect(d.c.newPasses, hasLength(1));
        expect(d.c.newPasses.single.summary.judgedChords, 3);
        expect(d.c.results, isEmpty);
      });

      test('끝소리를 듣는 중에 박자 보정·빠르기·따라가기 방식을 바꿔도 판정은 한 번씩 남는다', () async {
        for (final what in ['latency', 'bpm', 'follow']) {
          final d = await make(strums(16, 0.25), mode: mode);
          d.start();
          d.to(5.1);
          switch (what) {
            case 'latency':
              d.c.setLatency(0.0);
            case 'bpm':
              d.c.setBpm(121);
            case 'follow':
              d.c.setFollowBySound(true);
          }
          d.to(5.5);
          expect(
            d.c.results[2]!.chord!.verdict,
            ChordVerdict.good,
            reason: what,
          );
          d.c.stop();
          expect(d.c.summary!.judgedChords, 3, reason: what);
        }
      });

      test('구간을 여러 바퀴 돌아도 (지연 0.25초) 바퀴마다 네 칸이 한 번씩 판정된다', () async {
        // 0~3번 칸을 세 바퀴: 바퀴는 4초, 예비박은 4박(2초, 마디에 맞춰서) → 6초마다.
        const names = ['C', 'G', 'Am', 'F'];
        final signal = Float32List((sampleRate * 24).round());
        for (var lap = 0; lap < 3; lap++) {
          for (var s = 0; s < 4; s++) {
            for (var k = 0; k < 2; k++) {
              final at = 2.0 + lap * 6 + s + k * 0.5 + 0.25;
              addStrum(signal, names[s], at: at, gain: 0.25, until: at + 0.49);
            }
          }
        }
        final d = await make(signal, mode: mode);
        d.c.setLoop(0, 3);
        d.start();
        d.to(19.0);
        print(
          'laps ${mode.name}: ${[for (final p in d.c.passes) verdicts(p.results, 4)]}',
        );
        expect(d.c.passes, hasLength(3));
        for (final p in d.c.passes) {
          expect(p.summary.judgedChords, 4);
          expect(p.summary.goodChords, 4);
          expect(p.complete, isTrue);
        }
        // 바퀴 기록끼리 같은 StepResult를 나눠 쓰지 않아요.
        expect(
          identical(d.c.passes[0].results[0], d.c.passes[1].results[0]),
          isFalse,
        );
        d.c.stop();
        expect(d.c.passes, hasLength(3));
      });

      test('쉬는 칸 앞의 칸도 끝소리까지 듣고 판정한다', () async {
        final signal = Float32List((sampleRate * 8).round());
        for (var k = 0; k < 2; k++) {
          addStrum(signal, 'C', at: 2.25 + k * 0.5, gain: 0.25, until: 2.74 + k * 0.5);
          addStrum(signal, 'G', at: 4.25 + k * 0.5, gain: 0.25, until: 4.74 + k * 0.5);
        }
        final d = await make(signal, mode: mode, chords: '[C] [N.C.] [G]');
        d.start();
        d.to(6.0);
        expect(d.c.running, isFalse);
        expect(d.c.results[0]!.chord!.verdict, ChordVerdict.good);
        expect(d.c.results[1], isNull);
        expect(d.c.results[2]!.chord!.verdict, ChordVerdict.good);
        expect(d.c.summary!.judgedChords, 2);
      });

      test('아주 짧은 칸 (200 BPM, 1박 = 0.3초, 지연 0.3초): 칸마다 판정이 한 번씩 적힌다', () async {
        const names = ['C', 'G', 'Am', 'F'];
        final signal = Float32List((sampleRate * 10).round());
        for (var s = 0; s < 16; s++) {
          final at = 1.2 + s * 0.3 + 0.3;
          addStrum(signal, names[s % 4], at: at, gain: 0.25, until: at + 0.29);
        }
        final d = await make(
          signal,
          mode: mode,
          reported: 0.3,
          beats: 1,
          bpm: 200,
        );
        d.start();
        d.to(7.0);
        print('short ${mode.name}: ${verdicts(d.c.results, 16)}');
        expect(d.c.running, isFalse);
        for (var s = 0; s < 16; s++) {
          expect(d.c.results[s]?.chord, isNotNull, reason: '$s번 칸');
        }
      });
    });
  }
}
