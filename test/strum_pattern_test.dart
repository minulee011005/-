// 스트로크 패턴: 한 마디에서 손을 언제 내리고 올리는지 화살표로 보여 줘요.
import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/practice_bar.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/practice/practice_prefs.dart';
import 'package:korean_chord_app/practice/strum_pattern.dart';
import 'package:korean_chord_app/practice/strum_row.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show FakeAudio, stepsOf;

const sheet = '[G]가 [C]나 [G]다 [D]라';

/// [index]번 자리가 지금 칠 자리로 칠해져 있는지.
bool lit(WidgetTester tester, int index) {
  final box = tester.widget<Container>(
    find.byKey(ValueKey('strum-slot-$index')),
  );
  return (box.decoration as BoxDecoration).color != Colors.transparent;
}

Future<void> pumpBar(WidgetTester tester, PracticeController c) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: PracticeBar(controller: c)),
        ),
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('패턴', () {
    test('글자로 적고 다시 읽는다', () {
      final p = StrumPattern.parse('D-DU-UDU')!;
      expect(p.beats, 4);
      expect(p.slots, [
        Stroke.down, Stroke.rest, Stroke.down, Stroke.up, //
        Stroke.rest, Stroke.up, Stroke.down, Stroke.up,
      ]);
      expect(p.code, 'D-DU-UDU');
      expect(p.arrows, '↓· ↓↑ ·↑ ↓↑');
      expect(p.spoken, '다운, 쉬고, 다운, 업, 쉬고, 업, 다운, 업');
      expect(StrumPattern.parse('D-D-D-')!.beats, 3);
    });

    test('읽을 수 없는 것은 없는 것으로 친다', () {
      expect(StrumPattern.parse(null), isNull);
      expect(StrumPattern.parse(''), isNull);
      expect(StrumPattern.parse('D-D'), isNull, reason: '반 박이 남아요');
      expect(StrumPattern.parse('D-X-'), isNull);
      expect(StrumPattern.parse('----'), isNull, reason: '한 번도 안 쳐요');
      // 손은 박에서 내려가고 박 사이에서 올라와요.
      expect(StrumPattern.parse('U-D-'), isNull, reason: '박 자리에 올려치기');
      expect(StrumPattern.parse('DDD-'), isNull, reason: '사이 자리에 내려치기');
    });

    test('자리를 누르면 치거나 안 치게 바뀐다 (박은 다운, 사이는 업)', () {
      var p = StrumPattern.blank(2);
      expect(p.code, '----');
      expect(p.isEmpty, isTrue);
      p = p.toggled(0);
      expect(p.code, 'D---');
      p = p.toggled(3);
      expect(p.code, 'D--U');
      p = p.toggled(0);
      expect(p.code, '---U');
      expect(p.isEmpty, isFalse);
    });

    test('박자마다 고를 패턴이 있고, 전부 그 박 수에 맞는다', () {
      for (final beats in [2, 3, 4, 6]) {
        final presets = StrumPattern.presets(beats);
        expect(presets.length, greaterThanOrEqualTo(3), reason: '$beats박');
        for (final p in presets) {
          expect(p.beats, beats, reason: p.code);
          expect(p.name, isNotNull);
          expect(StrumPattern.nameOf(p.code), p.name);
        }
        expect(
          {for (final p in presets) p.code}.length,
          presets.length,
          reason: '같은 패턴이 두 번 있으면 안 돼요',
        );
        expect(presets.first.code, 'D-' * beats, reason: '가장 쉬운 것부터');
      }
      expect(StrumPattern.presets(5), isEmpty);
      expect(StrumPattern.nameOf('D--U'), isNull);
    });

    test('같은 패턴은 이름이 달라도 같은 것으로 본다', () {
      expect(StrumPattern.parse('D-DU'), StrumPattern.parse('D-DU', name: '가'));
      expect(StrumPattern.parse('D-DU'), isNot(StrumPattern.parse('DUDU')));
    });
  });

  group('연습 진행', () {
    test('지금 박자와 박 수가 다른 패턴은 보여 주지 않고, 박자를 되돌리면 다시 보여 준다', () {
      final c = PracticeController(
        audio: FakeAudio(),
        steps: stepsOf(sheet),
        strum: StrumPattern.parse('D-DU-UDU'),
      );
      addTearDown(c.dispose);
      expect(c.strum?.code, 'D-DU-UDU');
      c.setBeatsPerBar(3);
      expect(c.strum, isNull);
      expect(c.strumCode, 'D-DU-UDU', reason: '골라 둔 것은 기억해요');
      c.setBeatsPerBar(4);
      expect(c.strum?.code, 'D-DU-UDU');
    });

    test('패턴을 바꾸면 화면에 알린다', () {
      final c = PracticeController(audio: FakeAudio(), steps: stepsOf(sheet));
      addTearDown(c.dispose);
      var notified = 0;
      c.addListener(() => notified++);
      c.setStrum(StrumPattern.parse('DUDUDUDU'));
      expect(notified, 1);
      c.setStrum(StrumPattern.parse('DUDUDUDU'));
      expect(notified, 1, reason: '같은 패턴이면 알리지 않아요');
      c.setStrum(null);
      expect(notified, 2);
      expect(c.strum, isNull);
    });

    test('시작한 뒤의 박 번호를 알려 준다', () {
      final audio = FakeAudio();
      final c = PracticeController(audio: audio, steps: stepsOf(sheet));
      addTearDown(c.dispose);
      expect(c.beat, -1);
      c.start();
      audio.onBeat?.call(0, 0);
      expect(c.beat, 0);
      audio.onBeat?.call(5, 2.5);
      expect(c.beat, 5);
      expect(c.beatInBar, 1);
      c.stop();
      expect(c.beat, -1);
    });
  });

  group('기억', () {
    test('곡마다 골라 둔 패턴을 이 기기에 기억한다', () async {
      await const PracticePrefs(strum: 'D-DU-UDU').save('song-1');
      await const PracticePrefs().save('song-2');
      expect((await PracticePrefs.load('song-1')).strum, 'D-DU-UDU');
      expect((await PracticePrefs.load('song-2')).strum, isNull);
      // 패턴을 끄고 저장하면 지워요.
      await const PracticePrefs().save('song-1');
      expect((await PracticePrefs.load('song-1')).strum, isNull);
    });
  });

  group('화면', () {
    testWidgets('패턴을 고르지 않았으면 연습 막대에 아무것도 안 보인다', (tester) async {
      final c = PracticeController(audio: FakeAudio(), steps: stepsOf(sheet));
      addTearDown(c.dispose);
      await pumpBar(tester, c);
      expect(find.byType(StrumRow), findsNothing);
      c.setStrum(StrumPattern.parse('D-DU-UDU'));
      await tester.pump();
      expect(find.byType(StrumRow), findsOneWidget);
      expect(find.byIcon(Icons.arrow_downward), findsNWidgets(3));
      expect(find.byIcon(Icons.arrow_upward), findsNWidgets(3));
      expect(
        find.bySemanticsLabel('스트로크 패턴: 다운, 쉬고, 다운, 업, 쉬고, 업, 다운, 업'),
        findsOneWidget,
      );
    });

    testWidgets('메트로놈이 돌면 지금 칠 자리가 박과 반 박에 맞춰 움직인다', (tester) async {
      final audio = FakeAudio();
      // 1분에 120박: 한 박이 0.5초, 반 박이 0.25초.
      final c = PracticeController(
        audio: audio,
        steps: stepsOf(sheet),
        bpm: 120,
        strum: StrumPattern.parse('D-DU-UDU'),
      );
      addTearDown(c.dispose);
      await pumpBar(tester, c);
      List<int> lights() => [
        for (var i = 0; i < 8; i++)
          if (lit(tester, i)) i,
      ];
      expect(lights(), isEmpty, reason: '시작 전');

      c.start();
      audio.onBeat?.call(0, 0);
      await tester.pump();
      expect(lights(), [0]);
      await tester.pump(const Duration(milliseconds: 200));
      expect(lights(), [0], reason: '아직 반 박이 안 됐어요');
      await tester.pump(const Duration(milliseconds: 60));
      expect(lights(), [1], reason: '반 박 뒤: 안 치는 자리도 손은 지나가요');

      audio.onBeat?.call(1, 0.5);
      await tester.pump();
      expect(lights(), [2]);
      await tester.pump(const Duration(milliseconds: 260));
      expect(lights(), [3]);

      // 빠르기를 올려서 다음 박이 반 박도 되기 전에 오면, 앞 박에서 켜려던 것은 버려요.
      audio.onBeat?.call(2, 1.0);
      await tester.pump();
      expect(lights(), [4]);
      await tester.pump(const Duration(milliseconds: 100));
      audio.onBeat?.call(3, 1.1);
      await tester.pump();
      expect(lights(), [6]);
      await tester.pump(const Duration(milliseconds: 170));
      expect(lights(), [6], reason: '새 박에서 반 박이 아직 안 됐어요');
      await tester.pump(const Duration(milliseconds: 100));
      expect(lights(), [7]);

      // 다음 마디의 첫 박.
      audio.onBeat?.call(4, 2.0);
      await tester.pump();
      expect(lights(), [0]);

      c.stop();
      await tester.pump();
      expect(lights(), isEmpty, reason: '멈추면 꺼요');
      // 반 박 뒤에 켜려던 것도 같이 그만둬요.
      await tester.pump(const Duration(milliseconds: 300));
      expect(lights(), isEmpty);
    });

    testWidgets('설정 창에서 패턴을 고르고, 자리를 눌러서 고친다', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = PracticeController(audio: FakeAudio(), steps: stepsOf(sheet));
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPracticeSettings(context, c),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.text('스트로크 패턴'), findsOneWidget);
      expect(find.textContaining('패턴대로 쳤는지는 판정하지 않아요'), findsOneWidget);

      await tester.tap(find.text('↓· ↓↑ ·↑ ↓↑'));
      await tester.pumpAndSettle();
      expect(c.strum?.code, 'D-DU-UDU');
      expect(find.textContaining('다운, 다운 업, 업 다운 업.'), findsOneWidget);

      // 둘째 자리(1박과 2박 사이)를 눌러서 올려치기를 넣어요.
      await tester.tap(find.byKey(const ValueKey('strum-slot-1')));
      await tester.pumpAndSettle();
      expect(c.strum?.code, 'DUDU-UDU');
      expect(find.textContaining('직접 만든 패턴'), findsOneWidget);

      await tester.tap(find.text('안 보기'));
      await tester.pumpAndSettle();
      expect(c.strum, isNull);

      // 아무것도 안 고른 채로 자리를 누르면 거기서부터 직접 만들어요.
      await tester.tap(find.byKey(const ValueKey('strum-slot-0')));
      await tester.pumpAndSettle();
      expect(c.strum?.code, 'D-------');
      // 마지막 남은 자리를 끄면 패턴이 없는 것으로 돌아가요.
      await tester.tap(find.byKey(const ValueKey('strum-slot-0')));
      await tester.pumpAndSettle();
      expect(c.strum, isNull);
    });

    testWidgets('박자를 바꾸면 그 박자의 패턴을 고르게 한다', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = PracticeController(audio: FakeAudio(), steps: stepsOf(sheet));
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPracticeSettings(context, c),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.text('↓· ↓· ↓· ↓·'), findsOneWidget);
      await tester.tap(find.text('3/4'));
      await tester.pumpAndSettle();
      expect(find.text('↓· ↓· ↓· ↓·'), findsNothing);
      expect(find.text('↓· ↓↑ ↓↑'), findsOneWidget);
    });
  });
}
