import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:korean_chord_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('중간에 줄을 넣고, 줄 순서를 바꿀 수 있다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    await tester.pumpWidget(const ChordApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('새 곡'));
    await tester.pumpAndSettle();

    final lyric = find.widgetWithText(TextField, '가사 (비우면 코드만 있는 줄)');
    await tester.enterText(lyric.first, '첫째 줄');
    await tester.tap(find.text('줄 추가'));
    await tester.pumpAndSettle();
    await tester.enterText(lyric.last, '셋째 줄');
    await tester.pumpAndSettle();

    // 1번 줄 아래에 새 줄 넣기 → 가운데에 들어가요.
    await tester.tap(find.byTooltip('아래에 줄 넣기').first);
    await tester.pumpAndSettle();
    expect(lyric, findsNWidgets(3));
    await tester.enterText(lyric.at(1), '둘째 줄');
    await tester.pumpAndSettle();

    double y(String text) =>
        tester.getTopLeft(find.widgetWithText(TextField, text)).dy;
    expect(y('첫째 줄') < y('둘째 줄') && y('둘째 줄') < y('셋째 줄'), isTrue);

    // 맨 위 줄은 위로 못 옮겨요.
    final up = find.byTooltip('위로 옮기기');
    expect(
      tester
          .widget<IconButton>(
            find
                .ancestor(of: up.first, matching: find.byType(IconButton))
                .first,
          )
          .onPressed,
      isNull,
    );

    // 셋째 줄을 맨 위로
    await tester.tap(up.last);
    await tester.pumpAndSettle();
    await tester.tap(up.at(1));
    await tester.pumpAndSettle();
    expect(y('셋째 줄') < y('첫째 줄') && y('첫째 줄') < y('둘째 줄'), isTrue);

    // 둘째 줄(맨 아래)을 한 칸 아래로는 못 옮겨요, 위로는 돼요.
    await tester.tap(find.byTooltip('아래로 옮기기').at(1));
    await tester.pumpAndSettle();
    expect(y('셋째 줄') < y('둘째 줄') && y('둘째 줄') < y('첫째 줄'), isTrue);
    await tester.binding.setSurfaceSize(null);
  });
}
