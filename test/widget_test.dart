import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:korean_chord_app/main.dart';

void main() {
  testWidgets('곡 목록이 보이고, 누르면 악보가 열리고, 키를 올릴 수 있다',
      (tester) async {
    await tester.pumpWidget(const ChordApp());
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
    expect(find.text('키 C (원키)'), findsOneWidget);

    await tester.tap(find.byTooltip('키 올리기'));
    await tester.pumpAndSettle();
    expect(find.text('키 Db (원키 C, +1)'), findsOneWidget);
    expect(find.text('Db'), findsWidgets);
  });
}
