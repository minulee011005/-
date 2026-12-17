import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:korean_chord_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('곡 목록이 보이고, 누르면 악보가 열리고, 키를 올릴 수 있다', (tester) async {
    await tester.pumpWidget(const ChordApp());
    await tester.pump(const Duration(seconds: 2)); // 첫 로딩 화면 지나가기
    await tester.pumpAndSettle();

    expect(find.text('아리랑'), findsOneWidget);
    expect(find.text('도라지 타령'), findsOneWidget);

    // 초성 검색
    await tester.enterText(find.byType(TextField), 'ㄷㄹㅈ');
    await tester.pumpAndSettle();
    expect(find.text('도라지 타령'), findsOneWidget);
    expect(find.text('아리랑'), findsNothing);

    await tester.tap(find.text('도라지 타령'));
    await tester.pumpAndSettle();
    expect(find.text('키 C (원키) · 카포 없음'), findsOneWidget);

    await tester.tap(find.byTooltip('키 올리기'));
    await tester.pumpAndSettle();
    expect(find.text('키 Db (원키 C, +1) · 카포 없음'), findsOneWidget);
    expect(find.text('Db'), findsWidgets);
  });

  testWidgets('앱을 켜면 로고와 슬로건이 먼저 보인다', (tester) async {
    await tester.pumpWidget(const ChordApp());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('여주린노'), findsOneWidget);
    expect(find.textContaining('섯 개의', findRichText: true), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });
  testWidgets('악보 빈 곳을 누르면 자동 스크롤이 켜지고 꺼진다', (tester) async {
    await tester.pumpWidget(const ChordApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('도라지 타령'));
    await tester.pumpAndSettle();
    expect(find.text('자동 스크롤 시작'), findsOneWidget);
    await tester.tapAt(const Offset(8, 300));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('자동 스크롤 멈춤'), findsOneWidget);
    await tester.tapAt(const Offset(8, 300));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('자동 스크롤 시작'), findsOneWidget);
  });

  testWidgets('운지표 버튼으로 숨겼다가 다시 보일 수 있다', (tester) async {
    await tester.pumpWidget(const ChordApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('도라지 타령'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('운지표 숨기기'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('운지표 보이기'), findsOneWidget);
    await tester.tap(find.byTooltip('운지표 보이기'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('운지표 숨기기'), findsOneWidget);
  });

  testWidgets('새 곡을 등록하면 목록에 나온다', (tester) async {
    await tester.pumpWidget(const ChordApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('새 곡'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '곡 제목'), '내가 만든 노래');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '내가 만든');
    await tester.pumpAndSettle();
    expect(find.text('내가 만든 노래'), findsOneWidget);
  });

  testWidgets('줄 복사로 앞 줄의 가사와 코드를 아래에 붙인다', (tester) async {
    await tester.pumpWidget(const ChordApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('새 곡'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, '코드 (띄어쓰기로 구분)'),
      'G C',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '가사 (비우면 코드만 있는 줄)'),
      '반복 가사',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('줄 복사'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '반복 가사'), findsNWidgets(2));
  });
}
