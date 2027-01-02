// 연습 결과가 다음 연습으로 이어지는지 확인해요:
// 늦게 바꾼 코드 찾기, 되풀이되는 약점만 알려 주기, 지난번과 견주기, 다음 연습 하나.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/models/song.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/practice_coach.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/screens/song_detail_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show FakeAudio, addStrum, sampleRate, stepsOf;

/// 한 칸의 판정을 만들어요. [late]: 코드를 늦게 바꿨는지 (재지 않았으면 null).
StepResult res(ChordVerdict? verdict, {bool? late}) {
  final r = StepResult()..lateStart = late;
  if (verdict != null) r.chord = ChordJudgement(verdict);
  if (late != null) r.startBeats = late ? 0.6 : 0.0;
  return r;
}

const good = ChordVerdict.good;
const wrong = ChordVerdict.wrong;

/// [from]번 칸부터 차례로 친 한 번의 기록.
PassRecord pass(
  List<StepResult> results, {
  int from = 0,
  double bpm = 100,
  bool complete = true,
}) {
  final map = {for (final (i, r) in results.indexed) from + i: r};
  return PassRecord(
    from: from,
    to: from + results.length - 1,
    bpm: bpm,
    results: map,
    summary: PracticeSummary.of(map.values),
    complete: complete,
  );
}

/// 두 칸짜리 구간을 [laps]바퀴 돌려요 (마이크 대신 판정을 직접 넣어요).
void playLaps(
  PracticeController c,
  FakeAudio audio,
  List<List<StepResult>> laps,
) {
  final loop = c.loop!;
  c.start();
  var beat = 0;
  void tick() {
    audio.onBeat!(beat, beat * 0.5);
    beat++;
  }

  for (final lap in laps) {
    do {
      tick();
    } while (c.countIn > 0); // 예비박이 끝나면 구간의 첫 칸
    tick(); // 둘째 칸
    c.results[loop.$1] = lap[0];
    c.results[loop.$2] = lap[1];
    tick(); // 구간 끝: 한 바퀴 기록
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('코드를 제때 바꿨는지', () {
    test('코드가 바뀐 뒤 첫 박에 늦게 치면 "늦게 바꿈", 조금 일찍 쳐도 제때', () async {
      // 120 BPM, 코드마다 2박(1초). 예비박 4박이 끝나는 2.0초부터 C → G → Am.
      final signal = Float32List((sampleRate * 6).round());
      addStrum(signal, 'C', at: 2.0, gain: 0.25, until: 3.25);
      addStrum(signal, 'C', at: 2.5, gain: 0.25, until: 3.25);
      addStrum(signal, 'G', at: 3.3, gain: 0.25, until: 3.9); // 0.3초 늦게
      addStrum(signal, 'G', at: 3.5, gain: 0.25, until: 3.9);
      addStrum(signal, 'Am', at: 3.95, gain: 0.25); // 첫 박보다 0.05초 일찍
      addStrum(signal, 'Am', at: 4.5, gain: 0.25);
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [G] [Am]'),
        bpm: 120,
        beatsPerChord: 2,
        judgeMode: JudgeMode.rules,
      );
      await c.setMic(true);
      c.start();
      var beat = 0;
      for (var t = 0.0; t < 5.5 && c.running; t += 0.015) {
        while (beat * 0.5 <= t) {
          audio.onBeat?.call(beat, beat * 0.5);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }
      expect(c.running, isFalse);
      // 예비박 바로 뒤의 첫 칸은 "바꾼" 것이 아니라서 재지 않아요.
      expect(c.results[0]!.lateStart, isNull);
      expect(c.results[1]!.lateStart, isTrue);
      expect(c.results[1]!.startBeats, closeTo(0.6, 0.1));
      expect(c.results[2]!.lateStart, isFalse);
      expect(c.results[2]!.startBeats, closeTo(-0.1, 0.1));
      expect(c.summary!.starts, 2);
      expect(c.summary!.lateStarts, 1);
    });

    test('같은 코드가 이어지거나 쉬는 칸 다음은 재지 않는다', () async {
      final signal = Float32List((sampleRate * 7).round());
      for (var b = 4; b < 12; b++) {
        addStrum(signal, 'C', at: b * 0.5 + 0.3, gain: 0.25);
      }
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [C] [N.C.] [C]'),
        bpm: 120,
        beatsPerChord: 2,
        judgeMode: JudgeMode.rules,
      );
      await c.setMic(true);
      c.start();
      var beat = 0;
      for (var t = 0.0; t < 6.5 && c.running; t += 0.015) {
        while (beat * 0.5 <= t) {
          audio.onBeat?.call(beat, beat * 0.5);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }
      expect(c.results.values.every((r) => r.lateStart == null), isTrue);
      expect(c.summary!.starts, 0);
    });
  });

  group('구간 반복의 기록', () {
    test('한 바퀴마다 기록되고, 바퀴 사이 예비박에서 멈춰도 마지막 바퀴가 결과로 남는다', () {
      final audio = FakeAudio();
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [G] [Am] [F]'),
        bpm: 120,
        beatsPerChord: 1,
      )..setLoop(2, 3);
      playLaps(c, audio, [
        [res(good), res(wrong, late: true)],
        [res(good), res(good, late: false)],
      ]);
      expect(c.countIn, greaterThan(0)); // 다음 바퀴를 기다리는 중
      c.stop();

      expect(c.passes, hasLength(2));
      expect(c.passes.every((p) => p.complete), isTrue);
      expect(c.newPasses, hasLength(2));
      expect(c.passes.first.summary.lateStarts, 1);
      expect(c.summary, same(c.passes.last.summary));
      expect(c.summary!.goodChords, 2);
    });

    test('바퀴 중간에 멈춘 조각은 "끝까지 못 친 것"으로 남는다', () {
      final audio = FakeAudio();
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [G] [Am] [F]'),
        bpm: 120,
        beatsPerChord: 1,
      )..setLoop(2, 3);
      c.start();
      for (var b = 0; b <= 4; b++) {
        audio.onBeat!(b, b * 0.5);
      }
      c.results[2] = res(good);
      c.stop();
      expect(c.passes.single.complete, isFalse);
    });
  });

  group('자주 막히는 곳', () {
    PracticeController controller(String sheet) =>
        PracticeController(audio: FakeAudio(), steps: stepsOf(sheet));

    test('한 번 실수한 것은 약점이라고 하지 않는다', () {
      final c = controller('[C] [G] [Am] [F]');
      final history = PracticeHistory();
      history.addPass(
        's',
        c,
        pass([res(good), res(wrong, late: true), res(good), res(good)]),
      );
      expect(history.weakSpots('s', c.steps), isEmpty);
      // 두 번 봐서 두 번 다 놓쳐도 아직은 지켜봐요 (세 번은 봐야 해요).
      history.addPass(
        's',
        c,
        pass([res(good), res(wrong, late: true), res(good), res(good)]),
      );
      expect(history.weakSpots('s', c.steps), isEmpty);
    });

    test('같은 자리에서 세 번 가운데 두 번 놓치면 알려 준다 (횟수와 함께)', () {
      final c = controller('[C] [G] [Am] [F]');
      final history = PracticeHistory();
      for (final late in [true, false, true]) {
        history.addPass(
          's',
          c,
          pass([res(good), res(good, late: late)], from: 2),
        );
      }
      final w = history.weakSpots('s', c.steps).single;
      expect(w.index, 3);
      expect(w.weakStart, isTrue);
      expect(w.weakChord, isFalse);
      expect(NextAction.weakText(w), '바꾼 3번 가운데 2번 늦음');
      expect(NextAction.spotName(c, w.index), 'Am → F');
      expect(w.loopIn(c.steps.length), (2, 3));
    });

    test('같은 전환이 곡의 여러 자리에 나오면 모아서 보고, 가장 자주 막힌 자리로 안내한다', () {
      // C → G 가 1, 3, 5번 자리에 나와요. 한 번 쳤는데 3번과 5번에서 늦었어요.
      final c = controller('[C] [G] [C] [G] [C] [G] [Am]');
      final history = PracticeHistory();
      history.addPass(
        's',
        c,
        pass([
          res(good),
          res(good, late: false),
          res(good, late: false),
          res(good, late: true),
          res(good, late: false),
          res(wrong, late: true),
          res(good, late: false),
        ]),
      );
      final w = history.weakSpots('s', c.steps).single;
      expect((w.startTries, w.late, w.places), (3, 2, 3));
      expect(w.index, 5); // 늦고 틀리기까지 한 자리
      expect(w.loopIn(c.steps.length), (4, 5));
    });

    test('연습해서 나아지면 약점에서 빠진다', () {
      final c = controller('[C] [G]');
      final history = PracticeHistory();
      for (var i = 0; i < 3; i++) {
        history.addPass('s', c, pass([res(good), res(wrong, late: true)]));
      }
      expect(history.weakSpots('s', c.steps), hasLength(1));
      for (var i = 0; i < 6; i++) {
        history.addPass('s', c, pass([res(good), res(good, late: false)]));
      }
      expect(history.weakSpots('s', c.steps), isEmpty);
    });

    test('못 들은 칸은 약점 기록에 넣지 않는다', () {
      final c = controller('[C] [G]');
      final history = PracticeHistory();
      for (var i = 0; i < 5; i++) {
        history.addPass(
          's',
          c,
          pass([
            res(good),
            res(i.isEven ? ChordVerdict.silent : ChordVerdict.unsure),
          ]),
        );
      }
      expect(history.spots['s']!.containsKey(1), isFalse);
      expect(history.chords.containsKey('G'), isFalse);
      expect(history.weakSpots('s', c.steps), isEmpty);
    });

    test('악보를 고쳐서 그 자리의 코드가 달라지면 옛 기록은 쓰지 않는다', () {
      final c = controller('[C] [G]');
      final history = PracticeHistory();
      for (var i = 0; i < 3; i++) {
        history.addPass('s', c, pass([res(good), res(wrong, late: true)]));
      }
      expect(history.weakSpots('s', stepsOf('[C] [F]')), isEmpty);
      expect(history.weakSpots('s', stepsOf('[Am] [G]')), isEmpty);
      expect(history.weakSpots('다른 곡', c.steps), isEmpty);
    });

    test('기록은 저장했다가 다시 읽을 수 있고, 예전 기록도 그대로 읽힌다', () async {
      final c = controller('[C] [G]');
      final history = PracticeHistory();
      for (var i = 0; i < 3; i++) {
        history.addPass(
          's',
          c,
          pass([res(good), res(wrong, late: true)], bpm: 80),
        );
      }
      await history.save();
      final back = await PracticeHistory.load();
      expect(back.weakSpots('s', c.steps).single.late, 3);
      expect(back.sessions.last.from, 0);
      expect(back.sessions.last.to, 1);
      expect(back.sessions.last.lateStarts, 1);
      expect(back.previousOf(back.sessions.last), isNotNull);

      // 범위가 없는 예전 기록
      SharedPreferences.setMockInitialValues({
        'practice.history': jsonEncode({
          'chords': {
            'F': {
              'tries': 4,
              'good': 1,
              'bad': {'2': 3},
            },
          },
          'sessions': [
            {'song': 's', 'bpm': 90, 'chords': 10, 'good': 9},
          ],
        }),
      });
      final old = await PracticeHistory.load();
      expect(old.chords['F']!.tries, 4);
      expect(old.sessions.single.from, isNull);
      expect(old.spots, isEmpty);
      expect(old.previousOf(old.sessions.single), isNull);
    });
  });

  group('지난번과 견주기', () {
    test('같은 구간을 같은 빠르기로 끝까지 친 기록하고만 견준다', () {
      final c = PracticeController(
        audio: FakeAudio(),
        steps: stepsOf('[C] [G] [Am] [F]'),
      );
      final history = PracticeHistory();
      final first = history.addPass(
        's',
        c,
        pass([res(wrong), res(good, late: true)], from: 2, bpm: 80),
      )!;
      history.addPass(
        's',
        c,
        pass([res(good), res(good, late: false)], from: 2, bpm: 90),
      ); // 다른 빠르기
      history.addPass(
        's',
        c,
        pass([res(good)], from: 2, bpm: 80, complete: false),
      ); // 중간에 멈춤
      history.addPass(
        's',
        c,
        pass([res(good), res(good), res(good), res(good)], bpm: 80),
      ); // 다른 구간
      final now = history.addPass(
        's',
        c,
        pass([res(good), res(good, late: false)], from: 2, bpm: 80),
      )!;

      expect(history.previousOf(first), isNull);
      final before = history.previousOf(now);
      expect(before, same(first));
      final compare = AttemptCompare(before!, now);
      expect(compare.trend, 1);
      expect(compare.headline, '지난번보다 나아졌어요');
      expect(compare.detail, '코드 1/2 → 2/2 · 늦게 바꿈 1 → 0');
      expect(AttemptCompare(now, first).trend, -1);
      expect(AttemptCompare(now, now).trend, 0);
    });
  });

  group('다음 연습 하나', () {
    const sheet = '[C] [G] [Am] [F]';
    NextAction? choose(
      PracticeController c,
      PracticeHistory history, [
      SessionRecord? session,
    ]) => NextAction.choose(
      c: c,
      history: history,
      songId: 's',
      session: session,
    );

    /// 100 BPM이 원래 빠르기인 곡에서 Am → F 구간을 [bpm]으로 돌려요.
    (PracticeController, FakeAudio) looping(double bpm) {
      final audio = FakeAudio();
      final c = PracticeController(
        audio: audio,
        steps: stepsOf(sheet),
        bpm: bpm,
        homeBpm: 100,
        beatsPerChord: 1,
      )..setLoop(2, 3);
      return (c, audio);
    }

    final cleanLap = [res(good), res(good, late: false)];
    final roughLap = [res(good), res(wrong, late: true)];

    test('되풀이해서 막히는 곳이 있으면: 그 자리만 느리게 반복', () {
      final audio = FakeAudio();
      final c = PracticeController(
        audio: audio,
        steps: stepsOf(sheet),
        bpm: 100,
      );
      final history = PracticeHistory();
      for (var i = 0; i < 3; i++) {
        history.addPass(
          's',
          c,
          pass([res(good), res(good), res(good), res(wrong, late: true)]),
        );
      }
      final next = choose(c, history, history.sessions.last)!;
      expect(next.label, 'Am → F만 80 BPM으로 반복');
      expect(next.reason, contains('바꾼 3번 가운데 3번 늦음'));

      next.run(c);
      expect(c.loop, (2, 3));
      expect(c.bpm, 80);
      expect(c.step, 2);
      expect(c.running, isTrue);
      c.stop();
    });

    test('구간을 두 바퀴 연달아 잘 치면 빠르기를 올리고, 원래 빠르기를 넘기지 않는다', () {
      var (c, audio) = looping(80);
      playLaps(c, audio, [roughLap, cleanLap, cleanLap]);
      c.stop();
      var next = choose(c, PracticeHistory())!;
      expect(next.label, '이 구간을 90 BPM으로 올려서 연습');
      next.run(c);
      expect(c.bpm, 90);
      expect(c.loop, (2, 3));
      expect(c.running, isTrue);
      c.stop();

      (c, audio) = looping(95);
      playLaps(c, audio, [cleanLap, cleanLap]);
      c.stop();
      next = choose(c, PracticeHistory())!;
      expect(next.label, '이 구간을 원래 빠르기(100 BPM)로 연습');
      expect(next.bpm, 100);
    });

    test('"비슷"만 나온 바퀴는 잘 친 바퀴로 세지 않는다 (다른 코드를 치고 있을 수 있어서)', () {
      const closeLap = [ChordVerdict.close, ChordVerdict.close];
      List<StepResult> lap(List<ChordVerdict> v) => [
        res(v[0]),
        res(v[1], late: false),
      ];
      var (c, audio) = looping(80);
      playLaps(c, audio, [lap(closeLap), lap(closeLap)]);
      c.stop();
      expect(choose(c, PracticeHistory())?.bpm, isNot(90));

      // 둘 중 하나만 "비슷"이면 (꾸밈음, 덜 울린 줄) 잘 친 바퀴예요.
      const oneClose = [ChordVerdict.good, ChordVerdict.close];
      (c, audio) = looping(80);
      playLaps(c, audio, [lap(oneClose), lap(oneClose)]);
      c.stop();
      expect(choose(c, PracticeHistory())!.bpm, 90);
    });

    test('지난번과 견줄 때도 "비슷"을 절반으로 친다', () {
      SessionRecord record(int good, int close) => SessionRecord(
        songId: 's',
        from: 0,
        to: 3,
        bpm: 80,
        chords: 4,
        goodChords: good,
        closeChords: close,
        strums: 0,
        onTime: 0,
        meanOffsetMs: 0,
      );
      // "다름" 둘이 "비슷" 둘이 됐으면 나아진 거예요.
      expect(AttemptCompare(record(2, 0), record(2, 2)).trend, 1);
      expect(
        AttemptCompare(record(2, 0), record(2, 2)).detail,
        '코드 2/4 (비슷 0) → 2/4 (비슷 2)',
      );
      expect(AttemptCompare(record(2, 2), record(2, 0)).trend, -1);
      expect(AttemptCompare(record(2, 2), record(2, 2)).trend, 0);
    });

    test('원래 빠르기에서도 잘 되면 구간 반복을 끄고 처음부터', () {
      final (c, audio) = looping(100);
      playLaps(c, audio, [cleanLap, cleanLap]);
      c.stop();
      final next = choose(c, PracticeHistory())!;
      expect(next.label, '구간 반복을 끄고 처음부터 연습');
      next.run(c);
      expect(c.loop, isNull);
      expect(c.step, 0);
      expect(c.bpm, 100);
      expect(c.running, isTrue);
      c.stop();
    });

    test('한 바퀴만 잘 쳤으면 아직 올리지 않고, 두 바퀴 연달아 놓치면 더 느리게', () {
      var (c, audio) = looping(100);
      playLaps(c, audio, [roughLap, cleanLap]);
      c.stop();
      expect(choose(c, PracticeHistory())!.label, '이 구간을 같은 빠르기로 한 번 더');

      (c, audio) = looping(100);
      playLaps(c, audio, [cleanLap, roughLap]);
      c.stop();
      expect(choose(c, PracticeHistory())!.bpm, isNull);

      (c, audio) = looping(100);
      playLaps(c, audio, [roughLap, roughLap]);
      c.stop();
      final next = choose(c, PracticeHistory())!;
      expect(next.label, '이 구간을 85 BPM으로 낮춰서 연습');
      expect(next.bpm, 85);
    });

    test('구간만 잡고 아직 안 쳤으면, 자주 막히는 곳을 권한다', () {
      final (c, _) = looping(100);
      final history = PracticeHistory();
      expect(choose(c, history), isNull); // 기록이 하나도 없으면 권할 것이 없어요.
      for (var i = 0; i < 3; i++) {
        history.addPass('s', c, pass([res(good), res(wrong, late: true)]));
      }
      final next = choose(c, history)!;
      expect(next.label, 'C → G만 80 BPM으로 반복');
      next.run(c);
      expect(c.loop, (0, 1));
      expect(c.bpm, 80);
      c.stop();
    });

    test('빠르기를 바꾼 뒤에는 그 빠르기로 친 바퀴만 센다', () {
      final (c, audio) = looping(80);
      playLaps(c, audio, [cleanLap, cleanLap]);
      c.stop();
      c.setBpm(90);
      playLaps(c, audio, [cleanLap]);
      c.stop();
      expect(choose(c, PracticeHistory())!.label, '이 구간을 같은 빠르기로 한 번 더');
    });

    test('약점이 없으면 전체 결과를 보고 빠르기를 권한다', () {
      final c = PracticeController(
        audio: FakeAudio(),
        steps: stepsOf(sheet),
        bpm: 90,
      );
      SessionRecord session({int good = 10, int from = 0}) => SessionRecord(
        songId: 's',
        bpm: 90,
        chords: 10,
        goodChords: good,
        strums: 40,
        onTime: 40,
        meanOffsetMs: 0,
        from: from,
        to: 3,
      );
      final history = PracticeHistory();
      expect(choose(c, history, session())!.label, '95 BPM으로 올려서 처음부터 연습');
      expect(choose(c, history, session(good: 5))!.bpm, 80);
      final again = choose(c, history, session(good: 8, from: 2))!;
      expect(again.label, '같은 빠르기로 같은 곳부터 한 번 더');
      expect(again.startAt, 2);
      // 판정한 것이 없으면 권하지 않아요.
      expect(choose(c, history), isNull);
    });
  });

  group('결과 창 (작은 휴대폰 화면)', () {
    const song = Song(
      id: 't',
      title: '시험곡',
      artist: '시험',
      originalKey: 'C',
      bpm: 100,
      sheet:
          '# 1절\n[C]하나 [G]둘 [Am]셋 [F]넷\n'
          '# 후렴\n[C]다섯 [G]여섯 [C]일곱 [G]여덟',
    );

    /// 후렴의 C → G (5번, 7번 자리)에서 네 번 가운데 세 번 늦었던 기록.
    void seedHistory() {
      SharedPreferences.setMockInitialValues({
        'practice.history': jsonEncode({
          'chords': {
            'F': {
              'tries': 4,
              'good': 1,
              'bad': {'1': 3},
            },
          },
          'sessions': <Object>[],
          'spots': {
            't': {
              '5': {
                'c': 'G',
                'p': 'C',
                'r': [9, 9, 5],
              },
              '7': {
                'c': 'G',
                'p': 'C',
                'r': [9],
              },
            },
          },
        }),
      });
    }

    Future<void> open(WidgetTester tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      await tester.pumpWidget(
        MaterialApp(
          home: SongDetailScreen(song: song, practiceAudio: FakeAudio()),
        ),
      );
      await tester.tap(find.byTooltip('연습 모드'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('연습 결과'));
      await tester.pumpAndSettle();
    }

    testWidgets('자주 막히는 곳을 누르면 악보의 그 자리가 구간으로 잡힌다', (tester) async {
      seedHistory();
      await open(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('이 곡에서 자주 막히는 곳'), findsOneWidget);
      expect(
        find.text('후렴 C → G  바꾼 4번 가운데 3번 늦음 · 2곳', findRichText: true),
        findsOneWidget,
      );

      await tester.tap(find.text('악보에서 보기 ›'));
      await tester.pumpAndSettle();
      expect(find.text('연습 결과'), findsNothing);
      expect(find.text('구간 반복 5~6번째 (C → G)'), findsOneWidget);
      expect(find.text('시작할 코드: C (5/8)'), findsOneWidget);
      expect(find.text('100 BPM'), findsOneWidget); // 빠르기는 그대로
      expect(tester.takeException(), isNull);
    });

    testWidgets('"다음 연습" 버튼 하나로 그 자리를 그 빠르기로 바로 시작한다', (tester) async {
      seedHistory();
      await open(tester);
      expect(find.text('다음 연습'), findsOneWidget);
      final button = find.text('후렴 C → G만 80 BPM으로 반복');
      expect(button, findsOneWidget);

      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('연습 결과'), findsNothing);
      expect(find.text('80 BPM'), findsOneWidget);
      expect(find.text('구간 반복 5~6번째 (C → G)'), findsOneWidget);
      expect(find.textContaining('준비…'), findsOneWidget);
      expect(find.byIcon(Icons.stop), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.stop));
      await tester.pumpAndSettle();
    });

    testWidgets('기록이 없으면 무엇을 하면 되는지만 알려 준다', (tester) async {
      await open(tester);
      expect(find.textContaining('아직 기록이 없어요'), findsOneWidget);
      expect(find.text('다음 연습'), findsNothing);
      expect(find.text('이 곡에서 자주 막히는 곳'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
