// 네 번째 검토에서 나온 테스트: 느린 빠르기에서 잘못 읽힌 "밀린 정도"가 넓은 눈금의 값(_timingShiftWide)으로
// 남아 있어도, 빠르기를 올려서 똑바로 치면 고쳐져야 해요 (전에는 아무리 쳐도 안 고쳐졌어요).
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show addStrum, sampleRate, stepsOf;
import 'timing_shift_test.dart' show LatencyAudio, sheet;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('느린 빠르기에서 16분음표 주법으로 잘못 읽힌 값은, 빠르기를 올려 8분음표로 똑바로 치면 고쳐진다', () async {
    const names = ['C', 'G', 'Am', 'F'];
    final signal = Float32List((sampleRate * 70).round());
    final audio = LatencyAudio()..signal = signal;
    // 같은 코드가 이어지는 악보(코드가 바뀌는 칸의 첫 타격이 없어요) 8칸 + 코드가 바뀌는 24칸.
    final c = PracticeController(
      audio: audio,
      steps: stepsOf(
        '${[for (var s = 0; s < 8; s++) '[C]'].join(' ')} ${sheet(24)}',
      ),
      bpm: 80,
      beatsPerChord: 2,
    );
    await c.setMic(true);

    void drive(double interval, double from, double until) {
      c.start();
      var beat = 0;
      for (var t = from; t < until && c.running; t += 0.015) {
        while (from + beat * interval <= t) {
          audio.onBeat?.call(beat, from + beat * interval);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }
    }

    // 1. 80 BPM (한 박 0.75초): 지연 없는 기기에서 박마다 박·"이"·"아"(0, 0.1875, 0.5625초).
    for (var s = 0; s < 8; s++) {
      for (var b = 0; b < 2; b++) {
        for (final at in [0.0, 0.1875, 0.5625]) {
          final t = 3.0 + s * 1.5 + b * 0.75 + at;
          addStrum(signal, 'C', at: t, gain: 0.25, until: t + 0.12);
        }
      }
    }
    drive(0.75, 0, 3.0 + 8 * 1.5 + 0.03);
    c.stop();
    final misread = c.timingShift;
    // 코드가 안 바뀌어서 가릴 수 없으니 반 칸(0.1875초) 밀린 것으로 읽혀요. 여기까지는 알려진 한계.
    expect(misread.abs(), closeTo(0.1875, 0.04));
    expect(c.step, 8);

    // 2. 120 BPM으로 올리고, 8분음표로 똑바로 (지연 없이) 24칸.
    c.setBpm(120);
    for (var s = 0; s < 24; s++) {
      for (var k = 0; k < 4; k++) {
        final t = 30.0 + 2.0 + s + k * 0.25;
        addStrum(signal, names[s % 4], at: t, gain: 0.25, until: t + 0.24);
      }
    }
    drive(0.5, 30, 30 + 2.0 + 24 + 0.4);
    expect(c.running, isFalse);
    final good = [
      for (var i = 8; i < 32; i++)
        if (c.results[i]?.chord?.verdict == ChordVerdict.good) i,
    ].length;
    expect(
      c.timingShift.abs(),
      lessThan(0.06),
      reason:
          '80 BPM에서 읽힌 값 $misread → 120 BPM에서 8분음표 96번을 제때 친 뒤 ${c.timingShift}, '
          '맞음 $good/24, 늦게 바꿈 ${c.summary!.lateStarts}/${c.summary!.starts}',
    );
  });
}
