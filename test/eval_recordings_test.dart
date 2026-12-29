// 실제 녹음으로 판정을 재는 도구(tool/eval_recordings.dart)가 제대로 읽고 세는지 확인해요.
// (여기서 쓰는 소리는 합성음이에요. 도구가 도는지만 보고, 정확도를 말하지는 않아요.)
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';

import '../tool/eval_recordings.dart';
import 'practice_test.dart' show addStrum, sampleRate;

void main() {
  test('파일 이름에서 무엇을 쳤는지 읽는다', () {
    var l = Label.parse('C_ok.m4a')!;
    expect((l.shown, l.kind, l.capo), ('C', 'ok', 0));
    l = Label.parse('C_mute3_2.wav')!;
    expect((l.shown, l.kind, l.muted), ('C', 'mute', 3));
    l = Label.parse('C_playAm.m4a')!;
    expect((l.shown, l.kind, l.played), ('C', 'play', 'Am'));
    l = Label.parse('G_ok_capo2_세게.mp3')!;
    expect((l.shown, l.kind, l.capo), ('G', 'ok', 2));
    l = Label.parse('D-F#_ok.wav')!;
    expect(l.shown, 'D/F#');
    expect(Label.parse('C_noise.wav')!.kind, 'noise');
    expect(Label.parse('녹음 001.m4a'), isNull);
    expect(Label.parse('C.wav'), isNull);
    expect(Label.parse('C_mute9.wav'), isNull);
  });

  test('녹음을 흘려 넣으면 친 횟수만큼 판정이 나온다', () {
    final signal = Float32List((sampleRate * 8).round());
    for (final at in [0.5, 3.0, 5.5]) {
      addStrum(signal, 'C', at: at);
    }
    final right = judgeRecording(signal, sampleRate, 'C');
    expect(right.length, 3);
    expect(right.map((s) => s.model.verdict), everyElement(ChordVerdict.good));
    expect(right.map((s) => s.rules.verdict), everyElement(ChordVerdict.good));
    expect(right.first.at, closeTo(0.5, 0.05));

    // 같은 소리를 다른 코드 자리에서 판정하면 "맞음"이 아니에요.
    final other = judgeRecording(signal, sampleRate, 'E');
    expect(other.length, 3);
    expect(
      other.map((s) => s.model.verdict),
      everyElement(isNot(ChordVerdict.good)),
    );
  });

  test('아무 소리도 없는 녹음에서는 친 것이 없다', () {
    final silence = Float32List((sampleRate * 3).round());
    expect(judgeRecording(silence, sampleRate, 'C'), isEmpty);
  });

  test('세어서 비율로 보여 준다', () {
    final signal = Float32List((sampleRate * 6).round());
    addStrum(signal, 'C', at: 0.5);
    addStrum(signal, 'C', at: 3.0);
    final t = Tally();
    for (final s in judgeRecording(signal, sampleRate, 'C')) {
      t.add(s, Label.parse('C_ok.wav')!);
    }
    expect(t.strums, 2);
    expect(t.rate(t.model, [ChordVerdict.good]), '100%');
    expect(t.flaggedRate, '0%');
  });
}
