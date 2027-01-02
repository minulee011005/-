// 네 번째 검토에서 나온 테스트: TimingScore.estimate 의 [starts] 규칙이 적어 둔 대로인지 여러 경우로 확인해요.
// ignore_for_file: avoid_print
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/timing_judge.dart';

TimingJudgement hit(double offset, double grid) {
  final o = TimingJudge.wrap(offset, grid);
  return TimingJudgement(o, TimingJudge.verdictOf(o, grid), grid: grid);
}

/// 기기 지연은 늦는 쪽이라고 읽은 값의 크기 (timing_judge.dart 의 _lateSide 와 같게).
double size(double v, double grid) {
  while (v < -grid / 4) {
    v += grid;
  }
  while (v >= grid * 3 / 4) {
    v -= grid;
  }
  return v.abs();
}

void main() {
  test('첫 타격으로는 덜 밀린 쪽으로만 옮기고, 조건이 안 되면 그대로 둔다', () {
    final random = math.Random(7);
    var cases = 0, moved = 0;
    final broken = <String>[];
    for (var round = 0; round < 6000; round++) {
      final grid = const [0.1875, 0.25, 0.3, 0.375][random.nextInt(4)];
      final d = (random.nextDouble() - 0.25) * grid; // -grid/4 ~ 3grid/4
      final onBeat = 4 + random.nextInt(30), between = random.nextInt(34);
      final jitter = random.nextDouble() * 0.012;
      double wobble() => (random.nextDouble() * 2 - 1) * jitter;
      final hits = [
        for (var i = 0; i < onBeat; i++) hit(d + wobble(), grid),
        for (var i = 0; i < between; i++) hit(d + grid / 2 + wobble(), grid),
      ]..shuffle(random);
      final nStarts = random.nextInt(9);
      final onSide = random.nextInt(nStarts + 1);
      final starts = [
        for (var i = 0; i < nStarts; i++)
          d + (i < onSide ? 0 : grid / 2) + wobble(),
      ];
      final plain = TimingScore.estimate(hits, notByChance: 6);
      final voted = TimingScore.estimate(hits, notByChance: 6, starts: starts);
      if ((plain == null) != (voted == null)) {
        broken.add('찾고 못 찾고가 달라짐: grid=$grid d=$d $onBeat/$between $starts');
        continue;
      }
      if (plain == null || voted == null) continue;
      cases++;
      // 같은 무리를 조금 다르게 다듬은 것(몇 ms)은 옮긴 것이 아니에요.
      final same = TimingJudge.wrap(plain.shift - voted.shift, grid).abs() < 0.01;
      if (same) continue;
      moved++;
      final why =
          'grid=$grid d=${d.toStringAsFixed(3)} 박 위 $onBeat, 사이 $between, '
          '첫 타격 ${starts.map((s) => s.toStringAsFixed(3)).toList()} → '
          '${plain.shift.toStringAsFixed(3)}(${plain.period.toStringAsFixed(3)}) → '
          '${voted.shift.toStringAsFixed(3)}(${voted.period.toStringAsFixed(3)})';
      // 1. 옮겼으면 덜 밀린 쪽으로.
      if (size(voted.shift, grid) > size(plain.shift, grid) + 0.01) {
        broken.add('더 밀린 쪽으로 옮김: $why');
      }
      // 2. 첫 타격이 세 번은 돼야 하고 2:1로 모여 있어야 해요.
      final a = onSide, b = nStarts - onSide;
      final big = math.max(a, b), small = math.min(a, b);
      if (big < 3 || big < 2 * small) broken.add('조건이 안 되는데 옮김: $why');
      // 4. 옮긴 곳은 첫 타격이 모여 있는 쪽이어야 해요.
      final near = starts
          .where(
            (at) => TimingJudge.wrap(at - voted.shift, grid).abs() <= grid / 4,
          )
          .length;
      if (near * 2 < nStarts) broken.add('첫 타격이 없는 쪽으로 옮김: $why');
      // 3. 옮긴 곳은 반 칸 옆이어야 해요.
      final gap = TimingJudge.wrap(voted.shift - plain.shift, grid).abs();
      if ((gap - grid / 2).abs() > 0.02) broken.add('반 칸이 아닌 만큼 옮김: $why');
    }
    print('찾은 경우 $cases, 옮긴 경우 $moved, 어긋난 경우 ${broken.length}');
    expect(broken.take(12).toList(), isEmpty);
  });

  test('한쪽만 많이 쳐서 그쪽이 눈금으로 보일 때 (8분음표 눈금에서 찾았을 때): 반대쪽이 4분의 1은 돼야 옮긴다', () {
    const grid = 0.3;
    for (final between in [2, 4, 6, 7, 8, 9, 10, 12]) {
      final hits = [
        for (var i = 0; i < 32; i++) hit(0.15, grid),
        for (var i = 0; i < between; i++) hit(0.0, grid),
      ];
      final found = TimingScore.estimate(hits, starts: [0.0, 0.0, 0.0, 0.0])!;
      print('32:$between → ${found.shift.toStringAsFixed(3)} (${found.period})');
      expect(
        found.shift,
        closeTo(between * 4 >= 32 ? 0.0 : 0.15, 0.005),
        reason: '32:$between',
      );
    }
  });
}
