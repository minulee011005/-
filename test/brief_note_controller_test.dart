// 연습 화면에서 "잠깐 스친 음"과 "앞 코드의 음"을 다르게 다루는지 확인해요
// (규칙 자체는 test/passing_note_test.dart, 여기서는 화면 코드가 그 규칙을 제대로 쓰는지).
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show FakeAudio, addStrum, sampleRate, stepsOf;

/// 120 BPM, 코드마다 4박(2초): C(2~4초) → G(4~6초) → Am(6~8초).
/// G를 치는 도중(5.0초)에 [stray] 코드의 소리가 [length]초 동안 끼어들어요.
Future<PracticeController> play(String stray, double length) async {
  final signal = Float32List((sampleRate * 12).round());
  for (final (chord, from) in [('C', 2.0), ('G', 4.0), ('Am', 6.0)]) {
    for (var t = from; t < from + 1.99; t += 0.5) {
      addStrum(signal, chord, at: t, gain: 0.25, until: from + 2);
    }
  }
  addStrum(signal, stray, at: 5.0, gain: 0.4, until: 5.0 + length);
  final audio = FakeAudio()..signal = signal;
  final c = PracticeController(
    audio: audio,
    steps: stepsOf('[C] [G] [Am]'),
    bpm: 120,
    beatsPerChord: 4,
  );
  await c.setMic(true);
  c.start();
  var beat = 0;
  for (var t = 0.0; t < 8.4 && c.running; t += 0.015) {
    while (beat * 0.5 <= t) {
      audio.onBeat?.call(beat, beat * 0.5);
      beat++;
    }
    audio.now = t;
    c.listenNow();
  }
  return c;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('코드에 없는 음이 잠깐(0.4초) 스친 것은 틀렸다고 하지 않는다', () async {
    final c = await play('F#', 0.4);
    expect(c.results[1]!.chord!.verdict, ChordVerdict.good);
    expect(c.results[2]!.chord!.verdict, ChordVerdict.good);
  });

  test('앞 코드의 음은 잠깐(0.3초)만 들려도 잡는다', () async {
    final c = await play('C', 0.3);
    expect(c.results[1]!.chord!.verdict, isNot(ChordVerdict.good));
    expect(c.results[2]!.chord!.verdict, ChordVerdict.good);
  });
}
