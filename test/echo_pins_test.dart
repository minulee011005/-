// 메트로놈 되울림으로 잰 지연을 쓰는 부분에서, 코드를 일부러 망가뜨려도 테스트가 그대로
// 통과하던 자리들을 확인해요 (코드를 한 줄씩 바꿔 보고 찾은 것).
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'click_echo_test.dart' show addClicks, make, play, play2;
import 'practice_test.dart' show sampleRate;
import 'timing_shift_test.dart' show strums;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('치는 도중에 들렸는데 아직 친 것이 몇 번 안 되면, 잰 값을 그대로 밀린 정도로 쓴다', () async {
    final signal = strums(16, 0.25);
    // 예비박 4박 동안만 메트로놈 소리가 안 들려요.
    addClicks(signal, 0.25, skip: 4);
    final (c, audio) = await make(signal);
    play(c, audio, 4.2);
    expect(c.echoLatency, closeTo(0.25, 0.003));
    expect(c.latency, 0);
    // 친 박자만으로는 아직 밀린 정도를 못 찾을 때예요 (네 번쯤 쳤어요).
    expect(c.timingShift, closeTo(0.25, 0.005));
  });

  test('몇 번 안 치고 멈춰도, 되울림으로 잰 값으로 "늦게 바꿈"을 다시 본다', () async {
    final signal = strums(16, 0.2);
    addClicks(signal, 0.2, skip: 4);
    final (c, audio) = await make(signal);
    // 둘째 칸(3.0초)은 소리가 0.2초 늦게 들어와서 처음에는 "늦게 바꿈"으로 보여요.
    play(c, audio, 3.32);
    expect(c.results[1]?.lateStart, isTrue, reason: '되울림을 듣기 전');
    // 그 칸이 끝날 때도 그대로예요 (0.2초 늦은 것은 "첫 스트로크를 놓친 것"으로 안 봐요).
    play2(c, audio, from: 3.32, until: 4.2);
    expect(c.echoLatency, closeTo(0.2, 0.003));
    expect(c.results[1]?.lateStart, isTrue, reason: '멈추기 전');
    // 친 박자만으로 밀린 정도를 찾기에는 아직 모자라요 (네 번쯤 쳤어요).
    c.stop();
    expect(c.summary!.lateStarts, 0);
    expect(c.results[1]?.lateStart, isFalse);
  });

  test('구간 반복: 첫 바퀴에서 친 박자로 찾은 밀림은, 예비박에서 잰 값을 보정에 넣을 때 지운다', () async {
    final signal = Float32List((sampleRate * 20).round());
    final first = strums(16, 0.15, perBeat: 2);
    signal.setRange(0, first.length, first);
    // 첫 바퀴(예비박 4박 + 4칸 8박) 동안은 메트로놈 소리가 안 들려요.
    addClicks(signal, 0.15, skip: 12);
    final (c, audio) = await make(signal);
    c.setLoop(0, 3);
    play(c, audio, 5.95);
    expect(c.latency, 0, reason: '첫 바퀴');
    expect(c.timingShift, closeTo(0.15, 0.03), reason: '첫 바퀴');
    // 다음 바퀴의 예비박(6~8초)에서 되울림이 들려요.
    play2(c, audio, from: 5.95, until: 7.95);
    expect(c.latency, closeTo(0.15, 0.003), reason: '다음 바퀴');
    // 같은 지연을 보정에서도 빼고 밀린 정도로도 빼면 두 번 빼게 돼요.
    expect(c.timingShift.abs(), lessThan(0.02), reason: '다음 바퀴');
  });

  test('앞 칸의 끝소리를 듣는 동안 칸을 손으로 옮기면, 앞 칸은 그때까지 들은 것으로 판정한다', () async {
    final signal = strums(16, 0.2);
    final (c, audio) = await make(signal, reported: 0.2);
    // 셋째 칸(인덱스 2)은 5.0초에 끝나고, 그 끝소리는 5.2초까지 들어와요.
    play(c, audio, 5.08);
    expect(c.step, 3);
    expect(c.results[2]?.chord, isNull, reason: '아직 끝소리를 듣는 중');
    c.nudge(2);
    expect(c.results[2]?.chord?.verdict, ChordVerdict.good);
    // 옮긴 뒤에 들어오는 소리가 앞 칸의 판정을 바꾸지 않아요.
    play2(c, audio, from: 5.08, until: 6.4);
    expect(c.results[2]?.chord?.verdict, ChordVerdict.good);
  });

  test('곡의 끝소리를 듣는 동안 박 신호가 더 와도 칸이 넘어가거나 다시 끝나지 않는다', () async {
    final signal = strums(16, 0.2);
    final (c, audio) = await make(signal, reported: 0.2);
    // 16칸은 18.0초에 끝나고, 마지막 칸의 끝소리는 18.2초까지 들어와요.
    play(c, audio, 17.9);
    // 메트로놈을 멈춘 뒤에도, 이미 예약돼 있던 박 신호는 올 수 있어요.
    final onBeat = audio.onBeat!;
    play2(c, audio, from: 17.9, until: 18.06);
    expect(c.running, isTrue, reason: '끝소리를 듣는 중');
    final step = c.step;
    final before = c.results.length;
    onBeat(37, 18.5);
    onBeat(38, 19.0);
    expect(c.running, isTrue);
    expect(c.step, step);
    play2(c, audio, from: 18.06, until: 18.5);
    expect(c.running, isFalse);
    expect(c.results.length, before);
    expect(c.summary!.judgedChords, 16);
  });
}
