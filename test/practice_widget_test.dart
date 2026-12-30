import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> openSong(WidgetTester tester) async {
    await tester.pumpWidget(const ChordApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('도라지 타령'));
    await tester.pumpAndSettle();
  }

  testWidgets('연습 모드를 켜면 조작판이 바뀌고, 끄면 원래대로 돌아온다', (tester) async {
    await openSong(tester);
    expect(find.text('자동 스크롤 시작'), findsOneWidget);

    await tester.tap(find.byTooltip('연습 모드'));
    await tester.pumpAndSettle();
    expect(find.text('연습 시작'), findsOneWidget);
    expect(find.text('90 BPM'), findsOneWidget);
    expect(find.text('시작할 코드: C (1/29)'), findsOneWidget);
    expect(find.text('자동 스크롤 시작'), findsNothing);

    await tester.tap(find.byTooltip('연습 모드 끝내기'));
    await tester.pumpAndSettle();
    expect(find.text('자동 스크롤 시작'), findsOneWidget);
    expect(find.text('연습 시작'), findsNothing);
  });

  testWidgets('연습을 시작하면 예비박 뒤에 코드를 따라가고, 빠르기를 바꿀 수 있다', (tester) async {
    await openSong(tester);
    await tester.tap(find.byTooltip('연습 모드'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('1 BPM 빠르게'));
    await tester.tap(find.byTooltip('1 BPM 빠르게'));
    await tester.pump();
    expect(find.text('92 BPM'), findsOneWidget);

    await tester.tap(find.text('연습 시작'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('연습 멈춤'), findsOneWidget);
    expect(find.textContaining('준비…'), findsOneWidget);

    // 92BPM: 예비박 4박(약 2.6초)이 지나면 첫 코드
    await tester.pump(const Duration(milliseconds: 2700));
    expect(find.text('C (1/29)'), findsOneWidget);
    // 한 마디(4박, 약 2.6초) 더 지나면 둘째 코드
    await tester.pump(const Duration(milliseconds: 2700));
    expect(find.text('C (2/29)'), findsOneWidget);

    await tester.tap(find.text('연습 멈춤'));
    await tester.pumpAndSettle();
    expect(find.text('연습 시작'), findsOneWidget);
    expect(find.text('시작할 코드: C (2/29)'), findsOneWidget);
  });

  testWidgets('좁은 휴대폰 화면에서도 조작판이 넘치지 않고 시작할 수 있다', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;

    // 가로 360: 글자를 줄인 시작 버튼
    tester.view.physicalSize = const Size(360, 640);
    await openSong(tester);
    await tester.tap(find.byTooltip('연습 모드'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('시작'), findsOneWidget);

    // 가로 320: 그림만 있는 시작 버튼
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('연습 시작'), findsOneWidget);
    await tester.tap(find.byTooltip('연습 시작'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byTooltip('연습 멈춤'), findsOneWidget);
    await tester.tap(find.byTooltip('연습 멈춤'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('연습 설정에서 박자와 코드 길이를 고를 수 있다', (tester) async {
    await openSong(tester);
    await tester.tap(find.byTooltip('연습 모드'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('연습 설정'));
    await tester.pumpAndSettle();
    expect(find.text('코드 하나를 치는 길이'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '3/4'));
    await tester.pumpAndSettle();
    // 박 표시 점이 3개가 됐는지: 한 마디 = 3박이라 '한 마디'가 계속 선택돼 있어요.
    final chip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '한 마디'),
    );
    expect(chip.selected, isTrue);
  });

  testWidgets('박자 보정 자동 맞추기: 마이크를 못 쓰는 기기에서는 알려 주고 끝낸다', (tester) async {
    await openSong(tester);
    await tester.tap(find.byTooltip('연습 모드'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('연습 설정'));
    await tester.pumpAndSettle();
    final button = find.text('자동으로 맞추기');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    // 테스트 환경(웹이 아닌 곳)에는 마이크가 없어요.
    expect(find.text('마이크를 켤 수 없어서 잴 수 없어요.'), findsOneWidget);
    expect(find.text('박자 보정 자동 맞추기'), findsNothing);
  });
}
