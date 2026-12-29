import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/dsp/note_spectrum.dart';
import 'package:korean_chord_app/practice/model/note_model.dart';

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
  }
}
