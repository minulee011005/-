// 기타 조율이 전체적으로 틀어져 있어도 맞게 친 코드를 맞다고 하는지 확인해요.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/chord/chord_shapes.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/dsp/note_spectrum.dart';
import 'package:korean_chord_app/practice/practice_coach_sheet.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';

import 'practice_test.dart' show FakeAudio, openMidi, sampleRate, stepsOf;

/// 운지 사전의 운지대로 친 소리. [cents]만큼 기타 전체의 조율이 높아요.
void addStrum(
  Float32List out,
  String chord, {
  required double at,
  required double cents,
  double gain = 0.2,
  double? until,
}) {
  final frets = ChordShapes.lookup(chord)!.frets;
  final start = (at * sampleRate).round();
  final stop = until == null ? out.length : (until * sampleRate).round();
  final fade = (0.03 * sampleRate).round();
  final end = math.min(out.length, stop + fade);
  for (var s = 0; s < 6; s++) {
    if (frets[s] < 0) continue;
    final midi = openMidi[s] + frets[s] + cents / 100;
    final hz = 440 * math.pow(2, (midi - 69) / 12).toDouble();
    for (var h = 1; h <= 6; h++) {
      final w = 2 * math.pi * hz * h / sampleRate;
      for (var i = math.max(0, start); i < end; i++) {
        final t = (i - start) / sampleRate;
        final damp = i < stop ? 1.0 : 1 - (i - stop) / fade;
        final env = damp * math.exp(-2.2 * t) * (1 - math.exp(-t * 900));
        out[i] += gain / h * env * math.sin(w * (i - start) + s);
      }
    }
  }
}

/// [seconds]초 동안 C 코드를 0.5초마다 친 소리.
Float32List strumming(double cents, {double seconds = 4}) {
  final out = Float32List((sampleRate * seconds).round());
  for (var t = 0.0; t < seconds - 0.1; t += 0.5) {
    addStrum(out, 'C', at: t, cents: cents, until: t + 0.5);
  }
  return out;
}

/// [signal]을 0.09초마다 한 조각씩 들려줘요 (연습 화면이 듣는 간격).
Tuning listen(Float32List signal, {double until = double.infinity}) {
  final tuning = Tuning();
  const n = NoteSpectrum.windowSize;
  for (var end = n; end <= signal.length; end += 3969) {
    if (end / sampleRate > until) break;
    NoteSpectrum.analyze(
      Float32List.sublistView(signal, end - n, end),
      sampleRate,
      tuning: tuning,
    );
  }
  return tuning;
}

void main() {
  group('조율 어림', () {
    test('맞게 조율한 기타는 0에 가깝다', () {
      expect(listen(strumming(0)).cents.abs(), lessThanOrEqualTo(5));
    });

    for (final cents in [-40.0, -25.0, 15.0, 30.0, 45.0]) {
      test('$cents센트 틀어진 기타를 5센트 안쪽으로 어림한다', () {
        expect(listen(strumming(cents)).cents, closeTo(cents, 5));
      });
    }

    test('조금만 들었을 때는 아직 어림하지 않는다 (0)', () {
      // 창 하나(0.37초)가 찬 뒤로 조각 몇 개만 들었어요.
      expect(listen(strumming(30), until: 0.8).offset, 0);
    });

    test('잡음만 들리면 어림하지 않는다 (0)', () {
      final random = math.Random(3);
      final noise = Float32List((sampleRate * 4).round());
      for (var i = 0; i < noise.length; i++) {
        noise[i] = 0.2 * (random.nextDouble() * 2 - 1);
      }
      expect(listen(noise).offset, 0);
    });

    test('기타를 멈춘 사이에 방 안 소음이 이어져도 어림한 값을 버리지 않는다', () {
      final guitar = strumming(30);
      final all = Float32List(guitar.length + (sampleRate * 10).round());
      all.setAll(0, guitar);
      final random = math.Random(1);
      for (var i = guitar.length; i < all.length; i++) {
        all[i] = 0.03 * (random.nextDouble() * 2 - 1);
      }
      expect(listen(all).cents, closeTo(30, 5));
    });

    test('소음은 길게 이어져도, 크기가 달라도 어림하지 않는다 (0)', () {
      for (final amp in [0.03, 0.2]) {
        for (var seed = 0; seed < 5; seed++) {
          final random = math.Random(seed);
          final noise = Float32List((sampleRate * 12).round());
          for (var i = 0; i < noise.length; i++) {
            noise[i] = amp * (random.nextDouble() * 2 - 1);
          }
          expect(listen(noise).offset, 0, reason: '크기 $amp, 씨앗 $seed');
        }
      }
    });

    test('어림한 만큼 되돌리면 맞게 조율한 기타와 같은 음들이 나온다', () {
      final tuning = listen(strumming(45));
      const n = NoteSpectrum.windowSize;
      Float64List notesOf(double cents, Tuning? tuning) {
        final signal = strumming(cents, seconds: 1);
        return NoteSpectrum.analyze(
          Float32List.sublistView(signal, 0, n),
          sampleRate,
          tuning: tuning,
        )!.notes;
      }

      final inTune = notesOf(0, null);
      final raw = notesOf(45, null);
      final fixed = notesOf(45, tuning);
      double distance(Float64List a, Float64List b) {
        var sum = 0.0;
        for (var i = 0; i < a.length; i++) {
          sum += (a[i] - b[i]).abs();
        }
        return sum;
      }

      expect(distance(fixed, inTune), lessThan(0.1));
      expect(distance(raw, inTune), greaterThan(0.5)); // 안 되돌리면 많이 달라요
    });
  });

  test('조율이 15센트 넘게 틀어졌을 때만 알려 준다', () {
    expect(tuningHint(0), isNull);
    expect(tuningHint(-14), isNull);
    expect(tuningHint(30), contains('30센트쯤 높아요'));
    expect(tuningHint(-22), contains('22센트쯤 낮아요'));
  });

  group('연습 화면에서', () {
    const chords = ['C', 'G', 'Am', 'F'];
    const lap = 12.0; // 한 번 연습하는 데 쓰는 시간 (초)

    /// [C] [G] [Am] [F]를 한 마디씩, 모든 박에 맞는 코드를 치는 연습을 [times]번 해요.
    /// → 연습마다의 판정들.
    Future<(PracticeController, List<List<ChordVerdict?>>)> practise(
      JudgeMode mode,
      double cents, {
      int times = 1,
    }) async {
      final signal = Float32List((sampleRate * lap * times).round());
      for (var k = 0; k < times; k++) {
        for (var b = 4; b < 20; b++) {
          addStrum(
            signal,
            chords[(b - 4) ~/ 4],
            at: k * lap + b * 0.5,
            cents: cents,
            until: k * lap + (b + 1) * 0.5,
          );
        }
      }
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [G] [Am] [F]'),
        bpm: 120,
        judgeMode: mode,
      );
      await c.setMic(true);
      final verdicts = <List<ChordVerdict?>>[];
      for (var k = 0; k < times; k++) {
        c.start();
        var beat = 0;
        for (var t = 0.0; t < lap - 0.5 && c.running; t += 0.015) {
          while (beat * 0.5 <= t) {
            audio.onBeat?.call(beat, k * lap + beat * 0.5);
            beat++;
          }
          audio.now = k * lap + t;
          c.listenNow();
        }
        expect(c.running, isFalse);
        verdicts.add([for (final r in c.results.values) r.chord?.verdict]);
      }
      return (c, verdicts);
    }

    final allGood = List.filled(4, ChordVerdict.good);

    for (final mode in JudgeMode.values) {
      test('${mode.name}: 조율이 45센트 높은 기타로 맞게 치면 "맞음" (합성음)', () async {
        final (c, verdicts) = await practise(mode, 45, times: 2);
        expect(c.tuning.cents, closeTo(45, 6));
        // 처음 1초쯤은 조율을 아직 몰라서 첫 코드는 "비슷"까지 나올 수 있어요.
        expect(verdicts[0][0], isNot(ChordVerdict.wrong));
        expect(verdicts[0].sublist(1), allGood.sublist(1));
        // 어림한 조율은 연습 화면을 여는 동안 이어져서, 다시 치면 첫 코드부터 맞아요.
        expect(verdicts[1], allGood);
      });

      test('${mode.name}: 맞게 조율한 기타는 전과 같다 (합성음)', () async {
        final (c, verdicts) = await practise(mode, 0);
        expect(verdicts[0], allGood);
        expect(c.tuning.cents.abs(), lessThanOrEqualTo(5));
      });
    }
  });
}
