// 네 번째 검토에서 나온 테스트: 지금 코드에서는 통과하고, 살아남은 변이(mutation)를 잡는 테스트들.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/practice/timing_judge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'late_change_test.dart' show Build, phases, play;
import 'practice_test.dart' show addStrum, sampleRate, stepsOf;
import 'timing_shift_test.dart' show LatencyAudio, run, sheet;

const names = ['C', 'G', 'Am', 'F'];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('소리로 따라갈 때는 (기기가 지연을 알려 줘도) 끝소리를 기다리지 않는다', () async {
    // C, G, Am, F를 1.5초씩 (악보의 박보다 느리게). 소리가 들린 때가 곧 칸의 시작이에요.
    final signal = Float32List((sampleRate * 12).round());
    for (var s = 0; s < 4; s++) {
      for (var k = 0; k < 3; k++) {
        final at = 2.0 + s * 1.5 + k * 0.5;
        addStrum(
          signal,
          names[s],
          at: at,
          gain: 0.25,
          until: 2.0 + (s + 1) * 1.5 - 0.02,
        );
      }
    }
    final audio = LatencyAudio()
      ..signal = signal
      ..reported = 0.25;
    final c = PracticeController(
      audio: audio,
      steps: stepsOf('[C] [G] [Am] [F]'),
      bpm: 120,
      beatsPerChord: 2,
    )..setFollowBySound(true);
    await c.setMic(true);
    c.start();
    var beat = 0;
    final pendingSeen = <int>[];
    for (var t = 0.0; t < 7.9 && c.running; t += 0.015) {
      while (beat * 0.5 <= t) {
        audio.onBeat?.call(beat, beat * 0.5);
        beat++;
      }
      audio.now = t;
      final before = c.step;
      c.listenNow();
      // 소리로 넘어간 바로 그때, 앞 칸은 이미 판정돼 있어야 해요.
      if (c.step != before && c.results[before]?.chord == null) {
        pendingSeen.add(before);
      }
    }
    expect(c.step, 3);
    expect(pendingSeen, isEmpty);
    for (var s = 0; s < 3; s++) {
      expect(c.results[s]!.chord!.verdict, ChordVerdict.good, reason: '$s번 칸');
    }
  });

  test('지연이 큰 기기에서, 첫 박보다 조금 일찍(0.1박) 친 것은 그 칸의 첫 타격이다', () async {
    Build early(double by) => (s, p) {
      addStrum(s, 'C', at: p + 2.0, gain: 0.3, until: p + 2.45);
      addStrum(s, 'C', at: p + 2.5, gain: 0.3, until: p + 2.85);
      addStrum(s, 'G', at: p + 3.0 - by, gain: 0.3, until: p + 3.45);
      addStrum(s, 'G', at: p + 3.5, gain: 0.3, until: p + 3.95);
    };
    for (final phase in phases) {
      final c = await play(early(0.05), phase: phase, delay: 0.3);
      expect(c.results[1]!.lateStart, isFalse, reason: '$phase');
      expect(c.results[1]!.startBeats, closeTo(-0.08, 0.05), reason: '$phase');
    }
    // 8분의 1박 넘게 앞서 친 것(0.18박)은 앞 칸에서 친 것으로 봐요. 그래도 새 코드가
    // 제때 들렸으니 "늦게 바꿈"은 아니에요.
    for (final phase in phases) {
      final c = await play(early(0.09), phase: phase, delay: 0.3);
      expect(c.results[1]!.lateStart, isFalse, reason: '$phase');
      expect(c.results[1]!.startBeats, greaterThan(0.5), reason: '$phase');
    }
  });

  test('지연을 알려 주는 기기: 코드 바꾸기 직전의 16분음표는 "코드가 바뀐 칸의 첫 타격"으로 적지 않는다', () async {
    const pattern = [0.0, 0.25, 0.5, 0.625, 0.75, 0.875];
    for (final delay in [0.0, 0.15]) {
      final signal = Float32List((sampleRate * 19.5).round());
      for (var s = 0; s < 16; s++) {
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
      final audio = LatencyAudio()
        ..signal = signal
        ..reported = delay;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf(sheet(16)),
        bpm: 120,
        beatsPerChord: 2,
        judgeMode: JudgeMode.rules,
      );
      await c.setMic(true);
      run(c, audio, 19.4);
      expect(c.recentStarts, hasLength(12));
      for (final at in c.recentStarts) {
        // (첫 박의 타격이 안 잡힌 칸은 그다음 8분음표가 적혀요: 눈금 한 칸 뒤라 같은 자리예요.)
        expect(
          TimingJudge.wrap(at, 0.25),
          closeTo(0.02, 0.04),
          reason: '지연 $delay초: ${c.recentStarts}',
        );
      }
    }
  });

  test(
    '앞 코드를 0.3초 동안 더 치고 나서야 새 코드로 바꾸는 연주를 "맞음"으로 덮지 않는다 (끝소리를 듣고 판정하는 칸에서도)',
    () async {
      // heard_late_test.dart 의 마지막 테스트는 0.4초 동안 더 쳐요: 그때는 앞 코드의 음이 세 조각
      // 넘게 들려서 "앞 칸 코드의 음은 한 조각만 들려도 센다"(carried)가 없어도 잡혀요.
      for (final delay in [0.0, 0.25]) {
        final signal = Float32List((sampleRate * 19.5).round());
        for (var s = 0; s < 16; s++) {
          final start = 2.0 + s + delay;
          if (s > 0) {
            addStrum(
              signal,
              names[(s - 1) % 4],
              at: start,
              gain: 0.25,
              until: start + 0.29,
            );
          }
          addStrum(
            signal,
            names[s % 4],
            at: start + (s > 0 ? 0.3 : 0),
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
        final good = c.results.values
            .where((r) => r.chord?.verdict == ChordVerdict.good)
            .length;
        expect(good, lessThanOrEqualTo(3), reason: '지연 $delay초');
      }
    },
  );
}
