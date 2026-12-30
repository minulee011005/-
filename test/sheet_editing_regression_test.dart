// 코드를 끼워 넣거나 지워도, 가사 위 자리와 박 수가 원래 코드에 그대로 붙어 있는지 확인해요.
import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/chord/sheet_editing.dart';
import 'package:korean_chord_app/data/song_repository.dart';
import 'package:korean_chord_app/models/song.dart';
import 'package:korean_chord_app/screens/song_editor_screen.dart';
import 'package:material_ui/material_ui.dart';

/// 코드 이름 → (가사 위 자리, 박 수)
List<(String, int?, int?)> state(EditLine line) => [
  for (var i = 0; i < line.chords.length; i++)
    (line.chords[i], line.positions[i], line.beats[i]),
];

/// 글자를 하나씩 바꿔 가며 넣어요 (실제 입력처럼 중간 모습을 다 거쳐요).
void type(EditLine line, List<String> texts) {
  for (final t in texts) {
    line.setChordsText(t);
  }
}

class MemoryRepository implements SongRepository {
  MemoryRepository(this.songs);
  final List<Song> songs;

  @override
  Future<List<Song>> fetchSongs() async => [...songs];

  @override
  Future<bool> saveSong(Song song) async {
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

void main() {
  // "가나다라마바" 위에 C(0번째 글자, 2박) G(4번째 글자, 6박)
  EditLine cg() => EditLine(
    lyric: '가나다라마바',
    chords: ['C', 'G'],
    positions: [0, 4],
    beats: [2, 6],
  );

  group('C 와 G 사이에 Am 넣기', () {
    test('한 번에 넣어도 G의 자리와 박 수는 G에 남고, Am은 자리가 비어 있다', () {
      final line = cg()..setChordsText('C Am G');
      expect(state(line), [('C', 0, 2), ('Am', null, null), ('G', 4, 6)]);
    });

    test('G 바로 앞에 한 글자씩 쳐 넣어도 (C AG → C AmG → C Am G) 같다', () {
      final line = cg();
      type(line, ['C AG', 'C AmG', 'C Am G']);
      expect(state(line), [('C', 0, 2), ('Am', null, null), ('G', 4, 6)]);
    });

    test('C 바로 뒤에 띄우고 쳐 넣어도 (C  G → C A G → C Am G) 같다', () {
      final line = cg();
      type(line, ['C  G', 'C A G', 'C Am G']);
      expect(state(line), [('C', 0, 2), ('Am', null, null), ('G', 4, 6)]);
    });

    test('C 뒤에 붙여 쳤다가 띄워도 (CA → CAm → C Am) C의 것은 C에 남는다', () {
      final line = cg();
      type(line, ['CA G', 'CAm G', 'C Am G']);
      expect(state(line), [('C', 0, 2), ('Am', null, null), ('G', 4, 6)]);
    });

    test('새로 넣은 Am에 자리를 정하면 악보 글과 박 수가 그 순서로 나온다', () {
      final line = cg();
      type(line, ['C AG', 'C AmG', 'C Am G']);
      line.positions[1] = 2;
      line.setBeats(1, 4);
      expect(line.toSheet(), '[C]가나[Am]다라[G]마바');
      expect(line.sheetBeats(), [2, 4, 6]);
    });
  });

  group('지우기와 이름 고치기', () {
    EditLine three() => EditLine(
      lyric: '가나다라마바',
      chords: ['C', 'Am', 'G'],
      positions: [0, 2, 4],
      beats: [2, 4, 6],
    );

    test('가운데 코드를 한 번에 지우면 남은 코드의 것은 그대로다', () {
      final line = three()..setChordsText('C G');
      expect(state(line), [('C', 0, 2), ('G', 4, 6)]);
    });

    test('가운데 코드를 한 글자씩 지워도 (C A G → C  G → C G) 그대로다', () {
      final line = three();
      type(line, ['C A G', 'C  G', 'C G']);
      expect(state(line), [('C', 0, 2), ('G', 4, 6)]);
    });

    test('가운데 코드를 지우다 옆 코드와 붙었다 떨어져도 (C AmG → C AG → C G) G의 것은 남는다', () {
      final line = three();
      type(line, ['C AmG', 'C AG', 'C G']);
      expect(state(line), [('C', 0, 2), ('G', 4, 6)]);
    });

    test('G를 G7으로 고치면 자리와 박 수를 그대로 물려받는다', () {
      final line = three()..setChordsText('C Am G7');
      expect(state(line), [('C', 0, 2), ('Am', 2, 4), ('G7', 4, 6)]);
    });

    test('G7으로 고친 뒤 그 앞에 코드를 쳐 넣어도 G7의 것은 G7에 남는다', () {
      final line = cg()..setChordsText('C G7');
      type(line, ['C EG7', 'C EmG7', 'C Em G7']);
      expect(state(line), [('C', 0, 2), ('Em', null, null), ('G7', 4, 6)]);
    });

    test('코드 순서를 통째로 바꿔 붙여 넣으면 이름이 같은 코드를 따라간다', () {
      final line = three()..setChordsText('Am G D');
      expect(state(line), [('Am', 2, 4), ('G', 4, 6), ('D', null, null)]);
    });
  });

  group('같은 코드가 여러 번 나오는 줄', () {
    EditLine gcgc() => EditLine(
      lyric: '가나다라마바사아',
      chords: ['G', 'C', 'G', 'C'],
      positions: [0, 2, 4, 6],
      beats: [1, 2, 3, 4],
    );

    test('둘째 G 앞에 Am을 쳐 넣는다', () {
      final line = gcgc();
      type(line, ['G C AG C', 'G C AmG C', 'G C Am G C']);
      expect(state(line), [
        ('G', 0, 1),
        ('C', 2, 2),
        ('Am', null, null),
        ('G', 4, 3),
        ('C', 6, 4),
      ]);
    });

    test('첫째 C를 지우면 둘째 G와 C의 것은 제자리에 남는다', () {
      final line = gcgc();
      type(line, ['G  G C', 'G G C']);
      expect(state(line), [('G', 0, 1), ('G', 4, 3), ('C', 6, 4)]);
    });

    test('맨 앞 G를 지우면 뒤의 셋은 제 것을 그대로 가진다', () {
      final line = gcgc();
      type(line, [' C G C', 'C G C']);
      expect(state(line), [('C', 2, 2), ('G', 4, 3), ('C', 6, 4)]);
    });

    test('맨 뒤에 같은 코드를 하나 더 쳐도 앞의 것은 그대로다', () {
      final line = gcgc();
      type(line, ['G C G C ', 'G C G C G']);
      expect(state(line), [
        ('G', 0, 1),
        ('C', 2, 2),
        ('G', 4, 3),
        ('C', 6, 4),
        ('G', null, null),
      ]);
    });
  });

  testWidgets('편집 화면: 코드 칸에 한 글자씩 쳐 넣고 저장했다 다시 열어도 그대로다', (tester) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = MemoryRepository([
      const Song(
        id: 's1',
        title: '시험 곡',
        artist: '시험',
        originalKey: 'C',
        sheet: '[C]가나다라[G]마바\n',
        beats: [2, 6],
      ),
    ]);

    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: SongEditorScreen(song: repo.songs.single, repository: repo),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.widgetWithText(TextField, 'C G'), findsOneWidget);
    final chords = find.widgetWithText(TextField, '코드 (띄어쓰기로 구분)');
    expect(chords, findsOneWidget);

    // G 바로 앞에 커서를 두고 A, m, 띄어쓰기를 차례로 쳐요.
    for (final text in ['C AG', 'C AmG', 'C Am G']) {
      await tester.enterText(chords.first, text);
      await tester.pump();
    }
    // 지금 고른 코드(자리가 빈 Am)를 '다' 위에 놓아요.
    await tester.tap(find.text('다').last);
    await tester.pump();

    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    final saved = repo.songs.single;
    expect(saved.sheet, '[C]가나[Am]다라[G]마바\n');
    expect(saved.beats, [2, null, 6]);

    // 다시 열면 G의 자리와 박 수가 G에 붙어 있어요.
    final reopened = EditLine.parse(saved.sheet, beats: saved.beats).single;
    expect(state(reopened), [('C', 0, 2), ('Am', 2, null), ('G', 4, 6)]);
    await open();
    expect(find.widgetWithText(TextField, 'C Am G'), findsOneWidget);
    expect(find.text('G · 6박'), findsOneWidget);
    expect(find.text('C · 2박'), findsOneWidget);
  });
}
