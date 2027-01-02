// 성장 기록: 이 기기의 연습 기록에서 곡이 얼마나 늘었는지와 지난 4주의 연습한 날을 읽어요.
import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/models/song.dart';
import 'package:korean_chord_app/practice/change_drill.dart';
import 'package:korean_chord_app/practice/daily_plan.dart';
import 'package:korean_chord_app/practice/daily_plan_sheet.dart';
import 'package:korean_chord_app/practice/growth.dart';
import 'package:korean_chord_app/practice/practice_coach.dart';
import 'package:korean_chord_app/practice/practice_day.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 코드 열 개 가운데 [good]개를 맞게 친 한 바퀴.
SessionRecord lap(
  double bpm,
  int good, {
  String song = 'a',
  int day = 0,
  int from = 0,
  int to = 9,
  bool complete = true,
  bool steady = true,
  int rule = SessionRecord.currentRule,
  int chords = 10,
}) => SessionRecord(
  songId: song,
  bpm: bpm,
  chords: chords,
  goodChords: good,
  strums: 40,
  onTime: 32,
  meanOffsetMs: 0,
  from: from,
  to: to,
  complete: complete,
  steady: steady,
  playable: 10,
  rule: rule,
  day: day,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PracticeDay.clock = DateTime.now;
  });
  tearDown(() => PracticeDay.clock = DateTime.now);

  group('곡이 얼마나 늘었는지', () {
    test('기록이 없는 곡은 말하지 않는다', () {
      expect(SongGrowth.of('a', []), isNull);
      expect(SongGrowth.of('a', [lap(80, 9, song: 'b')]), isNull);
    });

    test('잘 친 빠르기가 올랐으면 그것을 말한다', () {
      final g = SongGrowth.of('a', [
        lap(90, 5, day: 10), // 처음에는 90에서 절반만 맞았어요
        lap(70, 9, day: 10), // 70으로 낮춰서 잘 침
        lap(80, 10, day: 11),
        lap(90, 9, day: 12),
        lap(100, 6, day: 12), // 100은 아직
      ])!;
      expect(g.laps, 5);
      expect(g.days, 3);
      expect(g.firstBpm, 70);
      expect(g.bestBpm, 90);
      expect(g.fasterNow, isTrue);
      expect(g.text, '잘 친 빠르기가 70 → 90으로 올랐어요');
    });

    test('빠르기는 그대로여도 같은 빠르기에서 코드가 더 맞으면 그것을 말한다', () {
      final g = SongGrowth.of('a', [
        lap(80, 5),
        lap(80, 6),
        lap(80, 7),
        lap(80, 8),
      ])!;
      expect(g.fasterNow, isFalse);
      expect(g.bestBpm, isNull, reason: '아직 잘 친 바퀴가 없어요');
      expect(g.rateBpm, 80);
      expect(g.firstRate, closeTo(0.55, 1e-9), reason: '처음 두 바퀴의 평균');
      expect(g.lastRate, closeTo(0.75, 1e-9), reason: '최근 두 바퀴의 평균');
      expect(g.text, '빠르기 80에서 코드가 맞은 정도가 55% → 75%로 올랐어요');
    });

    test('바퀴가 많으면 처음 셋과 최근 셋을 견준다', () {
      final g = SongGrowth.of('a', [
        for (final good in [2, 4, 6, 6, 6, 6, 8, 8, 8]) lap(80, good),
      ])!;
      expect(g.firstRate, closeTo(0.4, 1e-9));
      expect(g.lastRate, closeTo(0.8, 1e-9));
    });

    test('다른 빠르기로 친 바퀴와는 코드 맞은 정도를 견주지 않는다', () {
      // 60에서 잘 치다가 90으로 올려서 덜 맞은 것은 나빠진 것이 아니에요.
      final g = SongGrowth.of('a', [lap(60, 7), lap(60, 8), lap(90, 5)])!;
      expect(g.rateBpm, isNull);
      expect(g.cleanerNow, isFalse);
      expect(g.text, '3바퀴 연습했어요');
    });

    test('조금 오른 것(5%p 안쪽)은 올랐다고 하지 않는다', () {
      final g = SongGrowth.of('a', [
        lap(80, 7, day: 3),
        lap(80, 7, day: 4),
        lap(80, 7, day: 4),
        lap(80, 8, day: 5),
      ])!;
      expect(g.lastRate! - g.firstRate!, closeTo(0.05, 1e-9));
      expect(g.cleanerNow, isTrue, reason: '딱 5%p는 쳐 줘요');
      final flat = SongGrowth.of('a', [
        for (final good in [7, 7, 7, 7]) lap(80, good, day: 3),
      ])!;
      expect(flat.cleanerNow, isFalse);
      expect(flat.text, '4바퀴 연습했어요');
      // 여섯 바퀴 가운데 마지막 한 바퀴만 하나 더 맞은 것 (3%p).
      final slight = SongGrowth.of('a', [
        for (final good in [7, 7, 7, 7, 7, 8]) lap(80, good),
      ])!;
      expect(slight.lastRate! - slight.firstRate!, closeTo(0.033, 0.001));
      expect(slight.cleanerNow, isFalse);
    });

    test('날짜를 모르는 옛 기록은 연습한 날로 세지 않는다', () {
      final g = SongGrowth.of('a', [
        lap(80, 7),
        lap(80, 7, day: 5),
        lap(80, 7, day: 6),
      ])!;
      expect(g.days, 2);
      expect(g.text, '2일 동안 3바퀴 연습했어요');
    });

    test('늘었다고 할 것이 없으면 연습한 양과 잘 친 가장 빠른 빠르기만 말한다', () {
      final g = SongGrowth.of('a', [
        lap(90, 9, day: 7),
        lap(90, 9, day: 8),
        lap(80, 10, day: 9), // 더 느리게 잘 친 것은 "올랐다"가 아니에요
      ])!;
      expect(g.firstBpm, 90);
      expect(g.bestBpm, 90);
      expect(g.fasterNow, isFalse);
      expect(g.text, '3일 동안 3바퀴 연습했어요 (잘 친 가장 빠른 빠르기 90)');
    });

    test('견줄 수 없는 바퀴는 빼고 본다', () {
      final g = SongGrowth.of('a', [
        lap(70, 9),
        lap(120, 10, complete: false), // 치다 만 것
        lap(120, 10, steady: false), // 도중에 빠르기를 바꾼 것
        lap(120, 10, rule: 1), // 옛 판정 방식
        lap(120, 3, chords: 3), // 코드를 거의 못 들은 것
        lap(120, 6, chords: 6), // 쳐야 했던 열 개 가운데 여섯만 들은 것
        lap(70, 9),
      ])!;
      expect(g.laps, 6, reason: '연습한 양에는 끝까지 친 것을 전부 넣어요 (치다 만 것만 빼요)');
      expect(g.bestBpm, 70);
      expect(g.fasterNow, isFalse);
    });

    test('바퀴가 가장 많은 범위 하나로만 말한다 (쉬운 구간만 빠르게 친 것은 빼요)', () {
      final g = SongGrowth.of('a', [
        lap(70, 9),
        lap(70, 9),
        lap(75, 9),
        lap(140, 10, from: 2, to: 3), // 두 칸짜리 구간
        lap(150, 10, from: 2, to: 3),
      ])!;
      expect(g.firstBpm, 70);
      expect(g.bestBpm, 75);
      // 바퀴 수가 같으면 더 최근에 친 범위예요.
      final tie = SongGrowth.of('a', [
        lap(70, 9),
        lap(140, 10, from: 2, to: 3),
      ])!;
      expect(tie.bestBpm, 140);
    });

    test('최근에 연습한 곡부터 고른다', () {
      final h = PracticeHistory(
        sessions: [
          lap(80, 9, song: 'a'),
          lap(80, 9, song: 'b'),
          lap(80, 9, song: 'c'),
          lap(80, 9, song: 'a'),
          lap(80, 9, song: 'd'),
        ],
      );
      expect([for (final g in SongGrowth.recent(h)) g.songId], ['d', 'a', 'c']);
      expect(
        [for (final g in SongGrowth.recent(h, count: 9)) g.songId],
        ['d', 'a', 'c', 'b'],
      );
      expect(SongGrowth.recent(h).firstWhere((g) => g.songId == 'a').laps, 2);
    });
  });

  group('지난 4주', () {
    test('곡 연습이든 전환 훈련이든 한 날을 센다', () {
      const today = 1000;
      final h = PracticeHistory(
        sessions: [
          lap(80, 9, day: today),
          lap(80, 9, day: today),
          lap(80, 9, day: today - 2),
          lap(80, 9, day: today - 28), // 4주보다 하루 앞
          lap(80, 9), // 날짜를 모르는 옛 기록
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
            day: today - 27,
          ),
        );
      final c = PracticeCalendar.of(h, drills, today: today);
      expect(c.days.length, 28);
      expect(c.practiced, 3);
      expect(c.days.last, isTrue, reason: '맨 뒤가 오늘');
      expect(c.days[25], isTrue, reason: '그저께');
      expect(c.days[26], isFalse, reason: '어제');
      expect(c.days.first, isTrue, reason: '27일 전의 전환 훈련');
    });
  });

  group('오늘의 연습 창', () {
    const song = Song(
      id: 'a',
      title: '아리랑',
      artist: '민요',
      originalKey: 'G',
      sheet: '[G]가 [C]나 [G]다 [D]라',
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

    testWidgets('기록이 없으면 지난 4주와 곡별 성장을 보여 주지 않는다', (tester) async {
      await openSheet(tester, (_, _) {});
      expect(find.textContaining('지난 4주'), findsNothing);
      expect(find.text('곡마다 얼마나 늘었는지'), findsNothing);
    });

    testWidgets('연습한 날을 칠하고, 곡이 얼마나 늘었는지 보여 주고, 누르면 그 곡을 연다', (tester) async {
      final today = PracticeDay.today();
      await PracticeHistory(
        sessions: [
          lap(70, 9, day: today - 3, to: 3),
          lap(90, 9, day: today, to: 3),
          // 목록에 없는 곡의 기록은 보여 주지 않아요.
          lap(90, 9, song: 'gone', day: today, to: 3),
        ],
      ).save();

      Song? opened;
      PlanItem? picked;
      await openSheet(tester, (s, i) {
        opened = s;
        picked = i;
      });
      expect(find.text('지난 4주 가운데 2일 연습했어요'), findsOneWidget);
      Color colorOf(int i) =>
          (tester
                      .widget<Container>(
                        find.byKey(ValueKey('calendar-day-$i')),
                      )
                      .decoration
                  as BoxDecoration)
              .color!;
      expect(colorOf(27), colorOf(24), reason: '오늘과 사흘 전');
      expect(colorOf(27), isNot(colorOf(26)), reason: '어제는 안 했어요');

      expect(find.text('곡마다 얼마나 늘었는지'), findsOneWidget);
      final line = find.textContaining('잘 친 빠르기가 70 → 90으로 올랐어요');
      expect(line, findsOneWidget);
      expect(find.textContaining('gone'), findsNothing);

      await tester.tap(line);
      await tester.pumpAndSettle();
      expect(opened?.id, 'a');
      expect(picked?.kind, PlanKind.song);
      expect(find.text('오늘의 연습'), findsNothing);
    });
  });
}
