// 일이 잘 안 풀릴 때의 화면을 확인해요:
// 곡 목록을 못 받았을 때와 곡이 없을 때를 가려 보여 주는지,
// 저장에 실패해도 입력한 내용이 남고 다시 시도할 수 있는지.
import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/data/song_events.dart';
import 'package:korean_chord_app/data/song_repository.dart';
import 'package:korean_chord_app/models/song.dart';
import 'package:korean_chord_app/screens/song_editor_screen.dart';
import 'package:korean_chord_app/screens/song_list_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 인터넷 저장소 흉내: 목록 받기와 저장을 마음대로 실패시킬 수 있어요.
class FlakyRepository implements SongRepository, FetchStatus {
  FlakyRepository({List<Song>? songs}) : songs = songs ?? [];

  final List<Song> songs;

  /// 켜 두면 목록을 못 받아요 (전에 받아 둔 [cached]만 돌려줘요).
  bool offline = false;
  List<Song> cached = [];

  /// 저장이 앞으로 몇 번 실패할지.
  int saveFailures = 0;
  final List<Song> saveAttempts = [];

  @override
  bool lastFetchFailed = false;

  @override
  Future<List<Song>> fetchSongs() async {
    lastFetchFailed = offline;
    if (offline) return cached;
    cached = [...songs];
    return cached;
  }

  @override
  Future<bool> saveSong(Song song) async {
    saveAttempts.add(song);
    if (saveFailures > 0) {
      saveFailures--;
      return false;
    }
    songs
      ..removeWhere((s) => s.id == song.id)
      ..add(song);
    return true;
  }

  @override
  Future<bool> deleteSong(String id) async => false;
  @override
  bool isUnreviewed(String id) => false;
  @override
  Future<void> markReviewed(String id) async {}
}

const arirang = Song(
  id: 'a',
  title: '아리랑',
  artist: '민요',
  originalKey: 'G',
  sheet: '[G]아리랑 [C]아리랑',
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('곡 목록', () {
    Future<void> open(WidgetTester tester, SongRepository repo) async {
      await tester.pumpWidget(
        MaterialApp(home: SongListScreen(repository: repo)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('인터넷이 안 돼서 못 받았으면 그렇게 알려 주고, 다시 불러올 수 있다', (tester) async {
      final repo = FlakyRepository(songs: [arirang])..offline = true;
      await open(tester, repo);
      expect(find.textContaining('곡 목록을 불러오지 못했어요'), findsOneWidget);
      expect(find.textContaining('아직 등록된 곡이 없어요'), findsNothing);
      expect(find.text('검색 결과가 없어요.'), findsNothing);

      repo.offline = false;
      await tester.tap(find.text('다시 불러오기'));
      await tester.pumpAndSettle();
      expect(find.text('아리랑'), findsOneWidget);
      expect(find.textContaining('불러오지 못했어요'), findsNothing);
    });

    testWidgets('곡이 정말 없으면 첫 곡을 등록하라고 안내한다', (tester) async {
      await open(tester, FlakyRepository());
      expect(find.textContaining('아직 등록된 곡이 없어요'), findsOneWidget);
      expect(find.text('다시 불러오기'), findsNothing);
      expect(find.text('새 곡'), findsOneWidget);
    });

    testWidgets('검색에 걸리는 곡이 없을 때만 "검색 결과가 없어요"', (tester) async {
      await open(tester, FlakyRepository(songs: [arirang]));
      await tester.enterText(find.byType(TextField), '없는 곡');
      await tester.pumpAndSettle();
      expect(find.text('검색 결과가 없어요.'), findsOneWidget);
      expect(find.textContaining('아직 등록된 곡이 없어요'), findsNothing);
    });

    testWidgets('인터넷이 끊겨도 전에 받아 둔 목록은 보여 주고, 끊겼다고 알려 준다', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      final repo = FlakyRepository(songs: [arirang]);
      await open(tester, repo);
      expect(find.textContaining('전에 받아 둔 목록'), findsNothing);

      repo.offline = true;
      SongEvents.notify(); // 목록을 다시 받게 해요.
      await tester.pumpAndSettle();
      expect(find.text('아리랑'), findsOneWidget);
      expect(find.textContaining('전에 받아 둔 목록'), findsOneWidget);
      expect(tester.takeException(), isNull);

      repo.offline = false;
      await tester.tap(find.text('다시 불러오기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('전에 받아 둔 목록'), findsNothing);
    });
  });

  group('곡 저장', () {
    /// 편집 화면을 열고, 닫히면서 돌려준 곡을 [result]에 담아요.
    Future<void> openEditor(
      WidgetTester tester,
      SongRepository repo,
      List<Song?> result, {
      Song? song,
    }) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 700);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => result.add(
                  await Navigator.of(context).push<Song>(
                    MaterialPageRoute(
                      builder: (_) =>
                          SongEditorScreen(song: song, repository: repo),
                    ),
                  ),
                ),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }

    Future<void> fillNewSong(WidgetTester tester) async {
      await tester.enterText(find.widgetWithText(TextField, '곡 제목'), '초안 곡');
      await tester.enterText(
        find.widgetWithText(TextField, '코드 (띄어쓰기로 구분)'),
        'C G Am',
      );
      await tester.enterText(
        find.widgetWithText(TextField, '가사 (비우면 코드만 있는 줄)'),
        '하나 둘 셋',
      );
      await tester.enterText(find.widgetWithText(TextField, '없음'), '96');
      await tester.pumpAndSettle();
    }

    testWidgets('저장에 실패하면 초안이 화면에 남고, 다시 시도하면 같은 곡으로 저장된다', (tester) async {
      final repo = FlakyRepository()..saveFailures = 2;
      final result = <Song?>[];
      await openEditor(tester, repo, result);
      await fillNewSong(tester);

      // 첫 시도: 실패 → 화면으로 돌아가기
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(find.text('저장에 실패했어요'), findsOneWidget);
      await tester.tap(find.text('화면으로 돌아가기'));
      await tester.pumpAndSettle();
      expect(result, isEmpty); // 편집 화면이 닫히지 않았어요.
      expect(find.widgetWithText(TextField, '초안 곡'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'C G Am'), findsOneWidget);
      expect(find.widgetWithText(TextField, '하나 둘 셋'), findsOneWidget);
      expect(find.widgetWithText(TextField, '96'), findsOneWidget);

      // 둘째 시도: 또 실패 → 그 자리에서 다시 시도 → 성공
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(find.text('저장에 실패했어요'), findsOneWidget);
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();

      expect(result.single!.title, '초안 곡');
      expect(result.single!.bpm, 96);
      expect(result.single!.sheet, contains('[C]'));
      // 세 번 시도했지만 모두 같은 곡(id)이라 겹쳐 저장되지 않아요.
      expect(repo.saveAttempts, hasLength(3));
      expect(repo.saveAttempts.map((s) => s.id).toSet(), hasLength(1));
      expect(repo.songs.single.title, '초안 곡');
      expect(tester.takeException(), isNull);
    });

    testWidgets('저장 안 한 내용이 있으면 나가기 전에 물어본다', (tester) async {
      final repo = FlakyRepository();
      final result = <Song?>[];
      await openEditor(tester, repo, result);
      await fillNewSong(tester);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('저장하지 않고 나갈까요?'), findsOneWidget);
      await tester.tap(find.text('계속 편집'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '초안 곡'), findsOneWidget);
      expect(result, isEmpty);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();
      expect(result, [null]);
      expect(repo.saveAttempts, isEmpty);
    });

    testWidgets('고친 것이 없으면 묻지 않고 나간다', (tester) async {
      final result = <Song?>[];
      await openEditor(tester, FlakyRepository(), result, song: arirang);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('저장하지 않고 나갈까요?'), findsNothing);
      expect(result, [null]);
    });

    testWidgets('길이와 빠르기가 있는 곡은 저장에 한 번 실패한 뒤에도 그대로 저장된다', (tester) async {
      const song = Song(
        id: 'b',
        title: '박자 곡',
        artist: '',
        originalKey: 'C',
        sheet: '[C]하나 [G]둘 [Am]셋',
        bpm: 100,
        beats: [2, 2, 4],
      );
      final repo = FlakyRepository(songs: [song])..saveFailures = 1;
      final result = <Song?>[];
      await openEditor(tester, repo, result, song: song);
      await tester.enterText(find.widgetWithText(TextField, '박자 곡'), '박자 곡 2');
      await tester.pumpAndSettle();
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();

      final saved = repo.songs.single;
      expect(saved.id, 'b');
      expect(saved.title, '박자 곡 2');
      expect(saved.bpm, 100);
      expect(saved.beats, [2, 2, 4]);
      expect(saved.sheet.trim(), song.sheet);
    });
  });
}
