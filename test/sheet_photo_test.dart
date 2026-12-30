import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/chord/sheet_editing.dart';
import 'package:korean_chord_app/transcribe/sheet_photo.dart';
import 'package:korean_chord_app/transcribe/sheet_photo_parser.dart';
import 'package:korean_chord_app/transcribe/sheet_photo_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// 브라우저의 글자 읽기(web/sheet_photo.js)가 실제로 돌려준 결과 (test/fixtures/).
/// clean: 화면 캡처 그림.
/// photo: 같은 악보를 3.5도 기울이고, 비스듬히 찍은 것처럼 찌그러뜨리고,
///        흐리게 하고, 한쪽을 어둡게 해서 사진처럼 바꾼 그림.
/// mixed: 영어 가사·한글 가사·코드만 있는 줄이 섞인 다른 글꼴의 악보를 같은 식으로 바꾼 그림.
OcrPage fixture(String name) => OcrPage.fromJson(
  File('test/fixtures/sheet_photo_$name.json').readAsStringSync(),
);

void main() {
  group('코드 이름 알아보기', () {
    test('코드 이름은 코드로 봐요', () {
      for (final chord in [
        'C', 'Am', 'F#m7', 'Bb', 'D7', 'Gsus4', 'C7sus4', 'Cadd9', 'Cmaj7', //
        'CM7', 'Bm7b5', 'Edim', 'Caug', 'D/F#', 'G/B', 'A6', 'E9',
      ]) {
        expect(SheetPhotoParser.isChord(chord), isTrue, reason: chord);
      }
    });

    test('잘못 읽힌 글자나 낱말은 코드가 아니에요', () {
      for (final text in [
        'i',
        'j2+',
        'FE212-G-Ca2',
        'Capo',
        'Key',
        '6',
        '07',
      ]) {
        expect(SheetPhotoParser.isChord(text), isFalse, reason: text);
      }
    });
  });

  group('읽은 줄을 악보 글로 바꾸기', () {
    // 시험 그림에서 코드 글자의 왼쪽 끝이 놓인 자리 그대로예요.
    // (예: D7은 '넘'이 끝나고 '어'가 시작하는 곳 위에 있어요.)
    const song =
        '[G]아리랑 아리랑 아[C]라리요 [G]\n'
        '[G]아리랑 고개로 넘[D7]어간다 [G]\n'
        '[Em]나를 버리고 가[C]시는 님은 [G]\n'
        '[G]십리도 못가[Bm]서 발병난[F#m7]다 [G]';

    test('화면 캡처: 코드 줄을 아래 가사 줄에 끼워 넣어요', () {
      final sheet = SheetPhotoParser.toSheet(fixture('clean'));
      final lines = sheet.split('\n');
      expect(lines.first, '아리랑');
      expect(lines.sublist(lines.length - 4).join('\n'), song);
    });

    test('사진처럼 기울고 흐린 그림에서도 같은 악보가 나와요', () {
      final sheet = SheetPhotoParser.toSheet(fixture('photo'));
      final lines = sheet.split('\n');
      expect(lines.sublist(lines.length - 4).join('\n'), song);
    });

    test('영어 가사, 촘촘한 코드, 코드만 있는 줄, 문단 띄움도 읽어요', () {
      final sheet = SheetPhotoParser.toSheet(fixture('mixed'));
      // 코드 31개는 모두 맞고, 가사에서는 '청포' 한 낱말만 잘못 읽혔어요 (YX).
      expect(
        sheet,
        'Amazing Grace\n'
        'John Newton - Key G - 3/4\n'
        '[G]Amazing grace [G7]how swee[C]t the sou[G]nd\n'
        '[G]That saved a wretch [Em]like me [D] [D7]\n'
        '[G]I once was l[G7]ost but n[C]ow am fo[G]und\n'
        '[Em]Was blind bu[D/F#]t now I [G]see\n'
        '\n'
        '[Am]새야 새야 [Dm]파랑새야 [G7]녹두밭에 [C]앉지 마라\n'
        '[F]녹두꽃이 [Bb]떨어지면 [E7]YX [Am]장수 울고 간다\n'
        '\n'
        '[C#m] [F#m7] [B7] [E]\n'
        '[Asus4] [A] [Dmaj7] [Gadd9]',
      );
    });

    test('C를 ( 나 c 로 잘못 읽어도 코드 줄 안에서는 C로 봐요', () {
      const page = OcrPage([
        OcrLine('G ( G', 10, 10, 300, 30, [
          OcrWord('G', 10, 25, 90, 'G'),
          OcrWord('', 150, 165, 0, '('),
          OcrWord('G', 285, 300, 90, '6'),
        ]),
        OcrLine('G Cc', 10, 40, 300, 60, [
          OcrWord('G', 10, 25, 90, '6'),
          OcrWord('', 150, 165, 0, 'Cc'),
        ]),
      ]);
      expect(SheetPhotoParser.toSheet(page), '[G] [C] [G]\n[G] [C]');
    });

    test('다시 읽은 글자에 자신이 없으면 처음 읽은 코드 이름을 써요', () {
      const page = OcrPage([
        OcrLine('Em C G', 10, 10, 300, 30, [
          OcrWord('Em', 10, 40, 95, 'Em'),
          OcrWord('G', 150, 165, 0, 'C'), // 다시 읽기가 C를 G로 (확신 0)
          OcrWord('G', 285, 300, 92, '6'),
        ]),
      ]);
      expect(SheetPhotoParser.toSheet(page), '[Em] [C] [G]');
    });

    test('가사 없이 코드만 있는 줄은 코드만 적어요', () {
      const page = OcrPage([
        OcrLine('6 [의 6', 10, 10, 300, 30, [
          OcrWord('G', 10, 25),
          OcrWord('C', 150, 165),
          OcrWord('G', 285, 300),
        ]),
        OcrLine('Em 6', 10, 40, 200, 60, [
          OcrWord('Em', 10, 40),
          OcrWord('C', 185, 200),
        ]),
        OcrLine('아리랑 아리랑', 10, 66, 170, 90),
      ]);
      expect(SheetPhotoParser.toSheet(page), '[G] [C] [G]\n[Em]아리랑 아리랑 [C]');
    });

    test('줄 사이가 넓으면 빈 줄을 넣고, 가사에 섞인 괄호는 빼요', () {
      const page = OcrPage([
        OcrLine('아리랑 [아리랑]', 10, 10, 200, 34),
        OcrLine('아라리요', 10, 40, 110, 64),
        OcrLine('아리랑 고개로', 10, 130, 180, 154),
      ]);
      expect(SheetPhotoParser.toSheet(page), '아리랑 아리랑\n아라리요\n\n아리랑 고개로');
    });

    test('짧은 한글 가사는 코드로 잘못 보지 않아요', () {
      const page = OcrPage([
        OcrLine('아', 10, 10, 34, 34, [OcrWord('A', 10, 34, 20)]),
      ]);
      expect(SheetPhotoParser.toSheet(page), '아');
    });

    test('바꾼 악보 글은 곡 등록 화면의 줄로 풀려요', () {
      final lines = EditLine.parse(SheetPhotoParser.toSheet(fixture('clean')));
      final last = lines.last;
      expect(last.lyric.trim(), '십리도 못가서 발병난다');
      expect(last.chords, ['G', 'Bm', 'F#m7', 'G']);
    });
  });

  group('사진에서 악보 읽기 창', () {
    Future<void> open(
      WidgetTester tester, {
      required SheetPhotoReader read,
      required void Function(List<EditLine>? lines) got,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    got(await showSheetPhotoSheet(context, read: read)),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }

    testWidgets('사진을 읽으면 미리 보여 주고, 넣기를 누르면 줄로 돌려준다', (tester) async {
      List<EditLine>? lines;
      await open(
        tester,
        read: ({onStage}) async {
          onStage?.call(SheetPhotoStage.reading);
          return '[G]아리랑 아리랑 아[C]라리요';
        },
        got: (l) => lines = l,
      );
      expect(find.text('악보에 넣기'), findsNothing);
      await tester.tap(find.text('사진 고르기'));
      await tester.pumpAndSettle();
      expect(find.text('[G]아리랑 아리랑 아[C]라리요'), findsOneWidget);

      await tester.tap(find.text('악보에 넣기'));
      await tester.pumpAndSettle();
      expect(lines!.single.chords, ['G', 'C']);
      expect(lines!.single.lyric, '아리랑 아리랑 아라리요');
    });

    testWidgets('고르지 않으면 그대로, 못 읽거나 글자가 없으면 알려 준다', (tester) async {
      String? Function() result = () => null;
      await open(tester, read: ({onStage}) async => result(), got: (_) {});
      await tester.tap(find.text('사진 고르기'));
      await tester.pumpAndSettle();
      expect(find.text('사진 고르기'), findsOneWidget);

      result = () => '';
      await tester.tap(find.text('사진 고르기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('글자를 찾지 못했어요'), findsOneWidget);

      result = () => throw const SheetPhotoException();
      await tester.tap(find.text('사진 고르기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('사진을 읽지 못했어요'), findsOneWidget);
      expect(find.text('악보에 넣기'), findsNothing);
    });
  });
}
