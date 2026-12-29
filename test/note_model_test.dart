import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/dsp/note_spectrum.dart';
import 'package:korean_chord_app/practice/model/note_model.dart';
import 'package:korean_chord_app/practice/model/note_model_weights.dart';

/// ml/export.py 의 synth_chord 와 같은 식으로 만든 소리.
Float32List synthChord(List<int> midis, double sampleRate, double seconds) {
  final n = (sampleRate * seconds).toInt();
  final out = Float64List(n);
  for (var s = 0; s < midis.length; s++) {
    final hz = 440 * math.pow(2, (midis[s] - 69) / 12).toDouble();
    for (var h = 1; h <= 6; h++) {
      for (var i = 0; i < n; i++) {
        final t = i / sampleRate;
        final env = math.exp(-2.2 * t) * (1 - math.exp(-t * 900));
        out[i] += 0.08 / h * env * math.sin(2 * math.pi * hz * h * t + s);
      }
    }
  }
  return Float32List.fromList(out);
}

void main() {
  group('바로 앞 조각 고르기', () {
    Float64List spectrumOf(List<int> midis) =>
        NoteSpectrum.analyze(synthChord(midis, 44100, 0.5), 44100)!.notes;
    final c = spectrumOf([48, 52, 55, 60, 64]);
    final g = spectrumOf([43, 47, 50, 55, 59, 67]);
    final model = NoteModel.instance;

    test('첫 조각은 앞 조각 없이, 다음 조각은 한 간격 전 조각과 함께 넣는다', () {
      final listener = NoteListener();
      expect(listener.hear(c, 1.0), model.predict(c));
      expect(
        listener.hear(g, 1.0 + noteModelContextGap),
        model.predict(g, previous: c),
      );
      // 앞 조각을 같이 넣으면 결과가 달라져요 (정말로 쓰이고 있어요).
      expect(model.predict(g, previous: c), isNot(model.predict(g)));
    });

    test('조각을 촘촘히 받아도 한 간격쯤 전의 조각을 고른다', () {
      final listener = NoteListener();
      listener.hear(c, 1.000);
      // 0.015초 간격으로 들어오는 조각들 (한 줄씩 확인할 때)
      for (var t = 1.015; t < 1.08; t += 0.015) {
        listener.hear(g, t);
      }
      // 1.090초의 조각에는 0.09초 전(1.000초)의 조각이 가장 알맞아요.
      expect(listener.hear(g, 1.090), model.predict(g, previous: c));
    });

    test('한참 뒤에 들어온 조각이나 새로 시작한 뒤의 조각은 앞 조각 없이 넣는다', () {
      final listener = NoteListener();
      listener.hear(c, 1.0);
      expect(listener.hear(g, 3.0), model.predict(g));
      listener.hear(c, 3.09);
      listener.reset();
      expect(listener.hear(g, 3.18), model.predict(g));
    });

    test('모델 대신 쓸 계산을 주면 그것을 쓴다', () {
      final fixed = Float64List(NoteModel.size)..[0] = 0.7;
      expect(NoteListener((_) => fixed).hear(c, 0), same(fixed));
    });
  });

  // 학습(Python)과 앱(Dart)이 같은 계산을 하는지 확인해요.
  // 이 값들은 ml/export.py 가 모델을 내보낼 때 같이 만들어요.
  final fixture = jsonDecode(
    File('test/fixtures/note_model_fixture.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final sampleRate = (fixture['sampleRate'] as num).toDouble();
  final seconds = (fixture['seconds'] as num).toDouble();

  for (final c in fixture['cases'] as List) {
    final name = c['name'] as String;
    final midis = (c['midis'] as List).cast<int>();
    final audio = synthChord(midis, sampleRate, seconds);

    test('$name: 음별 세기가 학습 코드와 같다', () {
      final spectrum = NoteSpectrum.analyze(audio, sampleRate)!;
      final expected = (c['notes'] as List).cast<num>();
      expect(spectrum.notes.length, expected.length);
      for (var i = 0; i < expected.length; i++) {
        expect(spectrum.notes[i], closeTo(expected[i], 2e-4), reason: '칸 $i');
      }
      expect(spectrum.strength, closeTo(c['strength'] as num, 1e-4));
    });

    test('$name: 모델이 내는 확률이 학습 코드와 같다', () {
      final notes = Float64List.fromList([
        for (final v in c['notes'] as List) (v as num).toDouble(),
      ]);
      final probs = NoteModel.instance.predict(notes);
      final expected = (c['probs'] as List).cast<num>();
      expect(probs.length, NoteModel.size);
      for (var i = 0; i < expected.length; i++) {
        expect(probs[i], closeTo(expected[i], 1e-3), reason: '음 ${40 + i}');
      }
    });

    test('$name: 바로 앞 조각을 같이 넣었을 때도 학습 코드와 같다', () {
      List<double> list(String key) => [
        for (final v in c[key] as List) (v as num).toDouble(),
      ];
      final probs = NoteModel.instance.predict(
        Float64List.fromList(list('notes')),
        previous: Float64List.fromList(list('previousNotes')),
      );
      final expected = list('probsWithPrevious');
      for (var i = 0; i < expected.length; i++) {
        expect(probs[i], closeTo(expected[i], 1e-3), reason: '음 ${40 + i}');
      }
    });
  }
}
