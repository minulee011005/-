// 고친 문제가 다시 생기지 않는지 확인해요.
//
// 1. 구간의 코드 가운데 일부만 들렸는데 "잘 쳤어요, 빠르기를 올려요"라고 하던 문제
// 2. 치는 도중에 빠르기를 바꾼 바퀴가 마지막 빠르기로 친 기록으로 남던 문제
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/practice_coach.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show FakeAudio, stepsOf;

StepResult res(ChordVerdict verdict, {bool? late}) => StepResult()
  ..chord = ChordJudgement(verdict)
  ..lateStart = late
  ..startBeats = late == null ? null : (late ? 0.6 : 0.0);

const good = ChordVerdict.good;
const wrong = ChordVerdict.wrong;
const silent = ChordVerdict.silent;
const unsure = ChordVerdict.unsure;

/// 구간 반복을 돌리는 도우미. 마이크 대신 칸마다의 판정을 직접 넣어요.
class Looper {
  Looper(
    String sheet, {
    required (int, int) loop,
    double bpm = 80,
    double homeBpm = 120,
  }) : audio = FakeAudio() {
    c = PracticeController(
      audio: audio,
      steps: stepsOf(sheet),
      bpm: bpm,
      homeBpm: homeBpm,
      beatsPerChord: 1,
    )..setLoop(loop.$1, loop.$2);
  }

  final FakeAudio audio;
  late final PracticeController c;
  int _beat = 0;

  void tick() {
    audio.onBeat!(_beat, _beat * 0.5);
    _beat++;
  }

  /// 예비박을 지나 구간의 첫 칸까지 가요. [duringCountIn]: 예비박 도중에 할 일.
  void toFirstStep({void Function()? duringCountIn}) {
    if (!c.running) c.start();
    var called = false;
    do {
      tick();
      if (!called && c.countIn > 0) {
        duringCountIn?.call();
        called = true;
      }
    } while (c.countIn > 0);
  }

  /// 한 바퀴를 쳐요. [lap]: 구간의 칸마다의 판정 (null이면 결과 자체가 없는 칸).
  /// [beforeStep]: 그 칸으로 넘어가기 바로 전에 할 일 (구간 안에서 몇 번째 칸인지 → 할 일).
  void lap(
    List<StepResult?> lap, {
    Map<int, void Function()> beforeStep = const {},
    void Function()? duringCountIn,
  }) {
    final (from, to) = c.loop!;
    expect(lap.length, to - from + 1);
    toFirstStep(duringCountIn: duringCountIn);
    for (var i = 1; i < lap.length; i++) {
      beforeStep[i]?.call();
      tick();
    }
    for (final (i, r) in lap.indexed) {
      if (r != null) c.results[from + i] = r;
    }
    beforeStep[lap.length]?.call(); // 마지막 칸을 치는 도중
    tick(); // 구간 끝: 한 바퀴 기록
  }

  NextAction? next([PracticeHistory? history]) {
    if (c.running) c.stop();
    return NextAction.choose(
      c: c,
      history: history ?? PracticeHistory(),
      songId: 's',
    );
  }
}

bool raises(NextAction? a) =>
    a != null &&
    (a.label.contains('올려서') ||
        a.label.contains('원래 빠르기') ||
        a.label.contains('구간 반복을 끄고'));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('일부만 들린 바퀴', () {
    const sheet = '[C] [G] [Am] [F]';

    test('네 코드 가운데 하나만 판정된 바퀴가 두 번 이어져도 빠르기를 올리라고 하지 않는다', () {
      final l = Looper(sheet, loop: (0, 3));
      // 하나만 맞게 들리고, 나머지는 소리 없음 / 판정 못 함 / 결과 자체가 없음
      final sparse = [res(good), res(silent), res(unsure), null];
      l.lap(sparse);
      l.lap(sparse);
      final next = l.next();
      expect(raises(next), isFalse, reason: next?.label);
      expect(next!.label, '이 구간을 같은 빠르기로 한 번 더');
      expect(next.reason, contains('4개 중 1개'));
    });

    test('원래 빠르기에서도 일부만 들렸으면 구간을 끝냈다고 하지 않는다', () {
      final l = Looper(sheet, loop: (0, 3), bpm: 120, homeBpm: 120);
      final sparse = [res(good), null, null, null];
      l.lap(sparse);
      l.lap(sparse);
      expect(raises(l.next()), isFalse);
    });

    test('판정 못 한 칸은 틀린 것으로 세지 않는다: 느리게 하라고도 하지 않는다', () {
      final l = Looper(sheet, loop: (0, 3));
      final sparse = [res(wrong), res(unsure), res(silent), null];
      l.lap(sparse);
      l.lap(sparse);
      final next = l.next()!;
      expect(next.label, '이 구간을 같은 빠르기로 한 번 더');
      expect(next.reason, contains('4개 중 1개'));
    });

    test('구간 반복이 아닐 때도: 일부만 들린 한 판으로 빠르기를 올리라고 하지 않는다', () {
      final c = PracticeController(
        audio: FakeAudio(),
        steps: stepsOf('[C] [G] [Am] [F] [C] [G] [Am] [F]'),
        bpm: 80,
      );
      final history = PracticeHistory();
      // 여덟 코드 가운데 넷만 판정됐고 넷 다 맞음
      final results = {
        for (var i = 0; i < 4; i++) i * 2: res(good),
        1: res(silent),
      };
      final session = history.addPass(
        's',
        c,
        PassRecord(
          from: 0,
          to: 7,
          bpm: 80,
          results: results,
          summary: PracticeSummary.of(results.values, playable: 8),
        ),
      )!;
      expect(session.playable, 8);
      expect(session.observedEnough, isFalse);
      final advice = CoachAdvice.forSession(session);
      expect(advice.suggestedBpm, isNull);
      expect(advice.message, contains('8개 중 4개'));

      // 여덟 가운데 일곱이 판정되고 다 맞았으면 그대로 올려요.
      final full = {for (var i = 0; i < 7; i++) i: res(good)};
      final ok = history.addPass(
        's',
        c,
        PassRecord(
          from: 0,
          to: 7,
          bpm: 80,
          results: full,
          summary: PracticeSummary.of(full.values, playable: 8),
        ),
      )!;
      expect(CoachAdvice.forSession(ok).suggestedBpm, 85);
    });

    test('바퀴 기록에는 쳐야 했던 코드 수가 남는다 (쉼과 결과 없는 칸까지 따져서)', () {
      final l = Looper('[C] [N.C.] [G] [Am]', loop: (0, 3));
      l.lap([res(good), null, null, null]);
      final s = l.c.passes.single.summary;
      expect(s.playable, 3);
      expect(s.judgedChords, 1);
      expect(s.observedEnough, isFalse);
    });

    test('쉼은 쳐야 하는 코드 수에서 뺀다', () {
      // 쉼 한 칸 + 코드 세 개. 코드 세 개가 다 맞으면 잘 친 바퀴예요.
      final l = Looper('[C] [N.C.] [G] [Am]', loop: (0, 3));
      final lap = [
        res(good),
        null,
        res(good, late: false),
        res(good, late: false),
      ];
      l.lap(lap);
      l.lap(lap);
      final next = l.next()!;
      expect(next.label, '이 구간을 92 BPM으로 올려서 연습', reason: next.reason);
    });

    test('다 들렸고 잘 친 바퀴 두 번은 그대로 빠르기를 올린다', () {
      final l = Looper(sheet, loop: (0, 3));
      final clean = [
        res(good),
        res(good, late: false),
        res(good, late: false),
        res(good, late: false),
      ];
      l.lap(clean);
      l.lap(clean);
      expect(l.next()!.label, '이 구간을 92 BPM으로 올려서 연습');
    });

    test('넷 가운데 셋이 판정되고 다 맞았으면 잘 친 바퀴로 본다', () {
      final l = Looper(sheet, loop: (0, 3));
      final lap = [res(good), res(good, late: false), res(unsure), res(good)];
      l.lap(lap);
      l.lap(lap);
      expect(l.next()!.label, '이 구간을 92 BPM으로 올려서 연습');
    });
  });

  group('연습 기록', () {
    PracticeController controller(String sheet) =>
        PracticeController(audio: FakeAudio(), steps: stepsOf(sheet));

    PassRecord passOf(List<StepResult> results, {double bpm = 100}) {
      final map = {for (final (i, r) in results.indexed) i: r};
      return PassRecord(
        from: 0,
        to: results.length - 1,
        bpm: bpm,
        results: map,
        summary: PracticeSummary.of(map.values, playable: results.length),
      );
    }

    test('예전에 많이 틀린 코드도 요즘 계속 맞으면 "더 연습하면 좋은 코드"에서 빠진다', () {
      final c = controller('[F]');
      final history = PracticeHistory();
      for (var i = 0; i < 30; i++) {
        history.addPass('s', c, passOf([res(wrong)]));
      }
      expect(history.weakChords().single.key, 'F');
      var needed = 0;
      while (history.weakChords().isNotEmpty && needed < 200) {
        history.addPass('s', c, passOf([res(good)]));
        needed++;
      }
      // 고치기 전에는 120번을 연달아 맞혀야 빠졌어요.
      expect(needed, lessThanOrEqualTo(40));
      expect(history.chords['F']!.tries, lessThanOrEqualTo(ChordStat.window));
    });

    test('자주 안 울리는 줄도 요즘 기록을 따라간다', () {
      final stat = ChordStat();
      for (var i = 0; i < 20; i++) {
        stat.add(good: false, bad: [1]);
      }
      expect(stat.worstString, 1);
      for (var i = 0; i < 40; i++) {
        stat.add(good: true);
      }
      expect(stat.worstString, isNull);
      expect(stat.rate, greaterThan(0.8));
    });

    test('한 곡을 구간 반복으로 오래 쳐도 다른 곡의 기록이 밀려나지 않는다', () {
      final c = controller('[C] [G] [Am] [F]');
      final history = PracticeHistory();
      final four = [res(good), res(good), res(good), res(good)];
      final other = history.addPass('다른 곡', c, passOf(four))!;
      for (var i = 0; i < 120; i++) {
        history.addPass('s', c, passOf(four));
      }
      // 고치기 전에는 50개를 넘으면 다른 곡의 기록부터 지워졌어요.
      expect(history.sessions.first, same(other));
      expect(
        history.sessions.where((s) => s.songId == 's').length,
        PracticeHistory.maxSessionsPerSong,
      );
      final again = history.addPass('다른 곡', c, passOf(four))!;
      expect(history.previousOf(again), same(other));
    });

    test('악보를 고쳐서 그 자리의 코드가 달라졌으면 지난번과 견주지 않는다', () {
      final history = PracticeHistory();
      final four = [res(good), res(good), res(good), res(good)];
      final before = history.addPass(
        's',
        controller('[C] [G] [Am] [F]'),
        passOf(four),
      )!;
      final same1 = history.addPass(
        's',
        controller('[C] [G] [Am] [F]'),
        passOf(four),
      )!;
      expect(history.previousOf(same1), same(before));

      // 둘째 코드를 G7으로 고친 악보
      final edited = history.addPass(
        's',
        controller('[C] [G7] [Am] [F]'),
        passOf(four),
      )!;
      expect(edited.sig, isNot(before.sig));
      expect(history.previousOf(edited), isNull);

      // 값은 실행할 때마다 같아야 저장한 기록과 견줄 수 있어요.
      expect(
        SessionRecord.signature(stepsOf('[C] [G]'), 0, 1),
        SessionRecord.signature(stepsOf('[C] [G]'), 0, 1),
      );
      expect(SessionRecord.fromJson(edited.toJson()).sig, edited.sig);
    });
  });

  group('치는 도중에 빠르기를 바꾼 바퀴', () {
    const sheet = '[C] [G] [Am] [F]';
    final clean = [
      res(good),
      res(good, late: false),
      res(good, late: false),
      res(good, late: false),
    ];

    test('마지막 박에서 80 → 100으로 바꾼 바퀴는 100 BPM으로 잘 친 바퀴로 세지 않는다', () {
      final l = Looper(sheet, loop: (0, 3));
      l.lap(clean, beforeStep: {4: () => l.c.setBpm(100)});
      l.lap(clean); // 처음부터 끝까지 100
      // 100으로 끝까지 친 건 한 바퀴뿐이에요.
      final next = l.next()!;
      expect(raises(next), isFalse, reason: next.label);
      expect(next.reason, contains('한 바퀴 더'));
    });

    test('80 → 100 → 80으로 바꿨다 돌아온 바퀴도 80 BPM으로 잘 친 바퀴로 세지 않는다', () {
      final l = Looper(sheet, loop: (0, 3));
      l.lap(
        clean,
        beforeStep: {2: () => l.c.setBpm(100), 3: () => l.c.setBpm(80)},
      );
      l.lap(clean); // 처음부터 끝까지 80
      expect(l.c.bpm, 80);
      final next = l.next()!;
      expect(raises(next), isFalse, reason: next.label);
    });

    test('그 뒤로 처음부터 끝까지 100으로 친 두 바퀴는 정상으로 센다', () {
      final l = Looper(sheet, loop: (0, 3));
      l.lap(clean, beforeStep: {4: () => l.c.setBpm(100)});
      l.lap(clean);
      l.lap(clean);
      expect(l.next()!.label, '이 구간을 112 BPM으로 올려서 연습');
    });

    test('섞인 바퀴는 표시가 남고, 같은 빠르기끼리 견줄 때 빠진다', () {
      final l = Looper(sheet, loop: (0, 3), bpm: 100);
      final history = PracticeHistory();
      SessionRecord record() {
        final r = history.addPass('s', l.c, l.c.newPasses.last)!;
        return r;
      }

      l.lap(clean); // 100으로 끝까지
      final first = record();
      l.lap(
        clean,
        duringCountIn: () => l.c.setBpm(80),
        beforeStep: {4: () => l.c.setBpm(100)},
      );
      final mixed = record(); // 80으로 시작해 마지막 박에서 100
      l.lap(clean); // 100으로 끝까지
      final later = record();

      expect(l.c.passes.map((p) => p.steady), [true, false, true]);
      expect(l.c.passes.map((p) => p.bpm), [100, 100, 100]);
      expect([first.steady, mixed.steady, later.steady], [true, false, true]);

      // 섞인 바퀴는 어느 기록과도 견주지 않아요.
      expect(history.previousOf(mixed), isNull);
      expect(mixed.sameTaskAs(first), isFalse);
      // 그 뒤에 100으로 끝까지 친 바퀴는 섞인 바퀴를 건너뛰고 앞의 100 기록과 견줘요.
      expect(history.previousOf(later), same(first));
      // 섞인 한 판만 보고 빠르기를 올리라고 하지 않아요.
      expect(CoachAdvice.forSession(mixed).suggestedBpm, isNull);
    });

    test('처음과 끝이 같아도 (80 → 100 → 80) 섞인 바퀴다', () {
      final l = Looper(sheet, loop: (0, 3));
      l.lap(
        clean,
        beforeStep: {2: () => l.c.setBpm(100), 3: () => l.c.setBpm(80)},
      );
      expect(l.c.passes.single.steady, isFalse);
      expect(l.c.passes.single.bpm, 80);
    });

    test('멈춘 채로 빠르기를 바꾸는 것은 섞인 것이 아니다', () {
      final l = Looper(sheet, loop: (0, 3));
      l.lap(clean);
      l.c.stop();
      l.c.setBpm(100);
      l.lap(clean);
      expect(l.c.passes.map((p) => (p.bpm, p.steady)), [
        (80, true),
        (100, true),
      ]);
    });

    test('저장했다 다시 읽어도 표시가 남고, 예전에 저장한 기록도 그대로 읽힌다', () async {
      // 이 기능이 생기기 전에 저장된 모양 (mixed, of 가 없어요)
      SharedPreferences.setMockInitialValues({
        'practice.history': jsonEncode({
          'chords': {
            'G': {'tries': 3, 'good': 2},
          },
          'sessions': [
            {
              'song': 's',
              'bpm': 100,
              'chords': 4,
              'good': 4,
              'strums': 8,
              'onTime': 8,
              'offset': 0,
              'from': 0,
              'to': 3,
            },
          ],
        }),
      });
      final history = await PracticeHistory.load();
      final old = history.sessions.single;
      expect(old.steady, isTrue);
      expect(old.playable, 0);
      expect(old.observedEnough, isTrue);
      expect(history.chords['G']!.tries, 3);

      final l = Looper(sheet, loop: (0, 3), bpm: 100);
      l.lap(
        clean,
        beforeStep: {2: () => l.c.setBpm(90), 3: () => l.c.setBpm(100)},
      );
      final mixed = history.addPass('s', l.c, l.c.newPasses.last)!;
      l.lap(clean);
      final steady = history.addPass('s', l.c, l.c.newPasses.last)!;
      expect(history.previousOf(mixed), isNull);
      // 옛 기록은 판정 방식이 달라서 (박자 점수를 내는 법이 바뀌었어요) 견주지 않아요.
      expect(old.rule, 1);
      expect(steady.rule, SessionRecord.currentRule);
      expect(history.previousOf(steady), isNull);
      l.lap(clean);
      final third = history.addPass('s', l.c, l.c.newPasses.last)!;
      expect(history.previousOf(third), same(steady));

      await history.save();
      final again = await PracticeHistory.load();
      expect(again.sessions.map((s) => s.steady), [true, false, true, true]);
      expect(again.sessions.map((s) => s.playable), [0, 4, 4, 4]);
      expect(again.sessions.map((s) => s.rule), [1, 2, 2, 2]);
      expect(again.previousOf(again.sessions.last), same(again.sessions[2]));
    });

    test('예비박에서만 바꾼 것은 섞인 바퀴가 아니다', () {
      final l = Looper(sheet, loop: (0, 3));
      l.lap(clean, duringCountIn: () => l.c.setBpm(100));
      l.lap(clean);
      expect(l.c.passes.map((p) => p.bpm), [100, 100]);
      expect(l.next()!.label, '이 구간을 112 BPM으로 올려서 연습');
    });
  });
}
