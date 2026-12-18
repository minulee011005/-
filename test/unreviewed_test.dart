import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:korean_chord_app/data/admin_auth.dart';
import 'package:korean_chord_app/data/song_repository.dart';
import 'package:korean_chord_app/main.dart';
import 'package:korean_chord_app/models/song.dart';

/// 다른 사람이 등록한 곡 하나('하하하')가 '확인 전'인 저장소.
class _FakeRepo implements SongRepository {
  final unreviewed = <String>{'zz'};
  final songs = const [
    Song(id: 'aa', title: '가나다', artist: 'A', originalKey: 'C', sheet: '[C]가'),
    Song(id: 'zz', title: '하하하', artist: 'B', originalKey: 'C', sheet: '[C]하'),
  ];

  @override
  Future<List<Song>> fetchSongs() async => songs;
  @override
  Future<bool> saveSong(Song song) async => true;
  @override
  Future<bool> deleteSong(String id) async => true;
  @override
  bool isUnreviewed(String id) => unreviewed.contains(id);
  @override
  Future<void> markReviewed(String id) async => unreviewed.remove(id);
}

void main() {
  tearDown(() {
    AdminAuth.online = false;
    AdminAuth.canEdit.value = true;
  });

  Future<_FakeRepo> open(WidgetTester tester) async {
    final repo = _FakeRepo();
    await tester.pumpWidget(ChordApp(repository: repo));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    return repo;
  }

  testWidgets('관리자에게는 확인 전 곡이 맨 위에 표시와 함께 뜨고, 누르면 사라진다', (tester) async {
    AdminAuth.online = true;
    AdminAuth.canEdit.value = true;
    final repo = await open(tester);

    expect(find.text('확인 전'), findsOneWidget);
    final top = tester.getTopLeft(find.text('하하하')).dy;
    expect(top, lessThan(tester.getTopLeft(find.text('가나다')).dy));

    await tester.tap(find.text('하하하'));
    await tester.pumpAndSettle();
    expect(repo.unreviewed, isEmpty);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // 확인한 뒤에는 일반 사용자와 똑같이 (표시 없음, 제목 순서)
    expect(find.text('확인 전'), findsNothing);
    expect(
      tester.getTopLeft(find.text('가나다')).dy,
      lessThan(tester.getTopLeft(find.text('하하하')).dy),
    );
  });

  testWidgets('일반 사용자에게는 확인 전 표시가 안 보인다', (tester) async {
    AdminAuth.online = true;
    AdminAuth.canEdit.value = false;
    await open(tester);
    expect(find.text('확인 전'), findsNothing);
  });
}
