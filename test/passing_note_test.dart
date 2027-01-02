import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/chord_tones.dart';
import 'package:korean_chord_app/practice/string_check.dart';

/// 음마다 울릴 확률: [loud]에 적힌 음만 그 값, 나머지는 거의 0.
Float64List notes(Map<int, double> loud) {
  final out = Float64List(45)..fillRange(0, 45, 0.02);
  loud.forEach((midi, p) => out[midi - 40] = p);
  return out;
}

void main() {
  // C 코드: C3 E3 G3 C4 E4. D4(62)는 코드에 없는 음, B3(59)는 G 코드의 음.
  const c = {48: 0.95, 52: 0.95, 55: 0.95, 60: 0.95, 64: 0.95};
  final cTones = ChordTones.expected('C')!;
  final gTones = ChordTones.expected('G')!;

  /// C 코드를 [frames]조각 듣는 동안, [extra] 음이 처음 [extraFrames]조각에만 같이 들려요.
  NoteAccumulator hear(int frames, int extra, int extraFrames) {
    final acc = NoteAccumulator();
    for (var i = 0; i < frames; i++) {
      acc.add(notes({...c, if (i < extraFrames) extra: 0.97}));
    }
    return acc;
  }

  ChordJudgement judge(NoteAccumulator acc, {Set<int> carried = const {}}) =>
      StringCheck.judge(
        acc.heard,
        cTones,
        null,
        held: acc.held,
        frames: acc.frames,
        carried: carried,
      );

  group('잠깐 스친 음', () {
    test('코드에 없는 음이 한 조각만 들렸으면 틀렸다고 하지 않는다', () {
      final j = judge(hear(12, 62, 1));
      expect(j.verdict, ChordVerdict.good);
      expect(j.foreign, isEmpty);
    });

    test('코드에 없는 음이 계속 들렸으면 맞다고 하지 않는다', () {
      final j = judge(hear(12, 62, 12));
      expect(j.verdict, ChordVerdict.close);
      expect(j.foreign, {2});
    });

    test('몇 조각 넘게 이어졌으면 계속 들린 것으로 본다', () {
      // 한 조각은 앞뒤와 섞어서 보니까, 또렷한 조각이 기준보다 넉넉히 많을 때.
      final j = judge(hear(12, 62, StringCheck.foreignFrames + 2));
      expect(j.verdict, ChordVerdict.close);
    });

    test('들은 조각이 적으면 그 조각 수만큼만 요구한다', () {
      final j = judge(hear(2, 62, 2));
      expect(j.verdict, isNot(ChordVerdict.good));
    });

    test('앞 코드의 음은 한 조각만 들려도 그대로 센다 (늦게 바꾼 것일 수 있어서)', () {
      // 앞 칸이 G 코드였고, 그 음(B)이 이 칸 첫머리에 잠깐 들렸어요.
      final acc = hear(12, 59, 1);
      expect(judge(acc).verdict, ChordVerdict.good);
      final j = judge(acc, carried: gTones.allowed);
      expect(j.verdict, ChordVerdict.close);
      expect(j.foreign, {11});
    });

    test('조각 수를 주지 않으면 예전처럼 한 번만 또렷해도 센다', () {
      final acc = hear(12, 62, 1);
      final j = StringCheck.judge(acc.heard, cTones, null);
      expect(j.verdict, ChordVerdict.close);
    });

    test('다시 들을 때는 세어 둔 조각 수도 지운다', () {
      final acc = hear(12, 62, 12)..reset();
      expect(acc.held.every((v) => v == 0), isTrue);
    });
  });

  group('옥타브를 바꿔 가며 이어진 틀린 음', () {
    test('같은 음이름이 두 옥타브에 나눠서 이어져도 계속 울린 음으로 본다', () {
      // D3(50) 두 조각, 이어서 D4(62) 세 조각. 앞뒤 조각과 섞어서 보기 때문에 D4는
      // 마지막 조각에서만 또렷해요. 음 하나씩 세면 2조각, 1조각이라 둘 다 "잠깐"이에요.
      final acc = NoteAccumulator();
      for (var i = 0; i < 7; i++) {
        acc.add(
          notes({...c, if (i < 2) 50: 0.97, if (i >= 2 && i < 5) 62: 0.97}),
        );
      }
      expect(judge(acc).foreign, {2});
    });
  });

  group('소리로 따라가기: 다음 코드로 넘어갔는지 (StringCheck.movedTo)', () {
    // C → G: G에만 있는 음은 D, B. C에만 있는 음은 C, E. 두 코드에 다 있는 음은 G.
    final cSet = cTones.allowed, gSet = gTones.allowed;
    const g = {43: 0.95, 47: 0.95, 50: 0.95, 55: 0.95, 59: 0.95, 67: 0.95};

    test('지금 코드만 울리면 넘어가지 않았다', () {
      expect(StringCheck.movedTo(notes(c), cSet, gSet), isFalse);
    });

    test('다음 코드가 울리면 넘어갔다', () {
      expect(StringCheck.movedTo(notes(g), cSet, gSet), isTrue);
    });

    test('다음 코드를 쳤는데 줄 하나가 덜 울려도 넘어갔다', () {
      final weak = {...g}..[59] = 0.05;
      // B는 3번 줄 개방(55 → G)이 아니라 5번 줄 2프렛(47)에도 있어요.
      expect(StringCheck.movedTo(notes(weak), cSet, gSet), isTrue);
    });

    test('지금 코드를 치는 중에 지나가는 음 하나(D)가 스쳐도 넘어가지 않는다', () {
      expect(StringCheck.movedTo(notes({...c, 62: 0.6}), cSet, gSet), isFalse);
    });

    test('두 코드에 다 있는 음(G)만 크게 들리면 넘어가지 않는다', () {
      expect(
        StringCheck.movedTo(notes({55: 0.99, 67: 0.99}), cSet, gSet),
        isFalse,
      );
    });

    test('다음 코드에만 있는 음이 없으면 (C7 → C) 음으로 가를 수 없다', () {
      final c7 = ChordTones.expected('C7')!.allowed;
      expect(StringCheck.movedTo(notes(c), c7, cSet), isNull);
    });

    test('지금 칸이 쉬는 칸이면 다음 코드의 음이 들리는지만 본다', () {
      expect(StringCheck.movedTo(notes(g), const {}, gSet), isTrue);
      expect(StringCheck.movedTo(notes(const {}), const {}, gSet), isFalse);
    });
  });
}
