// "늦게 바꿈"을 다시 보는 규칙: 첫 스트로크를 못 잡았어도 새 코드의 음이 제때
// 들리기 시작했고 첫 박 자리가 비어 있지 않았으면, 늦게 바꾼 것이 아니에요.
//
// 소리 조각을 0.09초마다 보기 때문에, 박과 조각이 어떻게 맞물리느냐에 따라 결과가
// 달라지면 안 돼요. 그래서 전체를 7.5ms씩 밀어 가며 12가지로 다 확인해요.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart'
    show FakeAudio, addClick, addStrum, sampleRate, stepsOf;

typedef Build = void Function(Float32List signal, double from);

/// 120 BPM, 코드마다 2박(1초). 예비박이 끝나는 2.0초(+[phase])부터 C → G (→ Am).
/// 소리는 [delay]초 늦게 들어오고, 박자 보정을 그만큼 해 둬요.
Future<PracticeController> play(
  Build build, {
  double phase = 0,
  double delay = 0,
  String sheet = '[C] [G]',
  double length = 4.6,
}) async {
  final signal = Float32List((sampleRate * (length + 2)).round());
  build(signal, phase + delay);
  final audio = FakeAudio()..signal = signal;
  final c = PracticeController(
    audio: audio,
    steps: stepsOf(sheet),
    bpm: 120,
    beatsPerChord: 2,
  );
  if (delay > 0) c.setLatency(delay);
  await c.setMic(true);
  c.start();
  var beat = 0;
  for (var t = 0.0; t < length + phase + delay && c.running; t += 0.015) {
    while (phase + beat * 0.5 <= t) {
      audio.onBeat?.call(beat, phase + beat * 0.5);
      beat++;
    }
    audio.now = t;
    c.listenNow();
  }
  return c;
}

/// C를 치다가, G의 첫 스트로크를 약하게 쳐요 (앞 소리에 묻혀서 친 순간이 안 잡혀요).
void weakFirst(Float32List s, double p) {
  addStrum(s, 'C', at: p + 2.0, gain: 0.3, until: p + 3.0);
  addStrum(s, 'C', at: p + 2.5, gain: 0.3, until: p + 3.0);
  addStrum(s, 'C', at: p + 2.75, gain: 0.3, until: p + 3.0);
  addStrum(s, 'G', at: p + 3.0, gain: 0.15, until: p + 3.95);
  addStrum(s, 'G', at: p + 3.25, gain: 0.3, until: p + 3.95);
  addStrum(s, 'G', at: p + 3.5, gain: 0.3, until: p + 3.95);
}

/// C에서 손을 떼고 (조용), G를 [late]초 늦게 쳐요.
Build silentThenLate(double late) => (s, p) {
  addStrum(s, 'C', at: p + 2.0, gain: 0.3, until: p + 2.98);
  addStrum(s, 'C', at: p + 2.5, gain: 0.3, until: p + 2.98);
  addStrum(s, 'G', at: p + 3.0 + late, gain: 0.3, until: p + 3.95);
  addStrum(s, 'G', at: p + 3.5, gain: 0.3, until: p + 3.95);
};

/// C가 계속 울리는 채로, G를 0.25초 늦게 쳐요.
void ringThenLate(Float32List s, double p) {
  addStrum(s, 'C', at: p + 2.0, gain: 0.3, until: p + 3.25);
  addStrum(s, 'C', at: p + 2.5, gain: 0.3, until: p + 3.25);
  addStrum(s, 'G', at: p + 3.25, gain: 0.3, until: p + 3.95);
  addStrum(s, 'G', at: p + 3.5, gain: 0.3, until: p + 3.95);
}

final phases = [for (var k = 0; k < 12; k++) k * 0.0075];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('첫 스트로크가 앞 소리에 묻혀 안 잡혔어도, 새 코드가 제때 들렸으면 "늦게 바꿈"이 아니다', () async {
    for (final phase in phases) {
      final c = await play(weakFirst, phase: phase);
      // 잡힌 첫 타격은 0.25초 뒤(반 박 뒤)의 것이에요.
      expect(c.results[1]!.startBeats, closeTo(0.5, 0.05), reason: '$phase');
      expect(c.results[1]!.lateStart, isFalse, reason: '$phase');
    }
  });

  test('손을 떼고 조용하다가 늦게 치면 "늦게 바꿈"', () async {
    for (final late in [0.2, 0.25]) {
      for (final phase in phases) {
        final c = await play(silentThenLate(late), phase: phase);
        expect(c.results[1]!.lateStart, isTrue, reason: '$late초, $phase');
      }
    }
  });

  test('메트로놈 소리가 기타보다 크게 마이크로 들어와도, 조용하다가 늦게 친 것은 "늦게 바꿈"', () async {
    // 휴대폰처럼 스피커가 마이크 바로 옆에 있으면 메트로놈이 기타보다 훨씬 크게 들어와요.
    // 그 소리 때문에 "첫 박 자리가 비어 있지 않았다"로 보면 안 돼요.
    // 새 코드의 소리가 0.26초에 갑자기 들리기 시작해요 (울리던 소리의 앞부분을 지운 것).
    // 금방 새 코드로 들리니까, 첫 박 자리가 비어 있었다는 것으로만 늦은 줄 알 수 있어요.
    for (final gain in [0.0, 0.5, 0.9]) {
      for (final phase in phases) {
        final c = await play((s, p) {
          addStrum(s, 'C', at: p + 2.0, gain: 0.3, until: p + 2.72);
          addStrum(s, 'C', at: p + 2.5, gain: 0.3, until: p + 2.72);
          addStrum(s, 'G', at: p + 3.0, gain: 0.3, until: p + 3.95);
          addStrum(s, 'G', at: p + 3.5, gain: 0.3, until: p + 3.95);
          final from = ((p + 2.72) * sampleRate).round();
          final to = ((p + 3.26) * sampleRate).round();
          s.fillRange(from, to, 0);
          for (var b = 0; gain > 0 && b < 10; b++) {
            addClick(s, at: p + b * 0.5, accent: b % 4 == 0, gain: gain);
          }
        }, phase: phase);
        expect(c.results[1]!.lateStart, isTrue, reason: '크기 $gain, $phase');
      }
    }
  });

  test('앞 코드가 울리는 채로 늦게 쳐도 "늦게 바꿈"', () async {
    for (final phase in phases) {
      final c = await play(ringThenLate, phase: phase);
      expect(c.results[1]!.lateStart, isTrue, reason: '$phase');
    }
  });

  test('소리가 0.2초 늦게 들어오는 기기에서도 (박자 보정을 했으면) 똑같이 본다', () async {
    for (final phase in phases) {
      var c = await play(weakFirst, phase: phase, delay: 0.2);
      expect(c.results[1]!.lateStart, isFalse, reason: '$phase');
      // 박자 보정을 빼먹고 첫 박 자리를 찾으면, 아직 들리고 있는 앞 코드의 끝소리를
      // "첫 박 자리에 소리가 있었다"로 잘못 봐요.
      for (final late in [0.2, 0.25]) {
        c = await play(silentThenLate(late), phase: phase, delay: 0.2);
        expect(c.results[1]!.lateStart, isTrue, reason: '$late초, $phase');
      }
    }
  });

  test(
    '지연이 큰 기기에서 앞 칸의 끝 스트로크가 다음 칸이 시작한 뒤에 들어와도, 그것을 첫 타격으로 보지 않는다',
    () async {
      // C의 마지막 스트로크는 첫 박 0.25초 전 (끊어 쳐서 또렷해요). 소리가 0.3초 늦게 들어오면
      // 이 스트로크는 칸이 G로 넘어간 뒤에 들어와요.
      Build lastStroke(double late) => (s, p) {
        addStrum(s, 'C', at: p + 2.0, gain: 0.3, until: p + 2.45);
        addStrum(s, 'C', at: p + 2.5, gain: 0.3, until: p + 2.7);
        addStrum(s, 'C', at: p + 2.75, gain: 0.3, until: p + 2.9);
        addStrum(s, 'G', at: p + 3.0 + late, gain: 0.3, until: p + 3.45);
        addStrum(s, 'G', at: p + 3.5, gain: 0.3, until: p + 3.95);
      };
      for (final phase in phases) {
        for (final late in [0.2, 0.25]) {
          final c = await play(lastStroke(late), phase: phase, delay: 0.3);
          expect(c.results[1]!.lateStart, isTrue, reason: '$late초, $phase');
        }
        // 제때 친 것은 그대로 제때.
        final c = await play(lastStroke(0), phase: phase, delay: 0.3);
        expect(c.results[1]!.lateStart, isFalse, reason: '$phase');
        expect(
          c.results[1]!.startBeats!.abs(),
          lessThan(0.15),
          reason: '$phase',
        );
      }
    },
  );

  test(
    '새 코드의 음을 미리 한 번 쳤어도, 첫 박을 비우고 늦게 쳤으면 "늦게 바꿈"이다 (지연이 있는 기기에서도)',
    () async {
      // C를 치다가 끝에 Am을 미리 한 번 치고, 손을 떼고, Am을 0.25초 늦게 쳐요.
      void early(Float32List s, double p) {
        addStrum(s, 'C', at: p + 2.0, gain: 0.3, until: p + 2.45);
        addStrum(s, 'C', at: p + 2.5, gain: 0.3, until: p + 2.7);
        addStrum(s, 'Am', at: p + 2.75, gain: 0.3, until: p + 2.9);
        addStrum(s, 'Am', at: p + 3.25, gain: 0.3, until: p + 3.45);
        addStrum(s, 'Am', at: p + 3.5, gain: 0.3, until: p + 3.95);
      }

      // 조용한 방의 마이크에도 바닥 소리가 있어요. 손을 뗀 동안이 완전한 0은 아니에요.
      void earlyInRoom(Float32List s, double p) {
        early(s, p);
        var seed = 12345;
        for (var i = 0; i < s.length; i++) {
          seed = (seed * 1103515245 + 12345) & 0x7fffffff;
          s[i] += (seed / 0x7fffffff - 0.5) * 0.004;
        }
      }

      for (final build in [early, earlyInRoom]) {
        for (final delay in [0.0, 0.2, 0.3]) {
          for (final phase in phases) {
            final c = await play(
              build,
              phase: phase,
              delay: delay,
              sheet: '[C] [Am]',
            );
            expect(
              c.results[1]!.lateStart,
              isTrue,
              reason: '지연 $delay초, $phase, 바닥 소리 ${build == earlyInRoom}',
            );
          }
        }
      }
    },
  );

  test('앞 칸에서 새 코드가 제때 들렸던 것이 다음 칸으로 넘어가지 않는다', () async {
    // G는 제때(약하게), Am은 조용하다가 0.25초 늦게.
    final c = await play(
      (s, p) {
        weakFirst(s, p);
        addStrum(s, 'Am', at: p + 4.25, gain: 0.3, until: p + 4.95);
        addStrum(s, 'Am', at: p + 4.5, gain: 0.3, until: p + 4.95);
      },
      sheet: '[C] [G] [Am]',
      length: 5.6,
    );
    expect(c.results[1]!.lateStart, isFalse);
    expect(c.results[2]!.lateStart, isTrue);
  });
}
