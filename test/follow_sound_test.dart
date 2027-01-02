// "소리로 따라가기"를 모델 방식으로 켰을 때: 다음 코드에만 있는 음이 들릴 때 넘어가는지.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show FakeAudio, addStrum, sampleRate, stepsOf;

/// 120 BPM으로 [signal]을 흘려 넣고, 칸이 바뀐 시각을 돌려줘요.
Future<(PracticeController, Map<int, double>)> follow(
  String sheet,
  Float32List signal,
  double until,
) async {
  final audio = FakeAudio()..signal = signal;
  final c = PracticeController(audio: audio, steps: stepsOf(sheet), bpm: 120)
    ..setFollowBySound(true);
  await c.setMic(true);
  c.start();
  final changedAt = <int, double>{};
  var beat = 0, lastStep = 0;
  for (var t = 0.0; t < until && c.running; t += 0.015) {
    while (beat * 0.5 <= t) {
      audio.onBeat?.call(beat, beat * 0.5);
      beat++;
    }
    audio.now = t;
    c.listenNow();
    if (c.step != lastStep) {
      lastStep = c.step;
      changedAt[c.step] = t;
    }
  }
  return (c, changedAt);
}

/// [from]초부터 [to]초까지 [chord]를 0.5초마다 쳐요.
void play(Float32List signal, String chord, double from, double to) {
  for (var t = from; t < to - 0.01; t += 0.5) {
    addStrum(signal, chord, at: t, gain: 0.25, until: to);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('지금 코드를 치는 동안에는 넘어가지 않고, 다음 코드를 치면 넘어간다', () async {
    // C를 4초 동안 (악보의 한 마디는 2초) 치다가 G로 바꿔요.
    final signal = Float32List((sampleRate * 12).round());
    play(signal, 'C', 2.0, 6.0);
    play(signal, 'G', 6.0, 9.0);
    final (c, changedAt) = await follow('[C] [G] [Am]', signal, 8.9);
    expect(changedAt[1], isNotNull);
    expect(changedAt[1], inInclusiveRange(6.0, 6.5));
    // G를 치는 동안에는 Am으로 넘어가지 않아요.
    expect(c.step, 1);
  });

  test('다음 코드에 줄 하나가 틀려도 (판정은 "맞음"이 아니어도) 넘어간다', () async {
    // 예전 규칙은 다음 코드로 판정해서 맞음·비슷이 나와야 넘어갔어요.
    // G를 치면서 코드에 없는 음들을 같이 크게 냈어요 (예전 규칙으로는 2초 뒤에야 넘어가요).
    final signal = Float32List((sampleRate * 12).round());
    play(signal, 'C', 2.0, 4.0);
    play(signal, 'G', 4.0, 8.0);
    // 파# 라# 도#: 셋 다 G에 없는 음이에요. G보다 크게.
    for (var t = 4.0; t < 7.99; t += 0.5) {
      addStrum(signal, 'F#', at: t, gain: 0.4, until: 8.0);
    }
    final (c, changedAt) = await follow('[C] [G] [Am]', signal, 7.9);
    expect(changedAt[1], isNotNull);
    expect(changedAt[1], inInclusiveRange(4.0, 4.6));
    expect(c.liveChord?.verdict, isNot(ChordVerdict.good));
  });
}
