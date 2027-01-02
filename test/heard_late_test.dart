// 소리가 늦게 들어오는 기기에서 코드 판정이 무너지지 않는지 확인해요.
// 지연만큼 코드 소리를 모으는 구간을 통째로 늦추고, 칸의 끝소리는 칸이 넘어간 뒤에도
// 마저 듣고 판정해요. 지연은 기기가 알려 주거나(박자 보정), 친 박자에서 찾아낸 값이에요.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show addStrum, sampleRate, stepsOf;
import 'timing_shift_test.dart' show LatencyAudio, run, sheet, strums;

const names = ['C', 'G', 'Am', 'F'];

int count(PracticeController c, ChordVerdict verdict) =>
    c.results.values.where((r) => r.chord?.verdict == verdict).length;

/// 120 BPM, 코드마다 [beats]박. [reported]: 기기가 알려 주는 지연.
Future<(PracticeController, LatencyAudio)> make(
  Float32List signal, {
  required JudgeMode mode,
  double reported = 0,
  int chords = 16,
  int beats = 2,
}) async {
  final audio = LatencyAudio()
    ..signal = signal
    ..reported = reported;
  final c = PracticeController(
    audio: audio,
    steps: stepsOf(sheet(chords)),
    bpm: 120,
    beatsPerChord: beats,
    judgeMode: mode,
  );
  await c.setMic(true);
  return (c, audio);
}

/// 코드마다 1박(0.5초), 8분음표로.
Float32List shortChords(double delay) {
  final signal = Float32List((sampleRate * 19.5).round());
  for (var s = 0; s < 32; s++) {
    for (var k = 0; k < 2; k++) {
      final at = 2.0 + s * 0.5 + k * 0.25 + delay;
      addStrum(signal, names[s % 4], at: at, gain: 0.25, until: at + 0.24);
    }
  }
  return signal;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final mode in JudgeMode.values) {
    group('$mode', () {
      test('기기가 지연을 알려 주면 (박자 보정을 했으면) 지연이 없을 때와 똑같이 판정한다', () async {
        for (final delay in [0.15, 0.25]) {
          for (final perBeat in [1, 2]) {
            final (c, audio) = await make(
              strums(16, delay, perBeat: perBeat),
              mode: mode,
              reported: delay,
            );
            run(c, audio, 19.4);
            final why = '$delay초, 박마다 $perBeat번';
            expect(count(c, ChordVerdict.good), 16, reason: why);
            expect(c.summary!.lateStarts, 0, reason: why);
          }
        }
      });

      test('알려 주지 않는 지연도 친 박자에서 찾아낸 뒤로는 그만큼 늦춰서 듣는다', () async {
        for (final perBeat in [1, 2]) {
          final (c, audio) = await make(
            strums(16, 0.15, perBeat: perBeat),
            mode: mode,
          );
          run(c, audio, 19.4);
          // 찾아내기 전의 앞쪽 몇 칸은 앞 코드의 소리가 섞여요.
          expect(
            count(c, ChordVerdict.good),
            greaterThanOrEqualTo(13),
            reason: '박마다 $perBeat번',
          );
        }
      });

      test('1박짜리 짧은 코드도, 칸이 넘어간 뒤에 들어오는 끝소리까지 듣고 판정한다', () async {
        final (c, audio) = await make(
          shortChords(0.15),
          mode: mode,
          reported: 0.15,
          chords: 32,
          beats: 1,
        );
        run(c, audio, 19.4);
        // 끝소리를 버리면 0.05초밖에 못 들어서 거의 다 "판정 못 함"이 돼요.
        expect(count(c, ChordVerdict.good), greaterThanOrEqualTo(30));
      });

      test('끝소리를 듣는 중에 멈춰도 그 칸의 판정은 남는다', () async {
        final (c, audio) = await make(
          strums(16, 0.25),
          mode: mode,
          reported: 0.25,
        );
        // 3번 칸은 5.0초에 시작해요. 2번 칸의 끝소리를 듣는 중(5.1초)에 멈춰요.
        run(c, audio, 5.1);
        expect(c.step, 3);
        expect(c.results[2]?.chord, isNull);
        c.stop();
        expect(c.results[2]!.chord!.verdict, ChordVerdict.good);
        expect(c.summary!.judgedChords, 3);
      });

      test('구간의 마지막 칸은 기다리지 않고 바로 판정해서 바퀴 기록에 넣는다', () async {
        final (c, audio) = await make(
          strums(16, 0.25),
          mode: mode,
          reported: 0.25,
        );
        c.setLoop(0, 3);
        run(c, audio, 6.3);
        expect(c.passes, hasLength(1));
        expect(c.passes.single.summary.judgedChords, 4);
      });
    });
  }

  test('앞 코드를 박에 맞춰 치고 새 코드는 늦게 잡는 연주는 "맞음"으로 덮지 않는다', () async {
    // 지연이 없는 기기. 칸마다 첫 박에는 앞 코드를 치고, 0.4초 뒤에야 새 코드를 쳐요.
    final signal = Float32List((sampleRate * 19.5).round());
    for (var s = 0; s < 16; s++) {
      final start = 2.0 + s;
      if (s > 0) {
        addStrum(
          signal,
          names[(s - 1) % 4],
          at: start,
          gain: 0.25,
          until: start + 0.39,
        );
      }
      addStrum(
        signal,
        names[s % 4],
        at: start + (s > 0 ? 0.4 : 0),
        gain: 0.25,
        until: start + 0.49,
      );
      addStrum(
        signal,
        names[s % 4],
        at: start + 0.5,
        gain: 0.25,
        until: start + 0.99,
      );
    }
    final (c, audio) = await make(signal, mode: JudgeMode.model);
    run(c, audio, 19.4);
    expect(count(c, ChordVerdict.good), lessThanOrEqualTo(3));
  });
}
