// 네 번째 검토에서 나온 테스트: "늦게 바꿈"을 다시 보는 규칙이, 알려 주지 않는 지연(친 박자에서 찾아낸 밀림)에서도
// 박자 보정을 해 둔 기기와 똑같이 동작하는지.
// ignore_for_file: avoid_print
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show addStrum, sampleRate, stepsOf;
import 'timing_shift_test.dart' show LatencyAudio, sheet;

const names = ['C', 'G', 'Am', 'F'];

/// 120 BPM, 코드마다 2박, 8분음표. 전체가 [delay]초 늦게 들어와요.
/// [at]번 칸만 [kind]대로 쳐요.
Float32List song(double delay, int at, String kind) {
  final signal = Float32List((sampleRate * 19.5).round());
  for (var s = 0; s < 16; s++) {
    final start = 2.0 + s + delay;
    final chord = names[s % 4];
    final end = start + 0.98;
    if (s == at && kind == 'weakFirst') {
      // 앞 코드가 울리는 위에 첫 스트로크를 약하게 (친 순간이 안 잡혀요).
      addStrum(signal, chord, at: start, gain: 0.12, until: end);
      addStrum(signal, chord, at: start + 0.25, gain: 0.3, until: end);
      addStrum(signal, chord, at: start + 0.5, gain: 0.3, until: end);
      addStrum(signal, chord, at: start + 0.75, gain: 0.3, until: end);
    } else if (s == at && kind == 'silentThenLate') {
      addStrum(signal, chord, at: start + 0.25, gain: 0.3, until: end);
      addStrum(signal, chord, at: start + 0.5, gain: 0.3, until: end);
      addStrum(signal, chord, at: start + 0.75, gain: 0.3, until: end);
    } else {
      // 앞 칸은 다음 칸이 [weakFirst]면 끝까지 울리고, [silentThenLate]면 조금 일찍 손을 떼요.
      final until = s + 1 == at && kind == 'silentThenLate' ? end : start + 1.0;
      for (var k = 0; k < 4; k++) {
        addStrum(signal, chord, at: start + k * 0.25, gain: 0.3, until: until);
      }
    }
  }
  return signal;
}

Future<PracticeController> play(
  Float32List signal, {
  double reported = 0,
  double phase = 0,
}) async {
  final audio = LatencyAudio()
    ..signal = signal
    ..reported = reported;
  final c = PracticeController(
    audio: audio,
    steps: stepsOf(sheet(16)),
    bpm: 120,
    beatsPerChord: 2,
  );
  await c.setMic(true);
  c.start();
  var beat = 0;
  for (var t = 0.0; t < 19.4 && c.running; t += 0.015) {
    while (phase + beat * 0.5 <= t) {
      audio.onBeat?.call(beat, phase + beat * 0.5);
      beat++;
    }
    audio.now = t;
    c.listenNow();
  }
  return c;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (label, reported) in [('알려 준 지연', 0.17), ('찾아낸 지연', 0.0)]) {
    test('$label 0.17초: 12번 칸의 첫 스트로크가 묻혔어도 제때 들렸으면 "늦게 바꿈"이 아니다', () async {
      final c = await play(song(0.17, 12, 'weakFirst'), reported: reported);
      final r = c.results[12]!;
      print('$label weakFirst: startBeats=${r.startBeats} late=${r.lateStart} shift=${c.timingShift}');
      expect(r.startBeats, closeTo(0.5, 0.08));
      expect(r.lateStart, isFalse);
    });

    test('$label 0.17초: 12번 칸을 조용하다가 0.25초 늦게 치면 "늦게 바꿈"', () async {
      final c = await play(song(0.17, 12, 'silentThenLate'), reported: reported);
      final r = c.results[12]!;
      print('$label silentThenLate: startBeats=${r.startBeats} late=${r.lateStart} shift=${c.timingShift}');
      expect(r.lateStart, isTrue);
    });
  }
}
