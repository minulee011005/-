import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:korean_chord_app/data/admin_auth.dart';
import 'package:korean_chord_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    AdminAuth.online = false;
    AdminAuth.canEdit.value = true;
  });

  Future<void> openSong(WidgetTester tester, String title) async {
    await tester.pumpWidget(const ChordApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
  }

  testWidgets('관리자로 로그인하면 이미 있는 곡도 고칠 수 있다', (tester) async {
    AdminAuth.online = true;
    AdminAuth.canEdit.value = true;
    await openSong(tester, '아리랑');

    await tester.tap(find.byTooltip('곡 고치기'));
    await tester.pumpAndSettle();
    expect(find.text('곡 편집'), findsOneWidget);
    expect(find.widgetWithText(TextField, '아리랑'), findsOneWidget);
  });

  testWidgets('로그인 안 하면 곡 고치기 버튼이 없다', (tester) async {
    AdminAuth.online = true;
    AdminAuth.canEdit.value = false;
    await openSong(tester, '아리랑');
    expect(find.byTooltip('곡 고치기'), findsNothing);
  });
}
