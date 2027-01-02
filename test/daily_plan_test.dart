// 오늘의 연습: 연습 기록에서 오늘 하면 좋은 것 두세 가지를 골라요.
import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/data/song_repository.dart';
import 'package:korean_chord_app/models/song.dart';
import 'package:korean_chord_app/practice/audio/practice_audio_base.dart';
import 'package:korean_chord_app/practice/change_drill.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/daily_plan.dart';
import 'package:korean_chord_app/practice/daily_plan_sheet.dart';
import 'package:korean_chord_app/practice/practice_coach.dart';
import 'package:korean_chord_app/practice/practice_day.dart';
import 'package:korean_chord_app/screens/song_detail_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show FakeAudio, stepsOf;

const sheet = '# 후렴\n[G]가 [C]나 [G]다 [D]라 [G]마 [C]바';

PlanSong planSong(String id, String title, [String text = sheet]) =>
    PlanSong(id: id, title: title, steps: stepsOf(text));

SessionRecord session(String song, int day) => SessionRecord(
  songId: song,
  bpm: 90,
  chords: 6,
  goodChords: 5,
  strums: 24,
  onTime: 20,
  meanOffsetMs: 0,
  from: 0,
  to: 5,
  day: day,
);

/// [song]의 [index]번 칸에서 코드를 늦게 바꾼 기록을 [times]번 쌓아요.
void addLate(PracticeHistory h, String song, int index, {int times = 4}) {
  final steps = stepsOf(sheet);
  final spot = (h.spots[song] ??= {})[index] ??= SpotStat(
    steps[index].chord,
    index == 0 ? null : steps[index - 1].chord,
  );
  for (var i = 0; i < times; i++) {
    spot.add(ChordVerdict.good, true);
  }
}

const drill = DrillResult(changes: 24, clean: 20, unclear: 0, seconds: 60);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PracticeDay.clock = DateTime.now;
  });
  tearDown(() => PracticeDay.clock = DateTime.now);

  group('연습한 날', () {
    test('기기의 날짜로 센다 (자정에 바뀐다)', () {
      final a = PracticeDay.of(DateTime(2027, 1, 2, 23, 59));
      final b = PracticeDay.of(DateTime(2027, 1, 3, 0, 1));
      expect(b - a, 1);
      expect(PracticeDay.of(DateTime(2027, 1, 2, 0, 1)), a);
      PracticeDay.clock = () => DateTime(2027, 1, 3, 8);
      expect(PracticeDay.today(), b);
    });

    test('이어서 연습한 날 수', () {
      expect(PracticeDay.streak({}, 100), 0);
      expect(PracticeDay.streak({100}, 100), 1);
      expect(PracticeDay.streak({98, 99, 100}, 100), 3);
      // 오늘은 아직인데 어제까지 했으면 아직 끊긴 것이 아니에요.
      expect(PracticeDay.streak({98, 99}, 100), 2);
      // 그저께까지만 했으면 끊겼어요.
      expect(PracticeDay.streak({97, 98}, 100), 0);
      // 중간에 하루 빠졌으면 그 뒤부터.
      expect(PracticeDay.streak({95, 96, 98, 99, 100}, 100), 3);
    });

    test('연습 기록과 훈련 기록에 그날이 남는다', () async {
      PracticeDay.clock = () => DateTime(2027, 1, 2, 21);
      final day = PracticeDay.today();
      final h = PracticeHistory(sessions: [session('a', day)]);
      await h.save();
      expect((await PracticeHistory.load()).sessions.single.day, day);
      // 날짜가 없는 옛 기록은 0으로 읽어요.
      expect(SessionRecord.fromJson({'song': 'a'}).day, 0);
    });
  });

  group('오늘의 연습 고르기', () {
    test('기록이 없으면 권할 것도 없다', () {
      final plan = DailyPlan.build(
        history: PracticeHistory(),
        drills: DrillHistory(),
        songs: [planSong('a', '아리랑')],
        today: 100,
      );
      expect(plan.items, isEmpty);
      expect(plan.streak, 0);
      expect(plan.streakText, isNull);
      expect(plan.todayText, isNull);
    });

    test('자주 막히는 전환: 번갈아 치는 훈련 → 그 자리만 반복 → 곡 전체', () {
      final h = PracticeHistory(sessions: [session('a', 99)]);
      addLate(h, 'a', 3); // G → D
      final plan = DailyPlan.build(
        history: h,
        drills: DrillHistory(),
        songs: [planSong('a', '아리랑')],
        today: 100,
      );
      expect(
        [for (final i in plan.items) i.kind],
        [PlanKind.drill, PlanKind.spot, PlanKind.song],
      );
      expect(plan.items[0].title, 'G ↔ D 바꾸기 1분 훈련');
      expect(plan.items[0].index, 3);
      expect(plan.items[0].reason, contains('〈아리랑〉에서 자주 막히는 전환'));
      expect(plan.items[1].title, '〈아리랑〉 후렴 G → D만 느리게 반복');
      expect(plan.items[1].reason, '바꾼 4번 가운데 4번 늦음');
      expect(plan.items[2].title, '〈아리랑〉 처음부터 끝까지');
      expect(plan.items[2].reason, contains('막힌 곳을 연습한 다음'));
      expect(plan.items.every((i) => i.songId == 'a'), isTrue);
    });

    test('그 전환을 훈련한 기록이 있으면 지난 최고 기록을 알려 준다', () {
      final h = PracticeHistory(sessions: [session('a', 99)]);
      addLate(h, 'a', 3);
      final drills = DrillHistory()..add('D', 'G', drill);
      final plan = DailyPlan.build(
        history: h,
        drills: drills,
        songs: [planSong('a', '아리랑')],
        today: 100,
      );
      expect(plan.items.first.reason, '지난 최고 기록은 1분에 24번이에요.');
    });

    test('오늘 이미 훈련한 전환은 다시 권하지 않는다', () {
      final h = PracticeHistory(sessions: [session('a', 99)]);
      addLate(h, 'a', 3);
      final drills = DrillHistory()
        ..add(
          'G',
          'D',
          const DrillResult(
            changes: 24,
            clean: 20,
            unclear: 0,
            seconds: 60,
            day: 100,
          ),
        );
      final plan = DailyPlan.build(
        history: h,
        drills: drills,
        songs: [planSong('a', '아리랑')],
        today: 100,
      );
      expect(
        [for (final i in plan.items) i.kind],
        [PlanKind.spot, PlanKind.song],
      );
      expect(plan.drillsToday, 1);
      expect(plan.todayText, '오늘 한 것: 전환 훈련 1번');
    });

    test('소리로 가를 수 없는 전환이나 곡의 첫 칸은 훈련으로 권하지 않는다', () {
      const text = '[C]가 [Cmaj7]나 [C]다 [Cmaj7]라';
      final h = PracticeHistory(sessions: [session('a', 99)]);
      final spot = (h.spots['a'] ??= {})[1] = SpotStat('Cmaj7', 'C');
      for (var i = 0; i < 4; i++) {
        spot.add(ChordVerdict.good, true);
      }
      final plan = DailyPlan.build(
        history: h,
        drills: DrillHistory(),
        songs: [planSong('a', '아리랑', text)],
        today: 100,
      );
      expect(plan.items.first.kind, PlanKind.spot);
    });

    test('막히는 곳이 없으면 마지막으로 연습한 곡만 권한다', () {
      final h = PracticeHistory(sessions: [session('a', 98), session('b', 99)]);
      final plan = DailyPlan.build(
        history: h,
        drills: DrillHistory(),
        songs: [planSong('a', '아리랑'), planSong('b', '도라지')],
        today: 100,
      );
      expect(plan.items.single.kind, PlanKind.song);
      expect(plan.items.single.title, '〈도라지〉 처음부터 끝까지');
      expect(plan.items.single.reason, contains('마지막으로 연습한 곡'));
    });

    test('가장 최근에 연습한 곡의 막힌 곳부터 본다', () {
      final h = PracticeHistory(sessions: [session('a', 98), session('b', 99)]);
      addLate(h, 'a', 3);
      addLate(h, 'b', 1);
      final plan = DailyPlan.build(
        history: h,
        drills: DrillHistory(),
        songs: [planSong('a', '아리랑'), planSong('b', '도라지')],
        today: 100,
      );
      expect(plan.items[1].title, '〈도라지〉 후렴 G → C만 느리게 반복');
    });

    test('목록에서 지워진 곡의 기록은 쓰지 않는다', () {
      final h = PracticeHistory(
        sessions: [session('a', 98), session('gone', 99)],
      );
      addLate(h, 'gone', 3);
      final plan = DailyPlan.build(
        history: h,
        drills: DrillHistory(),
        songs: [planSong('a', '아리랑')],
        today: 100,
      );
      expect(plan.items.single.title, '〈아리랑〉 처음부터 끝까지');
    });

    test('악보를 고쳐서 그 자리의 코드가 달라졌으면 막힌 곳으로 보지 않는다', () {
      final h = PracticeHistory(sessions: [session('a', 99)]);
      addLate(h, 'a', 3);
      final plan = DailyPlan.build(
        history: h,
        drills: DrillHistory(),
        songs: [planSong('a', '아리랑', '[G]가 [C]나 [G]다 [Em]라 [G]마 [C]바')],
        today: 100,
      );
      expect(plan.items.single.kind, PlanKind.song);
    });

    test('이어서 연습한 날과 오늘 한 것', () {
      final h = PracticeHistory(
        sessions: [
          session('a', 98),
          session('a', 99),
          session('a', 100),
          session('a', 100),
          // 날짜가 없는 옛 기록은 세지 않아요.
          session('a', 0),
        ],
      );
      final drills = DrillHistory()
        ..add(
          'G',
          'C',
          const DrillResult(
            changes: 20,
            clean: 20,
            unclear: 0,
            seconds: 60,
            day: 97,
          ),
        );
      var plan = DailyPlan.build(
        history: h,
        drills: drills,
        songs: [planSong('a', '아리랑')],
        today: 100,
      );
      expect(plan.streak, 4, reason: '훈련만 한 날(97)도 연습한 날이에요');
      expect(plan.practicedToday, isTrue);
      expect(plan.streakText, '4일째 이어서 연습하고 있어요');
      expect(plan.todayText, '오늘 한 것: 연습 2바퀴');

      plan = DailyPlan.build(
        history: h,
        drills: drills,
        songs: [planSong('a', '아리랑')],
        today: 101,
      );
      expect(plan.practicedToday, isFalse);
      expect(plan.streakText, '어제까지 4일 이어서 했어요. 오늘 하면 5일째예요');
      expect(plan.todayText, isNull);

      plan = DailyPlan.build(
        history: h,
        drills: drills,
        songs: [planSong('a', '아리랑')],
        today: 103,
      );
      expect(plan.streak, 0);
      expect(plan.streakText, isNull);
    });
  });

  group('훈련 기록 한 줄', () {
    test('처음과 가장 최근을 1분에 몇 번꼴인지로 견준다', () {
      expect(drillTrend([drill]), '1분에 24번꼴 (1번 훈련)');
      expect(
        drillTrend([
          const DrillResult(changes: 9, clean: 9, unclear: 0, seconds: 30),
          drill,
          const DrillResult(changes: 30, clean: 28, unclear: 0, seconds: 60),
        ]),
        '1분에 18번꼴 → 30번꼴 (3번 훈련)',
      );
      expect(drillTrend([]), '');
    });
  });

  group('화면', () {
    const song = Song(
      id: 'a',
      title: '아리랑',
      artist: '민요',
      originalKey: 'G',
      sheet: sheet,
    );

    Future<void> openSheet(
      WidgetTester tester,
      void Function(Song, PlanItem) onOpen,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showTodaySheet(context, songs: [song], onOpen: onOpen),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }

    testWidgets('기록이 없으면 어떻게 시작하는지 알려 준다', (tester) async {
      await openSheet(tester, (_, _) {});
      expect(find.text('오늘의 연습'), findsOneWidget);
      expect(find.textContaining('곡을 연습한 기록이 아직 없어요'), findsOneWidget);
    });

    testWidgets('권하는 연습을 누르면 그 곡과 연습을 넘겨준다', (tester) async {
      final today = PracticeDay.today();
      final h = PracticeHistory(sessions: [session('a', today - 1)]);
      addLate(h, 'a', 3);
      await h.save();
      final drills = DrillHistory()..add('G', 'C', drill);
      await drills.save();

      Song? opened;
      PlanItem? picked;
      await openSheet(tester, (s, i) {
        opened = s;
        picked = i;
      });
      expect(find.text('1. G ↔ D 바꾸기 1분 훈련'), findsOneWidget);
      expect(find.text('2. 〈아리랑〉 후렴 G → D만 느리게 반복'), findsOneWidget);
      expect(find.text('3. 〈아리랑〉 처음부터 끝까지'), findsOneWidget);
      expect(find.textContaining('어제까지 1일 이어서 했어요'), findsOneWidget);
      expect(find.text('코드 바꾸기 기록'), findsOneWidget);
      expect(find.textContaining('1분에 24번꼴 (1번 훈련)'), findsOneWidget);

      await tester.tap(find.text('2. 〈아리랑〉 후렴 G → D만 느리게 반복'));
      await tester.pumpAndSettle();
      expect(opened?.id, 'a');
      expect(picked?.kind, PlanKind.spot);
      expect(find.text('오늘의 연습'), findsNothing);
    });

    Future<void> openSong(WidgetTester tester, PlanItem plan) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SongDetailScreen(
            song: song,
            repository: const LocalSongRepository(),
            practiceAudio: FakeAudio(),
            plan: plan,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('막힌 곳을 골라 들어오면 연습 모드가 켜지고 그 자리가 느리게 잡혀 있다', (tester) async {
      final h = PracticeHistory(sessions: [session('a', 1)]);
      addLate(h, 'a', 3);
      await h.save();
      await openSong(
        tester,
        const PlanItem(
          kind: PlanKind.spot,
          songId: 'a',
          title: '',
          reason: '',
          index: 3,
        ),
      );
      expect(find.text('연습 시작'), findsOneWidget);
      // 90 BPM의 0.8배를 5 단위로: 70 BPM. 구간은 G → D (3~4번째 코드).
      expect(find.text('70 BPM'), findsOneWidget);
      expect(find.textContaining('(3/6)'), findsOneWidget);
    });

    testWidgets('전환 훈련을 골라 들어오면 훈련 창이 열려 있다', (tester) async {
      await openSong(
        tester,
        const PlanItem(
          kind: PlanKind.drill,
          songId: 'a',
          title: '',
          reason: '',
          index: 3,
        ),
      );
      expect(find.text('코드 바꾸기 훈련'), findsOneWidget);
      expect(find.text('G ↔ D'), findsOneWidget);
      expect(find.text('시작'), findsOneWidget);
    });

    testWidgets('곡 전체를 골라 들어오면 연습 모드가 처음부터 준비돼 있다', (tester) async {
      await openSong(
        tester,
        const PlanItem(kind: PlanKind.song, songId: 'a', title: '', reason: ''),
      );
      expect(find.text('연습 시작'), findsOneWidget);
      expect(find.textContaining('(1/6)'), findsOneWidget);
      expect(find.text('코드 바꾸기 훈련'), findsNothing);
    });

    testWidgets('마이크를 못 쓰는 기기에서도 곡 화면은 열린다', (tester) async {
      await openSong(
        tester,
        const PlanItem(
          kind: PlanKind.drill,
          songId: 'a',
          title: '',
          reason: '',
          index: 99,
        ),
      );
      expect(find.text('연습 시작'), findsOneWidget);
      expect(MicStatus.values, isNotEmpty);
    });
  });
}
