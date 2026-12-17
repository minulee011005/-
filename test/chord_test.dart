import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/chord/chord_shapes.dart';
import 'package:korean_chord_app/chord/chord_sheet_parser.dart';
import 'package:korean_chord_app/chord/chord_transposer.dart';
import 'package:korean_chord_app/utils/hangul_search.dart';
import 'package:korean_chord_app/widgets/chord_sheet_view.dart';

void main() {
  group('ChordTransposer', () {
    test('기본 코드 옮기기', () {
      expect(ChordTransposer.transposeChord('G', 2), 'A');
      expect(ChordTransposer.transposeChord('B', 1), 'C');
      expect(ChordTransposer.transposeChord('C', -1), 'B');
      expect(ChordTransposer.transposeChord('Am7', 3), 'Cm7');
      expect(ChordTransposer.transposeChord('F#m7b5', 1), 'Gm7b5');
    });
    test('플랫 표기', () {
      expect(ChordTransposer.transposeChord('C', 1, useFlats: true), 'Db');
      expect(ChordTransposer.transposeChord('Bb', 2), 'C');
    });
    test('분수 코드', () {
      expect(ChordTransposer.transposeChord('C/E', 2), 'D/F#');
    });
    test('키 이름', () {
      expect(ChordTransposer.transposeKey('C', 1), 'Db');
      expect(ChordTransposer.transposeKey('G', 1), 'Ab');
      expect(ChordTransposer.transposeKey('Am', 1), 'Bbm');
      expect(ChordTransposer.transposeKey('Am', -2), 'Gm');
      expect(ChordTransposer.transposeKey('G', -7), 'C');
    });
    test('코드가 아닌 글자는 그대로', () {
      expect(ChordTransposer.transposeChord('N.C.', 2), 'N.C.');
    });
  });

  group('ChordSheetParser', () {
    test('한 줄 나누기', () {
      expect(ChordSheetParser.parseLine('[G]아리랑 [C]아라리[G]요'), const [
        ChordSegment('G', '아리랑 '),
        ChordSegment('C', '아라리'),
        ChordSegment('G', '요'),
      ]);
      expect(ChordSheetParser.parseLine('I [G]once'), const [
        ChordSegment(null, 'I '),
        ChordSegment('G', 'once'),
      ]);
    });
    test('구간과 빈 줄', () {
      final lines = ChordSheetParser.parse('# 1절\n[G]가\n\n끝');
      expect(lines[0], isA<SectionLine>());
      expect(lines[1], isA<LyricLine>());
      expect(lines[2], isA<BlankLine>());
    });
  });

  group('HangulSearch', () {
    test('초성 검색', () {
      expect(HangulSearch.matches('아리랑', 'ㅇㄹㄹ'), isTrue);
      expect(HangulSearch.matches('도라지 타령', 'ㅌㄹ'), isTrue);
      expect(HangulSearch.matches('도라지 타령', '라지타'), isTrue);
      expect(HangulSearch.matches('아리랑', 'ㄷ'), isFalse);
      expect(HangulSearch.matches('Amazing Grace', 'grace'), isTrue);
    });
  });

  group('ChordShapes', () {
    test('개방 코드', () {
      expect(ChordShapes.lookup('G')!.frets, [3, 2, 0, 0, 0, 3]);
      expect(ChordShapes.lookup('Am')!.frets, [-1, 0, 2, 2, 1, 0]);
      expect(ChordShapes.lookup('C/E')!.frets, [0, 3, 2, 0, 1, 0]);
      expect(ChordShapes.lookup('C/D')!.frets, [-1, -1, 0, 0, 1, 0]);
    });
    test('바레 코드', () {
      final f = ChordShapes.lookup('F')!;
      expect(f.frets, [1, 3, 3, 2, 1, 1]);
      expect(f.barre, 1);
      expect(ChordShapes.lookup('Bm')!.frets, [-1, 2, 4, 4, 3, 2]);
      expect(ChordShapes.lookup('Bbm7')!.frets, [-1, 1, 3, 1, 2, 1]);
      expect(ChordShapes.lookup('F#m')!.frets, [2, 4, 4, 2, 2, 2]);
    });
    test('이번에 추가한 코드', () {
      expect(ChordShapes.lookup('BbM7')!.frets, [-1, 1, 3, 2, 3, 1]);
      expect(ChordShapes.lookup('Gsus4')!.frets, [3, 3, 0, 0, 1, 3]);
      expect(ChordShapes.lookup('CM7')!.frets, [-1, 3, 2, 0, 0, 0]);
      expect(ChordShapes.lookup('D7sus4')!.frets, [-1, -1, 0, 2, 1, 3]);
      expect(ChordShapes.lookup('Dsus4')!.frets, [-1, -1, 0, 2, 3, 3]);
      expect(ChordShapes.lookup('F2')!.frets, [-1, -1, 3, 0, 1, 1]);
      expect(ChordShapes.lookup('D/F#')!.frets, [2, -1, 0, 2, 3, 2]);
      expect(ChordShapes.lookup('Am7/G')!.frets, [3, 0, 2, 0, 1, 0]);
      expect(ChordShapes.lookup('F(Dm7)')!.frets, [1, 3, 3, 2, 1, 1]);
      expect(ChordTransposer.transposeChord('F(Dm7)', 2), 'G(Em7)');
    });
    test('모르는 코드', () {
      expect(ChordShapes.lookup('N.C.'), isNull);
    });
  });

  test('마이너 메이저 세븐(mM7) 운지', () {
    expect(ChordShapes.lookup('DmM7')!.frets, [-1, -1, 0, 2, 2, 1]);
    expect(ChordShapes.lookup('BmM7')!.frets, [-1, 2, 4, 3, 3, 2]);
  });

  test('Bm7은 Bm 바레에서 새끼손가락을 뗀 모양', () {
    final s = ChordShapes.lookup('Bm7')!;
    expect(s.frets, [-1, 2, 4, 2, 3, 2]);
    expect(s.barre, 2);
  });

  test('N.C.는 반주 없음 표시', () {
    expect(isNoChord('N.C.'), isTrue);
    expect(isNoChord('nc'), isTrue);
    expect(isNoChord('C'), isFalse);
  });

  test('F#7-5, Am/Ab 운지', () {
    expect(ChordShapes.lookup('F#7-5')!.frets, [2, -1, 2, 3, 1, -1]);
    expect(ChordShapes.lookup('Am/Ab')!.frets, [4, -1, 2, 2, 1, 0]);
  });

  test('(High)를 붙이면 바레 코드', () {
    final s = ChordShapes.lookup('G(High)')!;
    expect(s.frets, [3, 5, 5, 4, 3, 3]);
    expect(s.barre, 3);
  });

  test('C#m7-5/E는 Em6와 같은 045450 운지', () {
    expect(ChordShapes.lookup('C#m7-5/E')!.frets, [0, 4, 5, 4, 5, 0]);
    expect(ChordShapes.lookup('Em6')!.frets, [0, 4, 5, 4, 5, 0]);
  });

  test('E 계열 운지: Eadd9, Eadd9/G#, Esus4, Asus2/E, Esus2', () {
    expect(ChordShapes.lookup('Eadd9')!.frets, [0, 2, 4, 1, 0, 0]);
    expect(ChordShapes.lookup('Eadd9/G#')!.frets, [4, -1, 4, 4, 0, 0]);
    expect(ChordShapes.lookup('Esus4')!.frets, [0, 2, 2, 2, 0, 0]);
    expect(ChordShapes.lookup('Asus2/E')!.frets, [0, 0, 2, 2, 0, 0]);
    expect(ChordShapes.lookup('Esus2')!.frets, [0, 2, 4, 4, 0, 0]);
  });

  test('미누 님이 정한 운지: E9, G#m7, A9, Esus2', () {
    expect(ChordShapes.lookup('E9')!.frets, [0, 2, 4, 1, 0, 0]);
    expect(ChordShapes.lookup('G#m7')!.frets, [4, 0, 4, 4, 0, 0]);
    expect(ChordShapes.lookup('A9')!.frets, [0, 0, 2, 2, 0, 0]);
    expect(ChordShapes.lookup('Esus2')!.frets, [0, 2, 4, 4, 0, 0]);
    expect(ChordShapes.lookup('F#m11')!.frets, [2, 0, 2, 2, 0, 0]);
  });

  test('사전에 없는 코드 종류도 바레 모양으로 만들어요', () {
    expect(ChordShapes.lookup('C#7sus4')!.frets, [-1, 4, 6, 4, 7, 4]);
    expect(ChordShapes.lookup('C#7')!.frets, [-1, 4, 6, 4, 6, 4]);
    for (final q in [
      '7sus4',
      '6',
      'm6',
      '9',
      'm9',
      '13',
      'add9',
      'm11',
      '7b5',
      'm7b5',
      'dim',
      'dim7',
      'aug',
      'sus2',
      'o',
      '+',
      'ø',
    ]) {
      for (final r in [
        'C',
        'C#',
        'D',
        'Eb',
        'E',
        'F',
        'F#',
        'G',
        'Ab',
        'A',
        'Bb',
        'B',
      ]) {
        expect(ChordShapes.lookup('$r$q'), isNotNull, reason: '$r$q');
      }
    }
    // 직접 정한 운지는 그대로
    expect(ChordShapes.lookup('E9')!.frets, [0, 2, 4, 1, 0, 0]);
    expect(ChordShapes.lookup('A9')!.frets, [0, 0, 2, 2, 0, 0]);
  });
}
