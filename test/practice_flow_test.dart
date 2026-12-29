// 사용자 한 명이 처음부터 끝까지 써 보는 흐름을 실제 화면으로 확인해요:
// 코드 길이 입력 → 저장 → 다시 열기 → 구간 선택 → 느리게 반복 → 원래 빠르기로.
import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> setBeats(WidgetTester tester, String chord, int beats) async {
    await tester.tap(find.widgetWithText(ChoiceChip, chord));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('$chord를 몇 박 치는지 정하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('$beats박').last, warnIfMissed: false);
    await tester.pumpAndSettle();
  }

  testWidgets('2박·2박·4박 진행을 적고, 저장하고, 마지막 두 코드만 느리게 되풀이한다', (tester) async {
    // 작은 휴대폰 화면 기준
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 700);

    await tester.pumpWidget(const ChordApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    // ── 1. 곡을 만들고 코드마다 길이를 적어요 ──
    await tester.tap(find.text('새 곡'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '곡 제목'), '박자 시험곡');
    await tester.enterText(
      find.widgetWithText(TextField, '코드 (띄어쓰기로 구분)'),
      'C G Am F',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '가사 (비우면 코드만 있는 줄)'),
      '하나 둘 셋 넷',
    );
    await tester.pumpAndSettle();
    await setBeats(tester, 'C', 2);
    await setBeats(tester, 'G', 2);
    await setBeats(tester, 'Am', 4);
    expect(find.text('C · 2박'), findsOneWidget);
    expect(find.text('Am · 4박'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '없음'), '100');
    expect(tester.takeException(), isNull);

    // ── 2. 저장하고 목록에서 다시 열어요 ──
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('박자 시험곡'));
    await tester.pumpAndSettle();
    // 악보에 코드 옆 작은 숫자로 길이가 보여요.
    expect(find.text('C 2박', findRichText: true), findsOneWidget);
    expect(find.text('G 2박', findRichText: true), findsOneWidget);
    expect(find.text('Am 4박', findRichText: true), findsOneWidget);
    expect(find.text('F'), findsOneWidget);

    // ── 3. 연습 모드: 곡에 적힌 빠르기로 시작해요 ──
    await tester.tap(find.byTooltip('연습 모드'));
    await tester.pumpAndSettle();
    expect(find.text('100 BPM'), findsOneWidget);
    expect(find.text('시작할 코드: C (1/4)'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // ── 4. 마지막 두 코드를 구간으로 골라요 ──
    await tester.tap(find.byTooltip('구간 반복: 어려운 부분만 되풀이'));
    await tester.pumpAndSettle();
    expect(find.textContaining('첫 코드를 눌러 주세요'), findsOneWidget);
    await tester.tap(find.text('Am 4박', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('마지막 코드를 눌러 주세요'), findsOneWidget);
    // 운지표가 뜨지 않고 구간이 정해져요.
    await tester.tap(find.text('F'));
    await tester.pumpAndSettle();
    expect(find.text('구간 반복 3~4번째 (Am → F)'), findsOneWidget);
    expect(find.text('시작할 코드: Am (3/4)'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // ── 5. 느리게: 원래 빠르기의 90%, 80% ──
    await tester.tap(find.text('느리게'));
    await tester.tap(find.text('느리게'));
    await tester.pump();
    expect(find.text('80 BPM'), findsOneWidget);
    expect(find.text('원래 100의 80%'), findsOneWidget);

    // ── 6. 구간만 되풀이: 예비박 → Am(4박) → F(4박) → 예비박 → Am ──
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('준비…'), findsOneWidget);
    const beat = Duration(milliseconds: 750); // 80 BPM
    await tester.pump(beat * 4);
    expect(find.text('Am (3/4)'), findsOneWidget);
    await tester.pump(beat * 4);
    expect(find.text('F (4/4)'), findsOneWidget);
    await tester.pump(beat * 4);
    expect(find.textContaining('준비…'), findsOneWidget); // 바퀴 사이 예비박
    await tester.pump(beat * 4);
    expect(find.text('Am (3/4)'), findsOneWidget); // 구간의 처음으로
    expect(tester.takeException(), isNull);

    // ── 7. 연주 중에 원래 빠르기로 돌아가요 ──
    await tester.tap(find.text('원래 빠르기'));
    await tester.pump();
    expect(find.text('100 BPM'), findsOneWidget);
    // 이미 예약된 다음 박(0.75초 뒤)부터 새 빠르기(0.6초 간격)로 가요.
    await tester.pump(const Duration(milliseconds: 750 + 600 * 3 + 200));
    expect(find.text('F (4/4)'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.stop));
    await tester.pumpAndSettle();

    // ── 8. 구간 반복을 끄면 곡 전체로 돌아가요 ──
    await tester.tap(find.byTooltip('구간 반복 끄기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('구간 반복 3~4번째'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('길이를 안 적은 예전 곡은 그대로 열리고, 구간 반복도 된다', (tester) async {
    await tester.pumpWidget(const ChordApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('도라지 타령'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('연습 모드'));
    await tester.pumpAndSettle();
    expect(find.text('90 BPM'), findsOneWidget);

    await tester.tap(find.byTooltip('구간 반복: 어려운 부분만 되풀이'));
    await tester.pumpAndSettle();
    // 고르다가 그만둘 수 있어요.
    await tester.tap(find.byTooltip('구간 고르기 그만두기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('첫 코드를 눌러 주세요'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
