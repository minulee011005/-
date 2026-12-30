// 시험 중인 기능(연습 모드, 음원·사진에서 읽기, 빠르기·코드 길이)이
// 관리자로 로그인했을 때만 보이는지 확인해요.
import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/data/admin_auth.dart';
import 'package:korean_chord_app/data/song_repository.dart';
import 'package:korean_chord_app/models/song.dart';
import 'package:korean_chord_app/screens/song_detail_screen.dart';
import 'package:korean_chord_app/screens/song_editor_screen.dart';
import 'package:korean_chord_app/screens/song_list_screen.dart';
import 'package:korean_chord_app/widgets/chord_sheet_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const song = Song(
  id: 'a',
  title: '박자 곡',
  artist: '민요',
  originalKey: 'C',
  sheet: '[C]하나 [N.C.]둘 [G]셋',
  bpm: 100,
  beats: [2, 2, 4],
);

class _OfflineRepository extends LocalSongRepository implements FetchStatus {
  const _OfflineRepository();
  @override
  bool get lastFetchFailed => true;
  @override
  Future<List<Song>> fetchSongs() async => [];
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AdminAuth.online = true;
  });
  tearDown(() {
    AdminAuth.online = false;
    AdminAuth.connectFailed = false;
    AdminAuth.canEdit.value = true;
  });

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  List<int?>? shownBeats(WidgetTester tester) =>
      tester.widget<ChordSheetView>(find.byType(ChordSheetView)).stepBeats;

  testWidgets('악보 화면: 로그인하면 연습 버튼과 코드 길이가 보이고, 로그아웃하면 사라진다', (tester) async {
    AdminAuth.canEdit.value = false;
    await show(tester, const SongDetailScreen(song: song));
    expect(find.byTooltip('연습 모드'), findsNothing);
    expect(shownBeats(tester), isNull);

    AdminAuth.canEdit.value = true;
    await tester.pumpAndSettle();
    expect(find.byTooltip('연습 모드'), findsOneWidget);
    expect(shownBeats(tester), [2, 2, 4]);

    AdminAuth.canEdit.value = false;
    await tester.pumpAndSettle();
    expect(find.byTooltip('연습 모드'), findsNothing);
  });

  for (final admin in [false, true]) {
    testWidgets('곡 등록 화면: ${admin ? '관리자에게는 보인다' : '일반 사용자는 예전 그대로'}', (
      tester,
    ) async {
      AdminAuth.canEdit.value = admin;
      final there = admin ? findsOneWidget : findsNothing;
      await show(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<Song>(
                builder: (_) =>
                    const SongEditorScreen(repository: LocalSongRepository()),
              ),
            ),
            child: const Text('열기'),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, '코드 (띄어쓰기로 구분)'),
        'C G',
      );
      await tester.pumpAndSettle();
      expect(find.text('빠르기'), there);
      expect(find.text('길이'), there);
      expect(find.text('+ 쉼'), there);
      // 테스트 기기에서는 두 버튼 대신 "이 기기에서는 쓸 수 없어요" 안내가 나와요.
      expect(find.textContaining('음원에서 코드 뽑기'), there);
      // 나갈 때 물어보는 창도 관리자에게만
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('저장하지 않고 나갈까요?'), there);
    });

    testWidgets('빈 곡 목록 안내: ${admin ? '관리자' : '일반 사용자'}', (tester) async {
      AdminAuth.canEdit.value = admin;
      await show(
        tester,
        const SongListScreen(repository: _OfflineRepository()),
      );
      expect(find.text('검색 결과가 없어요.'), admin ? findsNothing : findsOneWidget);
      expect(find.text('다시 불러오기'), admin ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('온라인 저장소에 연결하지 못하면 누구에게도 보이지 않는다', (tester) async {
    AdminAuth.online = false;
    AdminAuth.connectFailed = true;
    await show(tester, const SongDetailScreen(song: song));
    expect(find.byTooltip('연습 모드'), findsNothing);
  });
}
