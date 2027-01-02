// 카포 추천: 같은 소리를 바레 코드 없이 (또는 덜) 칠 수 있는 카포 자리를 찾아요.
import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/chord/capo_advisor.dart';
import 'package:korean_chord_app/data/admin_auth.dart';
import 'package:korean_chord_app/data/song_repository.dart';
import 'package:korean_chord_app/models/song.dart';
import 'package:korean_chord_app/screens/song_detail_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// F 키의 곡: F 넷, Bb 둘, C 둘, Dm 둘.
const inF = ['F', 'Bb', 'F', 'C', 'Dm', 'Bb', 'F', 'C', 'Dm', 'F'];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => AdminAuth.canEdit.value = true);

  group('카포 자리마다', () {
    test('바레 코드를 쳐야 하는 횟수를 센다', () {
      final open = CapoAdvisor.at(0, inF, key: 'F', shift: 0);
      expect(open.barres, 6, reason: 'F 넷과 Bb 둘');
      expect(open.barreChords, ['F', 'Bb'], reason: '자주 나오는 것부터');

      // 카포 3: F → D, Bb → G, C → A, Dm → Bm (바레)
      final third = CapoAdvisor.at(3, inF, key: 'F', shift: 0);
      expect(third.barres, 2);
      expect(third.barreChords, ['Bm']);

      // 카포 5: F → C, Bb → F (바레), C → G, Dm → Am
      final fifth = CapoAdvisor.at(5, inF, key: 'F', shift: 0);
      expect(fifth.barres, 2);
      expect(fifth.barreChords, ['F']);
    });

    test('플랫 키가 되면 코드 이름도 플랫으로 적는다', () {
      // E 키의 곡을 반음 올리면 F 키: A → Bb (A#이 아니라), E → F.
      final up = CapoAdvisor.at(0, ['A', 'A', 'E'], key: 'E', shift: 1);
      expect(up.barreChords, ['Bb', 'F']);
      expect(up.barres, 3);
    });

    test('곡에 적힌 카포와 키 바꾸기를 같이 본다', () {
      // G 모양으로 적고 카포 2인 곡 (소리는 A). 카포를 빼면 A, D, E 모양이 돼요.
      const chords = ['G', 'C', 'D', 'G'];
      expect(CapoAdvisor.at(2, chords, key: 'G', shift: 2).barres, 0);
      expect(CapoAdvisor.at(0, chords, key: 'G', shift: 2).barres, 0);
      // 카포 1: F#, B, C# 모양 (전부 바레)
      expect(CapoAdvisor.at(1, chords, key: 'G', shift: 2).barres, 4);
      // 한 음 올린 것(+2)은 카포를 2칸 올린 것과 같은 모양이에요.
      expect(CapoAdvisor.at(4, chords, key: 'G', shift: 4).barres, 0);
    });

    test('플랫 키에서는 플랫 이름으로 센다', () {
      final option = CapoAdvisor.at(0, ['Bb', 'Eb'], key: 'Bb', shift: 0);
      expect(option.barreChords, containsAll(['Bb', 'Eb']));
    });
  });

  group('더 쉬운 자리', () {
    test('바레 코드가 가장 적은 자리, 같으면 카포가 낮은 쪽', () {
      final best = CapoAdvisor.better(inF, key: 'F', shift: 0, current: 0)!;
      expect(best.capo, 3);
      expect(best.barres, 2);
      final now = CapoAdvisor.at(0, inF, key: 'F', shift: 0);
      expect(
        CapoAdvisor.describe(now, best),
        '카포를 3번 칸에 두면 바레 코드를 6번 → 2번만 쳐요',
      );
    });

    test('이미 가장 쉬운 자리면 권하지 않는다', () {
      expect(
        CapoAdvisor.better(inF, key: 'F', shift: 0, current: 3),
        isNull,
        reason: '카포 5도 바레 코드가 2번이라 더 쉽지 않아요',
      );
      expect(
        CapoAdvisor.better(
          ['G', 'C', 'D', 'Em'],
          key: 'G',
          shift: 0,
          current: 0,
        ),
        isNull,
      );
      expect(CapoAdvisor.better([], key: 'G', shift: 0, current: 0), isNull);
    });

    test('한 번 덜 치는 정도로는 권하지 않는다', () {
      // F가 한 번만 나와요. 카포 1이면 E 모양이 되지만, 한 번 때문에 옮기라고 하지 않아요.
      expect(
        CapoAdvisor.better(
          ['C', 'G', 'Am', 'F'],
          key: 'C',
          shift: 0,
          current: 0,
        ),
        isNull,
      );
      expect(
        CapoAdvisor.better(
          ['C', 'F', 'G', 'F', 'Am', 'F'],
          key: 'C',
          shift: 0,
          current: 0,
        ),
        isNotNull,
      );
    });

    test('카포를 빼는 쪽이 쉬우면 빼라고 한다', () {
      // E 모양으로 적고 카포 1인 곡을, 카포 0에서 F 모양으로 보고 있을 때는 아니고:
      // 지금 카포 4에서 보는 모양이 바레투성이이고 카포 0이 개방 코드일 때.
      const chords = ['G', 'C', 'D', 'G', 'C', 'D'];
      final now = CapoAdvisor.at(1, chords, key: 'G', shift: 0);
      expect(now.barres, 6);
      final best = CapoAdvisor.better(chords, key: 'G', shift: 0, current: 1)!;
      expect(best.capo, 0);
      expect(
        CapoAdvisor.describe(now, best),
        '카포를 빼면 바레 코드 없이 칠 수 있어요 (지금은 6번)',
      );
    });
  });

  group('곡 화면', () {
    const song = Song(
      id: 'f',
      title: '바레 많은 곡',
      artist: '시험',
      originalKey: 'F',
      sheet: '[F]가 [Bb]나 [F]다 [C]라 [Dm]마 [Bb]바 [F]사 [C]아 [Dm]자 [F]차',
    );

    Future<void> open(WidgetTester tester, Song song) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SongDetailScreen(
            song: song,
            repository: const LocalSongRepository(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('더 쉬운 카포 자리를 알려 주고, 누르면 카포와 운지가 바뀐다', (tester) async {
      await open(tester, song);
      expect(find.textContaining('키 F (원키) · 카포 없음'), findsOneWidget);
      final hint = find.textContaining('카포를 3번 칸에 두면 바레 코드를 6번 → 2번만 쳐요');
      expect(hint, findsOneWidget);

      await tester.tap(hint);
      await tester.pumpAndSettle();
      // 소리는 그대로, 모양만 바뀌어요.
      expect(find.textContaining('키 F (원키) · 카포 3'), findsOneWidget);
      expect(find.textContaining('눌러서 바꾸기'), findsNothing);
      expect(find.text('Bm'), findsWidgets);
    });

    testWidgets('개방 코드로 칠 수 있는 곡에는 아무 말도 하지 않는다', (tester) async {
      await open(
        tester,
        const Song(
          id: 'g',
          title: '쉬운 곡',
          artist: '시험',
          originalKey: 'G',
          sheet: '[G]가 [C]나 [D]다 [Em]라',
        ),
      );
      expect(find.textContaining('눌러서 바꾸기'), findsNothing);
    });

    testWidgets('관리자가 아니면 보이지 않는다 (아직 시험 중)', (tester) async {
      AdminAuth.canEdit.value = false;
      await open(tester, song);
      expect(find.textContaining('눌러서 바꾸기'), findsNothing);
    });
  });
}
