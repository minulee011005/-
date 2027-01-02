// 코드 전환 훈련 창: 결과를 말로 풀기, 곡에서 전환 고르기, 화면 흐름.
import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/audio/practice_audio_base.dart';
import 'package:korean_chord_app/practice/change_drill.dart';
import 'package:korean_chord_app/practice/change_drill_sheet.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'change_drill_test.dart' show CountingAudio, played;
import 'practice_test.dart' show FakeAudio, stepsOf;

DrillReport report({
  int changes = 20,
  int clean = 20,
  int unclear = 0,
  int seconds = 60,
  List<int> counted = const [10, 10],
  List<int> missed = const [0, 0],
  int? best,
}) => DrillReport(
  result: DrillResult(
    changes: changes,
    clean: clean,
    unclear: unclear,
    seconds: seconds,
  ),
  first: 'G',
  second: 'C',
  counted: counted,
  missed: missed,
  best: best == null
      ? null
      : DrillResult(changes: best, clean: best, unclear: 0, seconds: seconds),
);

/// 마이크를 쓸 수 없는 기기.
class NoMicAudio extends FakeAudio {
  @override
  bool get canListen => false;
}

Future<void> pumpPanel(
  WidgetTester tester,
  PracticeAudio audio, {
  DrillHistory? history,
  bool micAlreadyOn = false,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: ChangeDrillPanel(
          audio: audio,
          first: 'G',
          second: 'C',
          history: history ?? DrillHistory(),
          micAlreadyOn: micAlreadyOn,
        ),
      ),
    ),
  ),
);

/// 가짜 소리 장치의 시각과 화면의 시각을 같이 [seconds]초 흘려요.
Future<void> play(WidgetTester tester, FakeAudio audio, double seconds) async {
  for (var t = 0.0; t < seconds; t += 0.03) {
    audio.now += 0.03;
    await tester.pump(const Duration(milliseconds: 30));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('결과를 말로', () {
    test('1분 훈련과 30초 훈련의 제목', () {
      expect(report(changes: 24).headline, '1분에 24번 바꿨어요');
      expect(
        report(changes: 14, seconds: 30).headline,
        '30초에 14번 바꿨어요 (1분이면 28번꼴)',
      );
    });

    test('지난 기록과 견준다', () {
      expect(report().versus, '이 전환의 첫 기록이에요.');
      expect(report(changes: 20, best: 18).versus, '최고 기록이에요! (전에는 18번)');
      expect(report(changes: 20, best: 18).isBest, isTrue);
      expect(report(changes: 20, best: 20).versus, '최고 기록과 같아요 (20번).');
      expect(report(changes: 20, best: 20).isBest, isFalse);
      expect(report(changes: 20, best: 26).versus, '최고 기록은 26번이에요.');
      expect(report().isBest, isFalse);
    });

    test('줄이 다 울린 횟수와 세지 않은 것을 알려 준다', () {
      expect(report(changes: 20, clean: 20).details, ['전부 줄이 다 울렸어요.']);
      expect(report(changes: 20, clean: 15).details, ['그중 15번은 줄이 다 울렸어요.']);
      expect(
        report(changes: 10, clean: 10, unclear: 4, missed: [1, 3]).details.last,
        '제대로 안 울린 채 넘어간 것이 4번 있어요 (G 1번, C 3번). 이건 세지 않았어요.',
      );
      expect(
        report(changes: 10, clean: 10, unclear: 2, missed: [0, 2]).details.last,
        contains('(C 2번)'),
      );
      expect(report(changes: 0, clean: 0).details, isEmpty);
    });

    test('세지 않은 것이 있으면 "전부 울렸다"고 하지 않는다', () {
      final details = report(
        changes: 14,
        clean: 14,
        unclear: 15,
        missed: [0, 15],
      ).details;
      expect(details.first, '센 14번은 줄이 다 울렸어요.');
      expect(details.any((d) => d.contains('전부')), isFalse);
      expect(details.last, contains('제대로 안 울린 채 넘어간 것이 15번'));
      // 센 것 가운데도 덜 울린 것이 있으면 원래 말 그대로.
      expect(
        report(changes: 14, clean: 9, unclear: 3, missed: [3, 0]).details.first,
        '그중 9번은 줄이 다 울렸어요.',
      );
    });

    test('자주 안 울린 코드가 있으면 빠르기보다 그것을 먼저 말한다', () {
      final r = report(
        changes: 34,
        clean: 34,
        unclear: 12,
        counted: [26, 8],
        missed: [0, 12],
      );
      expect(r.weakChord, 'C');
      expect(r.advice, contains('C 코드가 자주 제대로 안 울렸어요'));
      // 세 번도 안 바꿨거나, 절반이 안 되면 약점이라고 하지 않아요.
      expect(report(counted: [1, 0], missed: [0, 2]).weakChord, isNull);
      expect(report(counted: [10, 7], missed: [0, 3]).weakChord, isNull);
      // 둘 다 자주 안 울렸으면 더 심한 쪽.
      expect(report(counted: [2, 1], missed: [3, 5]).weakChord, 'C');
      expect(report(counted: [1, 2], missed: [5, 3]).weakChord, 'G');
    });

    test('빠르기에 따라 다음 목표를 말한다', () {
      expect(report(changes: 12).advice, contains('먼저 1분에 30번'));
      expect(report(changes: 30).advice, contains('1분에 60번이 되면'));
      expect(report(changes: 59).advice, contains('1분에 60번이 되면'));
      expect(report(changes: 60).advice, contains('넉넉해요'));
      // 30초에 30번이면 1분에 60번꼴이에요.
      expect(report(changes: 30, seconds: 30).advice, contains('넉넉해요'));
      expect(
        report(changes: 0, clean: 0).advice,
        contains('코드를 바꾼 것을 듣지 못했어요'),
      );
    });
  });

  group('곡에서 전환 고르기', () {
    test('어느 방향이든 같은 전환으로 세고, 자주 나오는 것부터', () {
      final pairs = DrillPair.inSong([
        'G', 'C', 'G', 'D', 'G', 'C', 'Em', null, 'C', 'C', 'Cmaj7', //
      ]);
      expect(
        [for (final p in pairs) ('${p.first}-${p.second}', p.times)],
        [('G-C', 3), ('G-D', 2), ('C-Em', 1)],
        reason: '쉬는 칸을 사이에 둔 것, 같은 코드, 소리로 못 가르는 짝(C-Cmaj7)은 빼요',
      );
      // 뒤에 처음 나오는 전환이라도 더 자주 나오면 앞에 와요.
      expect(
        [
          for (final p in DrillPair.inSong(['G', 'C', 'Am', 'F', 'Am', 'F']))
            ('${p.first}-${p.second}', p.times),
        ],
        [('Am-F', 3), ('G-C', 1), ('C-Am', 1)],
      );
      expect(DrillPair.inSong(['G']), isEmpty);
      expect(DrillPair.inSong([]), isEmpty);
    });
  });

  group('화면', () {
    testWidgets('시작 전: 설명과 길이 고르기, 지난 최고 기록', (tester) async {
      final history = DrillHistory()
        ..add(
          'C',
          'G',
          const DrillResult(changes: 22, clean: 20, unclear: 0, seconds: 60),
        );
      await pumpPanel(tester, FakeAudio(), history: history);
      expect(find.text('G ↔ C'), findsOneWidget);
      expect(find.text('최고 기록 22번'), findsOneWidget);
      // 30초로 한 기록은 아직 없어요.
      await tester.tap(find.text('30초'));
      await tester.pump();
      expect(find.text('아직 기록이 없어요'), findsOneWidget);
      expect(find.text('시작'), findsOneWidget);
    });

    testWidgets('마이크를 못 쓰는 기기에서는 시작할 수 없다', (tester) async {
      await pumpPanel(tester, NoMicAudio());
      expect(find.text('이 기기에서는 아직 쓸 수 없어요'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
    });

    testWidgets('마이크를 허락하지 않으면 까닭을 보여 주고 시작 전으로 돌아온다', (tester) async {
      final audio = CountingAudio()..status = MicStatus.denied;
      await pumpPanel(tester, audio);
      await tester.tap(find.text('시작'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('마이크를 쓸 수 없어요'), findsOneWidget);
      expect(find.text('시작'), findsOneWidget);
      expect(find.text('그만'), findsNothing);
    });

    testWidgets('30초 훈련: 치는 동안 횟수가 오르고, 끝나면 결과를 보여 주고 기록한다', (tester) async {
      final audio = CountingAudio()
        ..signal = played([for (var i = 0; i < 34; i++) i.isEven ? 'G' : 'C']);
      final history = DrillHistory();
      await pumpPanel(tester, audio, history: history);
      await tester.tap(find.text('30초'));
      await tester.pump();
      await tester.tap(find.text('시작'));
      await tester.pump();
      await tester.pump();
      expect(audio.started, 1);
      expect(find.text('어느 코드든 먼저 치면 시작해요'), findsOneWidget);
      expect(find.text('그만'), findsOneWidget);

      await play(tester, audio, 4.2);
      // 0.5, 1.5, 2.5, 3.5초에 쳤어요: 세 번 바꿨어요.
      expect(
        tester.widget<Text>(find.byKey(const Key('drill-count'))).data,
        '3',
      );
      expect(find.textContaining('초 남음'), findsOneWidget);
      expect(find.text('다음'), findsOneWidget);

      await play(tester, audio, 28);
      expect(find.text('그만'), findsNothing);
      final result = history.of('G', 'C').single;
      expect(result.seconds, 30);
      expect(result.changes, inInclusiveRange(28, 30));
      expect(
        find.textContaining('30초에 ${result.changes}번 바꿨어요'),
        findsOneWidget,
      );
      expect(find.text('이 전환의 첫 기록이에요.'), findsOneWidget);
      expect(find.text('한 번 더'), findsOneWidget);
      expect(audio.stopped, 1, reason: '훈련이 켠 마이크는 꺼요');
      // 저장도 됐어요.
      expect((await DrillHistory.load()).of('C', 'G'), hasLength(1));
    });

    testWidgets('한 코드만 치고 끝난 훈련은 결과는 보여 주지만 기록하지 않는다', (tester) async {
      final audio = CountingAudio()..signal = played(List.filled(34, 'G'));
      final history = DrillHistory();
      await pumpPanel(tester, audio, history: history);
      await tester.tap(find.text('30초'));
      await tester.pump();
      await tester.tap(find.text('시작'));
      await tester.pump();
      await tester.pump();
      await play(tester, audio, 32);
      expect(find.text('그만'), findsNothing, reason: '시간이 다 돼서 끝났어요');
      expect(find.textContaining('30초에 0번 바꿨어요'), findsOneWidget);
      expect(find.textContaining('코드를 바꾼 것을 듣지 못했어요'), findsOneWidget);
      expect(history.results, isEmpty);
      expect(history.days, isEmpty, reason: '훈련한 날로도 세지 않아요');
    });

    testWidgets('그만을 누르면 기록하지 않고 시작 전으로 돌아온다', (tester) async {
      final audio = CountingAudio()
        ..signal = played([for (var i = 0; i < 8; i++) i.isEven ? 'G' : 'C']);
      final history = DrillHistory();
      await pumpPanel(tester, audio, history: history);
      await tester.tap(find.text('시작'));
      await tester.pump();
      await tester.pump();
      await play(tester, audio, 3);
      await tester.tap(find.text('그만'));
      await tester.pump();
      expect(find.text('시작'), findsOneWidget);
      expect(history.results, isEmpty);
      expect(audio.stopped, 1);
    });

    testWidgets('아무 소리도 못 들은 훈련은 기록하지 않는다', (tester) async {
      final audio = CountingAudio()..signal = played([]);
      final history = DrillHistory();
      await pumpPanel(tester, audio, history: history);
      await tester.tap(find.text('시작'));
      await tester.pump();
      await tester.pump();
      await play(tester, audio, 3);
      // 첫 코드를 기다리는 동안에는 시간이 가지 않아요.
      expect(find.text('어느 코드든 먼저 치면 시작해요'), findsOneWidget);
      expect(history.results, isEmpty);
    });
  });

  group('연습 화면에서 열기', () {
    testWidgets('설정 창에서 이 곡의 전환을 골라 훈련 창을 연다', (tester) async {
      final audio = CountingAudio();
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[G]가 [C]나 [G]다 [D]라 [G]마 [C]바'),
      );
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
      expect(find.textContaining('G ↔ C'), findsOneWidget);
      expect(find.textContaining('G ↔ D'), findsOneWidget);
      expect(find.text('기록 없음 ›'), findsNWidgets(2));

      await tester.tap(find.textContaining('G ↔ D'));
      await tester.pumpAndSettle();
      expect(find.text('G ↔ D'), findsOneWidget);
      expect(find.text('시작'), findsOneWidget);
    });

    testWidgets('고르는 창은 1분 기록이 없으면 30초 기록을 보여 준다', (tester) async {
      final history = DrillHistory()
        ..add(
          'G',
          'C',
          const DrillResult(changes: 14, clean: 14, unclear: 0, seconds: 30),
        )
        ..add(
          'G',
          'D',
          const DrillResult(changes: 14, clean: 14, unclear: 0, seconds: 30),
        )
        ..add(
          'G',
          'D',
          const DrillResult(changes: 31, clean: 30, unclear: 0, seconds: 60),
        );
      await history.save();
      final c = PracticeController(
        audio: CountingAudio(),
        steps: stepsOf('[G]가 [C]나 [G]다 [D]라 [G]마 [C]바'),
      );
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
      // 30초만 해 본 전환을 "기록 없음"이라고 하지 않아요.
      expect(find.text('최고 30초 14번 ›'), findsOneWidget);
      // 1분 기록이 있으면 그것을 보여 줘요.
      expect(find.text('최고 1분 31번 ›'), findsOneWidget);
      expect(find.text('기록 없음 ›'), findsNothing);
    });

    testWidgets('훈련할 수 없는 자리는 까닭을 알려 준다', (tester) async {
      final c = PracticeController(
        audio: FakeAudio(),
        steps: stepsOf('[C]가 [Cmaj7]나 [N.C.]다 [G]라'),
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  for (final i in [1, 3])
                    TextButton(
                      onPressed: () => showChangeDrillAt(context, c, i),
                      child: Text('열기 $i'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기 1'));
      await tester.pump();
      expect(find.textContaining('소리가 너무 비슷해서'), findsOneWidget);
      await tester.tap(find.text('열기 3'));
      await tester.pumpAndSettle();
      expect(find.textContaining('쉬는 칸이 끼어 있어서'), findsOneWidget);
    });
  });
}
