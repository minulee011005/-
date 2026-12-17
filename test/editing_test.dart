import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/chord/sheet_editing.dart';

void main() {
  test('악보를 풀었다 다시 합치면 그대로', () {
    const sheet = '[G]아리랑 [C]아리랑\n\n[G] [D] [Em]\n';
    final lines = EditLine.parse(sheet);
    expect(lines.length, 3);
    expect(lines[0].chords, ['G', 'C']);
    expect(lines[0].positions, [0, 4]);
    expect(lines[1].blank, isTrue);
    expect(lines[2].hasLyric, isFalse);
    expect(EditLine.join(lines), sheet);
  });

  test('코드만 있던 줄에 가사를 쓰고 글자에 코드 붙이기', () {
    final line = EditLine.parse('[G] [D] [Em]').single;
    line.setLyric('가나다라');
    line.positions[0] = 0;
    line.positions[1] = 2;
    expect(line.toSheet(), '[G]가나[D]다라 [Em]');
    line.positions[2] = 4;
    expect(line.toSheet(), '[G]가나[D]다라[Em]');
  });

  test('코드 목록 바꾸기', () {
    final line = EditLine(lyric: '가나', chords: ['G', 'C'], positions: [0, 1]);
    line.setChordsText('G C D');
    expect(line.chords, ['G', 'C', 'D']);
    expect(line.positions, [0, 1, null]);
    expect(line.toSheet(), '[G]가[C]나 [D]');
  });

  test('빈 새 줄에 코드를 입력해도 오류가 없다', () {
    final line = EditLine();
    line.setChordsText('G C D');
    line.setLyric('가나다라');
    line.positions[1] = 2;
    expect(line.toSheet(), '가나[C]다라 [G] [D]');
  });
}
