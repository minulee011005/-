// 다섯 번째 검토에서 나온 문제들: 다시 생기지 않게 붙잡아 두는 테스트.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/data/admin_auth.dart';
import 'package:korean_chord_app/data/song_repository.dart';
import 'package:korean_chord_app/models/song.dart';
import 'package:korean_chord_app/practice/audio/practice_audio_base.dart';
import 'package:korean_chord_app/practice/change_drill.dart';
import 'package:korean_chord_app/practice/change_drill_sheet.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/daily_plan.dart';
import 'package:korean_chord_app/practice/growth.dart';
import 'package:korean_chord_app/practice/practice_bar.dart';
import 'package:korean_chord_app/practice/practice_coach.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/practice/practice_day.dart';
import 'package:korean_chord_app/screens/song_detail_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show FakeAudio, stepsOf;

const sheet = '# 후렴\n[G]가 [C]나 [G]다 [D]라 [G]마 [C]바';

const song = Song(
  id: 'a',
  title: '아리랑',
  artist: '',
  originalKey: 'G',
  sheet: sheet,
);

/// 브라우저처럼, 허락을 받을 때까지 마이크 켜기가 끝나지 않는 소리 장치.
class SlowMicAudio extends FakeAudio {
  final gate = Completer<void>();
  bool micOn = false;
  int started = 0, stopped = 0;

  @override
  Future<MicStatus> startMic() async {
    started++;
    if (micOn) return MicStatus.ok;
    await gate.future;
    micOn = true;
    return MicStatus.ok;
  }

  @override
  void stopMic() {
    stopped++;
    micOn = false;
  }
}

StepResult judged(ChordVerdict v) => StepResult()..chord = ChordJudgement(v);

/// 코드 두 개를 맞게 친 한 바퀴.
PassRecord pass({bool complete = true}) {
  final results = {0: judged(ChordVerdict.good), 1: judged(ChordVerdict.good)};
  return PassRecord(
    from: 0,
    to: 1,
    bpm: 90,
    results: results,
    summary: PracticeSummary.of(results.values),
    complete: complete,
  );
}

PracticeController controllerOf(WidgetTester tester) =>
    tester.widget<PracticeBar>(find.byType(PracticeBar)).controller;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AdminAuth.canEdit.value = true;
    PracticeDay.clock = DateTime.now;
  });
  tearDown(() => PracticeDay.clock = DateTime.now);

  group('오늘의 연습에서 곡을 열 때', () {
    testWidgets('카포가 있는 곡의 전환 훈련은 카포만큼 높은 소리를 듣는다', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SongDetailScreen(
            song: song.copyWith(capo: 2),
            repository: const LocalSongRepository(),
            practiceAudio: FakeAudio(),
            plan: const PlanItem(
              kind: PlanKind.drill,
              songId: 'a',
              title: '',
              reason: '',
              index: 3,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final panel = tester.widget<ChangeDrillPanel>(
        find.byType(ChangeDrillPanel),
      );
      expect(controllerOf(tester).soundShift, 2);
      expect(panel.soundShift, 2);
    });

    testWidgets('막힌 곳을 여러 번 열어도 빠르기가 열 때마다 내려가지 않는다', (tester) async {
      final steps = stepsOf(sheet);
      final h = PracticeHistory();
      final spot = (h.spots['a'] ??= {})[3] ??= SpotStat(
        steps[3].chord,
        steps[2].chord,
      );
      for (var i = 0; i < 4; i++) {
        spot.add(ChordVerdict.good, true);
      }
      await h.save();
      final seen = <double>[];
      for (var visit = 1; visit <= 3; visit++) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(visit),
            home: SongDetailScreen(
              song: song,
              repository: const LocalSongRepository(),
              practiceAudio: FakeAudio(),
              plan: const PlanItem(
                kind: PlanKind.spot,
                songId: 'a',
                title: '',
                reason: '',
                index: 3,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final c = controllerOf(tester);
        seen.add(c.bpm);
        expect(c.homeBpm, 90);
        expect(c.loop, isNotNull);
        // 나가면 그 빠르기가 저장돼요.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
      expect(seen, [70, 70, 70], reason: '처음 한 번만 원래 빠르기의 0.8배로 낮춰요');
    });
  });

  group('연습하다가 전환 훈련을 열 때', () {
    testWidgets('연습을 멈추고, 연습 결과 창이 훈련 창 위에 겹치지 않는다', (tester) async {
      final audio = FakeAudio();
      await tester.pumpWidget(
        MaterialApp(
          home: SongDetailScreen(
            song: song,
            repository: const LocalSongRepository(),
            practiceAudio: audio,
          ),
        ),
      );
      await tester.tap(find.byTooltip('연습 모드'));
      await tester.pumpAndSettle();
      final c = controllerOf(tester);
      await c.setMic(true);
      c.start();
      for (var b = 0; b <= 8; b++) {
        audio.onBeat!(b, b * 0.667);
      }
      c.results[0] = judged(ChordVerdict.good);
      await tester.pump();
      expect(c.running, isTrue);

      await tester.tap(find.byTooltip('연습 설정'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final button = find.text('이 곡의 전환 골라서 1분 훈련');
      await tester.ensureVisible(button);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.running, isFalse, reason: '고르는 동안 메트로놈이 돌지 않아요');
      expect(c.drillOpen, isTrue);
      expect(find.text('연습 결과'), findsNothing);

      await tester.tap(find.textContaining('G ↔ C', findRichText: true).first);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(ChangeDrillPanel), findsOneWidget);
      expect(find.text('연습 결과'), findsNothing);
      expect(find.text('시작').hitTestable(), findsOneWidget);
      expect(c.drillOpen, isTrue);

      // 훈련 창을 닫으면 다시 결과 창을 띄울 수 있는 상태로 돌아가요.
      Navigator.of(tester.element(find.byType(ChangeDrillPanel))).pop();
      await tester.pumpAndSettle();
      expect(c.drillOpen, isFalse);
      expect(find.text('연습 결과'), findsNothing, reason: '지나간 결과를 뒤늦게 띄우지 않아요');
    });

    testWidgets('전환 하나를 바로 열 때도 (결과 창의 "1분 훈련") 열려 있는 동안만 막는다', (tester) async {
      final c = PracticeController(audio: FakeAudio(), steps: stepsOf(sheet));
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showChangeDrillAt(context, c, 1),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      expect(c.drillOpen, isFalse);
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.byType(ChangeDrillPanel), findsOneWidget);
      expect(c.drillOpen, isTrue);
      Navigator.of(tester.element(find.byType(ChangeDrillPanel))).pop();
      await tester.pumpAndSettle();
      expect(c.drillOpen, isFalse);
    });

    testWidgets('고르는 창을 그냥 닫아도 막아 둔 것이 풀린다', (tester) async {
      final c = PracticeController(audio: FakeAudio(), steps: stepsOf(sheet));
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDrillPicker(context, c),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(c.drillOpen, isTrue);
      Navigator.of(tester.element(find.text('코드 바꾸기 훈련'))).pop();
      await tester.pumpAndSettle();
      expect(c.drillOpen, isFalse);
      expect(find.byType(ChangeDrillPanel), findsNothing);
    });
  });

  group('훈련 창', () {
    testWidgets('마이크를 허락받는 동안 시작을 또 눌러도 마이크를 한 번만 켠다', (tester) async {
      final audio = SlowMicAudio();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChangeDrillPanel(
                audio: audio,
                first: 'G',
                second: 'C',
                history: DrillHistory(),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('시작'));
      await tester.pump();
      if (find.text('시작').evaluate().isNotEmpty) {
        await tester.tap(find.text('시작'), warnIfMissed: false);
        await tester.pump();
      }
      audio.gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(audio.started, 1);
      expect(audio.stopped, 0);
      expect(find.text('어느 코드든 먼저 치면 시작해요'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      expect(audio.stopped, 1, reason: '나가면 켠 마이크를 꺼요');
    });

    test('한 번도 바꾸지 않은 훈련은 "바꾼 것을 듣지 못했어요"라고 한다', () {
      DrillReport report(int changes, int unclear) => DrillReport(
        result: DrillResult(
          changes: changes,
          clean: changes,
          unclear: unclear,
          seconds: 60,
        ),
        first: 'G',
        second: 'C',
        counted: [changes, 0],
        missed: [unclear, 0],
        best: null,
      );
      expect(report(0, 0).changedAny, isFalse);
      expect(report(0, 0).advice, contains('코드를 바꾼 것을 듣지 못했어요'));
      // 바꾸긴 했는데 제대로 안 울린 것은 "못 들었다"가 아니에요.
      expect(report(0, 2).changedAny, isTrue);
      expect(report(0, 2).advice, isNot(contains('듣지 못했어요')));
      expect(report(3, 0).changedAny, isTrue);
    });
  });

  group('연습한 날', () {
    test('한 곡을 하루에 40바퀴 넘게 쳐도 그 전의 날들을 잊지 않는다', () {
      final c = PracticeController(audio: FakeAudio(), steps: stepsOf(sheet));
      addTearDown(c.dispose);
      final h = PracticeHistory();
      final today = PracticeDay.of(DateTime(2027, 1, 10, 12));
      for (var ago = 4; ago >= 0; ago--) {
        PracticeDay.clock = () => DateTime(2027, 1, 10 - ago, 12);
        for (var i = 0; i < (ago == 0 ? 45 : 10); i++) {
          h.addPass('a', c, pass());
        }
      }
      expect(
        h.sessions.length,
        PracticeHistory.maxSessionsPerSong,
        reason: '바퀴마다의 기록은 40개만 남아요',
      );
      expect(h.sessions.every((s) => s.day == today), isTrue);

      final plan = DailyPlan.build(
        history: h,
        drills: DrillHistory(),
        songs: [PlanSong(id: 'a', title: '아리랑', steps: stepsOf(sheet))],
        today: today,
      );
      expect(plan.streak, 5);
      expect(plan.lapsToday, 45);
      final calendar = PracticeCalendar.of(h, DrillHistory(), today: today);
      expect(calendar.practiced, 5);
    });

    test('치다 만 것은 바퀴로 세지 않지만 연습한 날로는 센다', () {
      final c = PracticeController(audio: FakeAudio(), steps: stepsOf(sheet));
      addTearDown(c.dispose);
      PracticeDay.clock = () => DateTime(2027, 1, 10, 12);
      final today = PracticeDay.today();
      final h = PracticeHistory()..addPass('a', c, pass(complete: false));
      expect(h.days, {today: 0});
      final plan = DailyPlan.build(
        history: h,
        drills: DrillHistory(),
        songs: const [],
        today: today,
      );
      expect(plan.practicedToday, isTrue);
      expect(plan.lapsToday, 0);
      expect(plan.todayText, isNull);
      expect(SongGrowth.of('a', h.sessions)!.laps, 0);
      expect(SongGrowth.of('a', h.sessions)!.text, '아직 끝까지 친 바퀴가 없어요');

      h.addPass('a', c, pass());
      expect(h.days, {today: 1});
    });

    test('연습한 날은 최근 120일만 남기고, 저장했다가 다시 읽는다', () async {
      final h = PracticeHistory(
        days: {for (var d = 1; d <= PracticeHistory.maxDays; d++) d: 1},
      );
      final c = PracticeController(audio: FakeAudio(), steps: stepsOf(sheet));
      addTearDown(c.dispose);
      PracticeDay.clock = () => DateTime(2027, 1, 10, 12);
      final today = PracticeDay.today();
      h.addPass('a', c, pass());
      expect(h.days.length, PracticeHistory.maxDays);
      expect(h.days.containsKey(1), isFalse, reason: '가장 오래된 날이 빠져요');
      expect(h.days[today], 1);

      await h.save();
      final loaded = await PracticeHistory.load();
      expect(loaded.days, h.days);
      expect(loaded.sessions.length, 1);
    });

    test('날짜가 없던 때에 저장한 기록도 그대로 읽는다', () async {
      SharedPreferences.setMockInitialValues({
        'practice.history': jsonEncode({
          'chords': <String, Object?>{},
          'spots': <String, Object?>{},
          'sessions': [
            {'song': 'a', 'bpm': 90, 'chords': 6, 'good': 5, 'rule': 2},
          ],
        }),
      });
      final loaded = await PracticeHistory.load();
      expect(loaded.sessions.length, 1);
      expect(loaded.days, isEmpty);
    });

    test('전환 훈련도 날마다 따로 세어서, 같은 전환을 30번 넘게 해도 잊지 않는다', () async {
      final drills = DrillHistory();
      for (var day = 100; day < 105; day++) {
        for (var i = 0; i < (day == 104 ? 35 : 2); i++) {
          drills.add(
            'G',
            'C',
            DrillResult(
              changes: 20,
              clean: 20,
              unclear: 0,
              seconds: 60,
              day: day,
            ),
          );
        }
      }
      expect(drills.of('G', 'C').length, DrillHistory.kept);
      expect(drills.of('G', 'C').every((r) => r.day == 104), isTrue);
      expect(drills.days, {100: 2, 101: 2, 102: 2, 103: 2, 104: 35});

      final plan = DailyPlan.build(
        history: PracticeHistory(),
        drills: drills,
        songs: const [],
        today: 104,
      );
      expect(plan.streak, 5);
      expect(plan.drillsToday, 35);

      await drills.save();
      final loaded = await DrillHistory.load();
      expect(loaded.days, drills.days);
      expect(loaded.of('G', 'C').length, DrillHistory.kept);
      expect(loaded.results.keys, ['C|G'], reason: '날짜 칸이 전환으로 읽히면 안 돼요');
    });

    test('훈련한 날도 최근 120일만 남긴다', () {
      final drills = DrillHistory();
      for (var day = 1; day <= DrillHistory.maxDays + 1; day++) {
        drills.add(
          'G',
          'C',
          DrillResult(
            changes: 20,
            clean: 20,
            unclear: 0,
            seconds: 60,
            day: day,
          ),
        );
      }
      expect(drills.days.length, DrillHistory.maxDays);
      expect(drills.days.containsKey(1), isFalse);
      expect(drills.days.containsKey(DrillHistory.maxDays + 1), isTrue);
    });

    test('전환 기록 하나가 망가져 있어도 나머지는 살린다', () async {
      SharedPreferences.setMockInitialValues({
        'practice.drills': jsonEncode({
          'C|G': [
            {'n': 24, 'clean': 20, 's': 60, 'day': 7},
          ],
          'Am|F': '망가진 값',
          '#days': {'7': 1},
        }),
      });
      final loaded = await DrillHistory.load();
      expect(loaded.of('G', 'C').single.changes, 24);
      expect(loaded.of('Am', 'F'), isEmpty);
      expect(loaded.days, {7: 1});
    });
  });

  group('성장 기록', () {
    SessionRecord lap(double bpm, {int from = 0, int to = 5}) => SessionRecord(
      songId: 'a',
      bpm: bpm,
      chords: 10,
      goodChords: 10,
      strums: 40,
      onTime: 32,
      meanOffsetMs: 0,
      from: from,
      to: to,
      playable: 10,
    );

    test('구간만 되풀이한 기록은 곡 전체가 는 것처럼 말하지 않는다', () {
      final loop = [lap(70, from: 2, to: 4), lap(90, from: 2, to: 4)];
      expect(
        SongGrowth.of('a', loop, length: 6)!.text,
        '자주 친 구간에서 잘 친 빠르기가 70 → 90으로 올랐어요',
      );
      // 곡 전체를 친 기록이면 그냥 말해요.
      expect(
        SongGrowth.of('a', [lap(70), lap(90)], length: 6)!.text,
        '잘 친 빠르기가 70 → 90으로 올랐어요',
      );
      // 처음부터 치다가 중간에서 끝나는 구간도 곡 전체가 아니에요.
      expect(
        SongGrowth.of('a', [
          lap(70, to: 3),
          lap(90, to: 3),
        ], length: 6)!.section,
        isTrue,
      );
      // 곡의 길이를 모르면 가리지 않아요.
      expect(SongGrowth.of('a', loop)!.section, isFalse);
      // 곡마다 길이를 넘겨주면 그 곡에 맞춰 가려요.
      final h = PracticeHistory(sessions: loop);
      expect(SongGrowth.recent(h, lengths: {'a': 6}).single.section, isTrue);
      expect(SongGrowth.recent(h, lengths: {'a': 5}).single.section, isTrue);
      expect(SongGrowth.recent(h, lengths: {'b': 6}).single.section, isFalse);
    });
  });
}
