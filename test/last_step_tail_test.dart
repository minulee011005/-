// 구간이나 곡의 마지막 칸도, 기기에서 늦게 들어오는 끝소리까지 듣고 나서 판정해요.
// 그 칸의 "듣는 구간"은 지연만큼 늦게 시작하므로, 바로 판정하면 짧은 칸은 들은 것이 없어요
// (네 번째 검토에서 찾은 것). 끝소리는 예비박 동안, 또는 곡이 끝난 바로 뒤에 들어와요.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show addStrum, sampleRate, stepsOf;
import 'timing_shift_test.dart' show LatencyAudio, run, sheet;

const names = ['C', 'G', 'Am', 'F'];

/// 120 BPM, 코드마다 1박(0.5초), 8분음표로. [laps]바퀴: 바퀴 사이에 예비박 2박(=4박 마디에
/// 맞춰서). 그냥 쭉 이어서 소리를 깔아 둬요 (예비박 동안 친 소리는 안 들으니까요).
Float32List oneBeatChords(double delay, {int chords = 4, double seconds = 12}) {
  final signal = Float32List((sampleRate * seconds).round());
  for (var s = 0; s < chords; s++) {
    for (var k = 0; k < 2; k++) {
      final at = 2.0 + s * 0.5 + k * 0.25 + delay;
      addStrum(signal, names[s % 4], at: at, gain: 0.25, until: at + 0.24);
    }
  }
  return signal;
}

Future<(PracticeController, LatencyAudio)> make(
  Float32List signal, {
  required JudgeMode mode,
  double reported = 0,
  int chords = 4,
  int beats = 1,
  double bpm = 120,
}) async {
  final audio = LatencyAudio()
    ..signal = signal
    ..reported = reported;
  final c = PracticeController(
    audio: audio,
    steps: stepsOf(sheet(chords)),
    bpm: bpm,
    beatsPerChord: beats,
    judgeMode: mode,
  );
  await c.setMic(true);
  return (c, audio);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final mode in JudgeMode.values) {
    group('$mode', () {
      test('지연이 없으면: 1박짜리 네 칸 구간의 한 바퀴는 네 칸 모두 판정된다 (기준)', () async {
        final (c, audio) = await make(oneBeatChords(0), mode: mode);
        c.setLoop(0, 3);
        run(c, audio, 4.3);
        expect(c.passes, hasLength(1));
        expect(c.passes.single.summary.judgedChords, 4);
      });

      test('지연을 알려 주는 기기에서도 구간의 마지막 칸(1박짜리)이 판정된다', () async {
        for (final delay in [0.15, 0.25]) {
          final (c, audio) = await make(
            oneBeatChords(delay),
            mode: mode,
            reported: delay,
          );
          c.setLoop(0, 3);
          run(c, audio, 4.3);
          expect(c.passes, hasLength(1), reason: '$delay');
          final pass = c.passes.single;
          expect(
            pass.results[3]!.chord!.verdict,
            ChordVerdict.good,
            reason: '지연 $delay초: 마지막 칸',
          );
          expect(pass.summary.judgedChords, 4, reason: '지연 $delay초');
          expect(pass.summary.unheardChords, 0, reason: '지연 $delay초');
        }
      });

      test('지연을 알려 주는 기기에서도 곡의 마지막 칸(1박짜리)이 판정된다', () async {
        for (final delay in [0.15, 0.25]) {
          final (c, audio) = await make(
            oneBeatChords(delay),
            mode: mode,
            reported: delay,
          );
          run(c, audio, 6);
          expect(c.running, isFalse);
          expect(
            c.results[3]!.chord!.verdict,
            ChordVerdict.good,
            reason: '지연 $delay초: 마지막 칸',
          );
          expect(c.summary!.judgedChords, 4, reason: '지연 $delay초');
        }
      });

      test('곡의 마지막 칸의 끝소리를 듣는 동안은 아직 끝난 것이 아니고, 메트로놈은 멈춘다', () async {
        final (c, audio) = await make(
          oneBeatChords(0.25),
          mode: mode,
          reported: 0.25,
        );
        // 마지막 칸은 3.5초에 시작해서 4.0초에 끝나요. 끝소리는 4.25초까지 들어와요.
        run(c, audio, 4.1);
        expect(c.running, isTrue);
        expect(audio.onBeat, isNull, reason: '메트로놈');
        expect(c.results[3]?.chord, isNull);
        expect(c.summary, isNull);
        // 그 사이에 멈추면 지금까지 들은 것으로 판정하고 끝나요 (기록은 한 번만).
        // 마지막 칸은 아직 0.05초밖에 못 들어서 "판정 못 함"이에요.
        c.stop();
        expect(c.running, isFalse);
        expect(c.results[3]!.chord!.verdict, ChordVerdict.unsure);
        expect(c.summary!.judgedChords, 3);
        expect(c.passes, hasLength(1));
        expect(c.passes.single.complete, isTrue);
        // 끝까지 친 것이니 다시 시작하면 처음부터예요.
        c.start();
        expect(c.step, 0);
        c.stop();
      });

      test('끝소리를 듣는 동안 마이크를 끄면 지금까지 들은 것으로 끝낸다', () async {
        final (c, audio) = await make(
          oneBeatChords(0.25),
          mode: mode,
          reported: 0.25,
        );
        run(c, audio, 4.1);
        expect(c.running, isTrue);
        await c.setMic(false);
        expect(c.running, isFalse);
        expect(c.summary!.judgedChords, 3);
        expect(c.passes, hasLength(1));
      });

      test('구간의 끝소리를 듣는 동안(예비박) 멈춰도 그 바퀴가 한 번 기록된다', () async {
        final (c, audio) = await make(
          oneBeatChords(0.25),
          mode: mode,
          reported: 0.25,
        );
        c.setLoop(0, 3);
        // 구간은 4.0초에 끝나요. 끝소리를 듣는 중(4.1초)에는 아직 기록 전이에요.
        run(c, audio, 4.1);
        expect(c.passes, isEmpty);
        expect(c.results[3]?.chord, isNull);
        c.stop();
        expect(c.passes, hasLength(1));
        expect(c.passes.single.summary.judgedChords, 3);
        expect(c.passes.single.summary.unheardChords, 1);
        expect(c.summary!.judgedChords, 3);
        expect(c.results, isEmpty);
      });

      test('여러 바퀴를 돌아도 바퀴마다 네 칸이 한 번씩만 판정된다', () async {
        // 바퀴: 2.0~4.0초, 예비박 4박(마디의 첫 박에 맞춰요) 뒤 6.0~8.0초, 10.0~12.0초.
        final signal = Float32List((sampleRate * 14).round());
        for (var lap = 0; lap < 3; lap++) {
          for (var s = 0; s < 4; s++) {
            for (var k = 0; k < 2; k++) {
              final at = 2.0 + lap * 4 + s * 0.5 + k * 0.25 + 0.25;
              addStrum(signal, names[s], at: at, gain: 0.25, until: at + 0.24);
            }
          }
        }
        final (c, audio) = await make(signal, mode: mode, reported: 0.25);
        c.setLoop(0, 3);
        run(c, audio, 12.6);
        expect(c.passes, hasLength(3));
        for (final pass in c.passes) {
          expect(pass.summary.judgedChords, 4);
          expect(pass.summary.goodChords, 4);
        }
      });
    });
  }
}
