import 'dart:math' as math;

/// 박자 판정 결과.
enum TimingVerdict {
  /// 정박
  onTime,

  /// 조금 빨라요
  early,

  /// 조금 느려요
  late,

  /// 박자에서 많이 벗어났어요
  off,
}

class TimingJudgement {
  const TimingJudgement(
    this.offset,
    this.verdict, {
    this.grid = 0,
    this.offBeat = false,
  });

  /// 가장 가까운 박자 눈금에서 벗어난 정도(초). 음수면 빨리 친 것.
  final double offset;
  final TimingVerdict verdict;

  /// 박자 눈금 사이의 간격(초). 모르면 0.
  final double grid;

  /// 가장 가까운 눈금이 박과 박 사이(8분음표의 "엔")인지. 기기 지연이 있으면 박에 친
  /// 것도 이렇게 적힐 수 있으니 이 값만 보지 말고 [beatPhase]로 위치를 봐요.
  final bool offBeat;

  int get offsetMs => (offset * 1000).round();

  /// 박 하나 안에서의 위치(초): 박에 쳤으면 0 언저리, "엔"에 쳤으면 [grid] 언저리.
  /// 기기 지연이 있으면 둘 다 같은 만큼 밀려요.
  double get beatPhase => offset + (offBeat ? grid : 0);
}

/// 줄을 친 순간이 메트로놈 박자에 맞는지 판정해요.
class TimingJudge {
  /// 정박으로 봐 주는 범위(초).
  static const goodWindow = 0.05;

  /// 조금 빠름/느림으로 봐 주는 범위(초).
  static const fairWindow = 0.1;

  /// [onset]: 친 시각, [lastBeat]: 가장 최근 박의 시각, [interval]: 한 박 길이(초).
  /// [subdivision]: 한 박을 몇으로 나눠 볼지. 2면 8분음표 눈금이에요
  /// (다운·업 스트로크를 섞어 쳐도 틀렸다고 하지 않게).
  static TimingJudgement judge({
    required double onset,
    required double lastBeat,
    required double interval,
    int subdivision = 2,
  }) {
    final grid = interval / subdivision;
    var offset = (onset - lastBeat) % grid;
    if (offset >= grid / 2) offset -= grid;

    final index = ((onset - lastBeat - offset) / grid).round();
    return TimingJudgement(
      offset,
      verdictOf(offset, grid),
      grid: grid,
      offBeat: subdivision == 2 && index.isOdd,
    );
  }

  /// 눈금에서 [offset]초 벗어난 것의 판정. [grid]: 눈금 간격(초).
  static TimingVerdict verdictOf(double offset, double grid) {
    final abs = offset.abs();
    return abs <= goodFor(grid)
        ? TimingVerdict.onTime
        : abs <= fairFor(grid)
        ? (offset < 0 ? TimingVerdict.early : TimingVerdict.late)
        : TimingVerdict.off;
  }

  // 빠른 곡에서는 눈금이 촘촘해서, 범위를 눈금 간격에 맞춰 줄여요.
  static double goodFor(double grid) =>
      grid > 0 ? math.min(goodWindow, grid * 0.2) : goodWindow;
  static double fairFor(double grid) =>
      grid > 0 ? math.min(fairWindow, grid * 0.35) : fairWindow;

  /// [offset]을 눈금 간격 안으로 접어요 (-grid/2 ~ grid/2).
  static double wrap(double offset, double grid) {
    if (grid <= 0) return offset;
    var v = offset % grid;
    if (v >= grid / 2) v -= grid;
    return v;
  }
}

/// 여러 번 친 것을 모아서 매기는 박자 점수.
///
/// 한 번씩 따로 판정하면 두 가지 때문에 잘 치는 사람도 낮게 나와요.
/// (전문 연주자가 메트로놈에 맞춰 친 녹음으로 재 보니 정박이 70%쯤, 다섯 중 하나는
/// 절반도 안 됐어요. tool/eval_onsets.dart)
///
/// 1. 16분음표나 스윙처럼 8분음표 눈금 사이에서 치는 것. 악보에 리듬이 적혀 있지 않아서
///    그게 일부러 친 것인지 틀린 것인지 알 수 없어요. 그래서 눈금에서 먼 것은
///    점수에 넣지 않아요 ([between]).
/// 2. 기기의 지연(블루투스, 보정을 안 한 휴대폰)이나 조금 밀어서 치는 버릇처럼
///    전체가 똑같이 밀리는 것. 충분히 많이 쳤으면 밀린 만큼([shift])을 찾아서 맞춘 뒤에 봐요.
///    얼마나 밀렸는지는 따로 알려 줘요.
class TimingScore {
  const TimingScore({
    this.counted = 0,
    this.onTime = 0,
    this.between = 0,
    this.shift = 0,
    this.meanOffset = 0,
    this.swing = 0,
  });

  /// 박자 눈금 가까이에서 친 횟수와 그 가운데 정박.
  final int counted, onTime;

  /// 눈금 사이에서 쳐서 점수에 넣지 않은 횟수.
  final int between;

  /// 전체가 밀린 정도(초, 양수면 늦게). 맞추지 않았으면 0.
  final double shift;

  /// 눈금 가까이에서 친 것들이 평균 얼마나 벗어났는지(초). [shift]를 맞추기 전의 값.
  final double meanOffset;

  /// 뒤 박("엔")을 늘 늦춰 친 정도 (스윙). 눈금 간격의 몇 배인지로 적어요
  /// (셋잇단 셔플이면 1/3). 그런 리듬이 아니면 0. 뒤 박은 그만큼 늦은 자리를 기준으로 봐요.
  final double swing;

  /// 스윙으로 보려면 박과 "엔"을 각각 이만큼은 쳐야 하고,
  static const minHitsForSwing = 8;

  /// "엔"이 눈금 간격의 이 비율만큼은 늦어야 해요 (이보다 작으면 그냥 조금 늦은 것),
  static const minSwing = 0.18;

  /// 이 비율보다 늦으면 스윙이 아니라 다음 16분음표 자리예요.
  static const maxSwing = 0.45;

  /// 이만큼은 쳐야 밀린 정도를 찾아요. 몇 번 안 친 것으로 맞추면 무엇이든 정박이 돼요.
  static const minHitsToCenter = 12;

  /// 코드가 바뀐 칸의 첫 타격이 적어도 이만큼 한쪽에 모여 있어야, 16분음표를 섞어 친 것의
  /// 어느 쪽이 박 위인지를 그것으로 가려요.
  static const minStartsToSide = 3;

  /// 친 것들이 이만큼은 한곳에 모여 있어야 밀린 정도를 믿어요 (0~1).
  static const minAgreement = 0.25;

  /// 아무 때나 친 것이 우연히 한곳에 모여 보이는 일을 20번에 한 번쯤으로 막는 값
  /// (친 횟수 × 모인 정도² 가 이보다 커야 해요. 레일리 검정).
  static const _notByChance = 3.0;

  /// 친 것들이 전체적으로 얼마나 밀려 있는지(초, 양수면 늦게). 너무 적게 쳤거나
  /// 한곳에 모여 있지 않아서 알 수 없으면 null.
  static double? shiftOf(Iterable<TimingJudgement> hits) =>
      estimate(hits)?.shift;

  /// [x]를 [period] 간격으로 접어서 -period/2 ~ period/2 로.
  static double _fold(double x, double period) {
    var v = x % period;
    if (v >= period / 2) v -= period;
    return v;
  }

  /// [period]만큼 차이 나는 값들은 소리만으로는 가를 수 없어요. 기기 지연은 늘 늦는
  /// 쪽이니, 일찍 쪽으로는 4분의 1칸까지만 보고 나머지는 늦은 것으로 읽어요.
  static double _lateSide(double shift, double period) {
    var v = shift;
    while (v < -period / 4) {
      v += period;
    }
    while (v >= period * 3 / 4) {
      v -= period;
    }
    return v;
  }

  /// 스윙에서 늦춰 친 쪽인지. [at]: 제자리에 친 무리가 박 하나 안에서 어디에 있는지(초).
  /// 거기서 반 박쯤 떨어진 데 친 것이 늦춰 친 쪽이에요.
  static bool _swung(TimingJudgement t, double at) =>
      t.grid > 0 && _fold(t.beatPhase - at, 2 * t.grid).abs() > t.grid / 2;

  /// 스윙으로 친 것에서 늦춰 친 것들을 제자리(눈금 위)로 당겨 놓은 것.
  /// [swing]: 눈금 간격의 몇 배 늦췄는지.
  static List<TimingJudgement> _straightened(
    List<TimingJudgement> hits,
    double at,
    double swing,
  ) => [
    for (final t in hits)
      _swung(t, at)
          ? TimingJudgement(
              TimingJudge.wrap(t.offset - swing * t.grid, t.grid),
              t.verdict,
              grid: t.grid,
              offBeat: t.offBeat,
            )
          : t,
  ];

  /// 밀린 정도([shift])와 스윙([swing], [swingAt])을 맞춘 뒤에 눈금에서 벗어난 정도(초).
  static double centered(
    TimingJudgement t,
    double shift, {
    double swing = 0,
    double swingAt = 0,
  }) {
    if (t.grid <= 0) return t.offset - shift;
    final pull = swing > 0 && _swung(t, swingAt) ? swing * t.grid : 0.0;
    return TimingJudge.wrap(t.offset - shift - pull, t.grid);
  }

  /// 스윙인지 봐요: 박 하나 안에서 친 자리가 두 무리로 나뉘고, 한 무리가 다른 무리의
  /// 반 박 뒤보다 뚜렷하게 더 늦을 때. 제자리에 친 무리의 자리(초)와 다른 무리를
  /// 늦춘 정도를 돌려줘요.
  ///
  /// 박 하나(눈금 두 칸)를 원으로 놓고 봐요. 기기 지연은 원을 통째로 돌릴 뿐이라,
  /// 지연이 얼마든 같은 결과가 나와요.
  ///
  /// "엔을 늦춰 친 것"과 "박은 제자리인데 엔을 일찍 친 것"은 소리만으로는 가를 수 없어요.
  /// 늘 늦춘 것(스윙)으로 읽어요. 그래서 돌려주는 자리는 눈금 한 칸 안에서만 믿어요
  /// (틀려도 늦춘 정도만큼만 틀려요).
  static ({double at, double swing})? _swingOf(
    List<TimingJudgement> list,
    double grid,
  ) {
    final beat = 2 * grid;
    final phases = [for (final t in list) t.beatPhase % beat];
    ({double at, double agreement})? center(List<double> of, double period) {
      if (of.isEmpty) return null;
      var re = 0.0, im = 0.0;
      for (final v in of) {
        re += math.cos(2 * math.pi * v / period);
        im += math.sin(2 * math.pi * v / period);
      }
      return (
        at: math.atan2(im, re) / (2 * math.pi) * period,
        agreement: math.sqrt(re * re + im * im) / of.length,
      );
    }

    // 두 무리의 자리를 어림으로 잡고 (눈금 위에서 본 평균 자리와 그 반 박 뒤),
    // 가까운 쪽으로 나눠 가며 다듬어요.
    var a = center(phases, grid)!.at, b = a + grid;
    var first = <double>[], second = <double>[];
    for (var round = 0; round < 6; round++) {
      first = [];
      second = [];
      for (final v in phases) {
        (_fold(v - a, beat).abs() <= _fold(v - b, beat).abs() ? first : second)
            .add(v);
      }
      a = center(first, beat)?.at ?? a;
      b = center(second, beat)?.at ?? b;
    }
    if (first.length < minHitsForSwing || second.length < minHitsForSwing) {
      return null;
    }
    // 무리마다 눈금 위에서 한곳에 모여 있어야 해요 (16분음표를 섞어 친 것이 아니게).
    if (center(first, grid)!.agreement < 0.5 ||
        center(second, grid)!.agreement < 0.5) {
      return null;
    }
    // a에서 b까지 앞으로 간 거리. 반 박(grid)이면 똑바로 친 8분음표.
    final ahead = (b - a) % beat;
    bool swung(double gap) =>
        gap >= grid * (1 + minSwing) && gap <= grid * (1 + maxSwing);
    if (swung(ahead)) return (at: a, swing: ahead / grid - 1);
    if (swung(beat - ahead)) return (at: b, swing: (beat - ahead) / grid - 1);
    return null;
  }

  /// [shiftOf]와 같은데, 그 값을 어느 간격([period], 초)까지만 알 수 있는지도 같이 줘요.
  /// 밀린 정도는 [period]만큼 더하거나 뺀 값과 소리만으로는 가를 수 없어요.
  ///
  /// - 8분음표 눈금에서 먼저 보고 ([period] = 눈금 한 칸),
  /// - 거기서 안 모이면 16분음표 눈금에서 한 번 더 봐요 ([period] = 눈금 반 칸.
  ///   16분음표 스트로크는 절반이 눈금 사이에 떨어져서 8분음표 눈금에서는 서로 지워져요).
  /// - 스윙이면 ([swing] > 0) 늦춰 친 것들을 제자리로 당겨 놓고 찾아요.
  ///
  /// 빠르기를 바꿔 가며 친 것이 섞여 있으면 가장 많이 친 빠르기의 것만 봐요 (같은 초만큼
  /// 밀려도 눈금이 다르면 눈금 위의 자리가 달라서 한데 모을 수 없어요).
  ///
  /// [notByChance]: 클수록 더 뚜렷하게 모여 있어야 믿어요. 친 것이 늘 때마다 다시
  /// 볼 때는 (여러 번 보면 우연히 걸리기 쉬우니) 더 큰 값을 써요.
  /// [findSwing]: 끄면 스윙인지는 보지 않아요 (이미 제자리로 당겨 놓은 것을 넘길 때).
  /// [swingAt]: 스윙일 때, 제자리에 친 무리가 박 하나 안에서 어디에 있는지(초).
  /// 어느 것이 늦춰 친 것인지 가릴 때 써요.
  static ({double shift, double period, double swing, double swingAt})?
  estimate(
    Iterable<TimingJudgement> hits, {
    double notByChance = _notByChance,
    bool findSwing = true,
    List<double> starts = const [],
    double? known,
  }) {
    final all = hits.toList();
    if (all.length < minHitsToCenter || all.any((t) => t.grid <= 0)) {
      return null;
    }
    // 가장 많이 친 빠르기 (같은 수면 나중 것).
    final counts = <int, int>{};
    for (final t in all) {
      final key = (t.grid * 1e6).round();
      counts[key] = (counts[key] ?? 0) + 1;
    }
    var best = (all.last.grid * 1e6).round();
    for (final e in counts.entries) {
      if (e.value > counts[best]!) best = e.key;
    }
    var list = [
      for (final t in all)
        if ((t.grid * 1e6).round() == best) t,
    ];
    if (list.length < minHitsToCenter) return null;
    final grid = list.first.grid;

    var swing = 0.0, swingAt = 0.0;
    if (findSwing) {
      final found = _swingOf(list, grid);
      if (found != null) {
        swing = found.swing;
        swingAt = found.at;
        list = _straightened(list, swingAt, swing);
      }
    }

    // [shift]만큼 밀렸다고 볼 때 눈금 가까이에 떨어지는 것들.
    List<double> near(double shift) => [
      for (final t in list)
        if (TimingJudge.wrap(t.offset - shift, grid).abs() <=
            TimingJudge.fairFor(grid))
          TimingJudge.wrap(t.offset - shift, grid),
    ];
    // 몇 번 크게 벗어난 것에 끌려가지 않게, 가까운 것들의 가운데값으로 다듬어요.
    double refined(double shift) {
      for (var round = 0; round < 2; round++) {
        final close = near(shift)..sort();
        if (close.length >= 5) shift += close[close.length ~/ 2];
      }
      return shift;
    }

    // 눈금 위의 두 자리([shift]와 그 반 칸 옆) 가운데 [shift] 쪽에 친 수.
    int around(double shift) => list
        .where(
          (t) => TimingJudge.wrap(t.offset - shift, grid).abs() <= grid / 4,
        )
        .length;
    // 코드가 바뀐 칸의 첫 타격([starts])이 두 자리 가운데 어디에 모였는지:
    // 1이면 [shift] 쪽, -1이면 반 칸 옆, 0이면 알 수 없음.
    int side(double shift) {
      var here = 0, there = 0;
      for (final at in starts) {
        TimingJudge.wrap(at - shift, grid).abs() <= grid / 4 ? here++ : there++;
      }
      if (here >= minStartsToSide && here >= 2 * there) return 1;
      if (there >= minStartsToSide && there >= 2 * here) return -1;
      return 0;
    }

    // 기기 지연을 따로 쟀으면 ([known]: 그 지연 가운데 박자 보정에 아직 안 들어간 만큼)
    // 밀린 정도는 그 언저리에 있어요. 눈금 위의 두 자리 가운데 그 값에 가까운 쪽을 박 위로
    // 보고, 눈금 한 칸씩 차이 나는 값들 가운데서도 그 값에 가장 가까운 것으로 읽어요.
    double apart(double value) => TimingJudge.wrap(value - known!, grid).abs();
    double beside(double value) =>
        known! + TimingJudge.wrap(value - known, grid);

    for (final fold in const [1, 2]) {
      // 눈금 위의 위치를 원 위의 각도로 보고 평균 내요 (±눈금 절반에서 이어지니까).
      var re = 0.0, im = 0.0;
      for (final t in list) {
        final angle = 2 * math.pi * fold * t.offset / grid;
        re += math.cos(angle);
        im += math.sin(angle);
      }
      final length2 = re * re + im * im;
      final n = list.length;
      if (length2 < notByChance * n ||
          length2 < minAgreement * minAgreement * n * n) {
        continue;
      }
      var shift = refined(math.atan2(im, re) / (2 * math.pi * fold) * grid);
      // 16분음표를 섞어 치면 눈금 위의 두 자리([shift]와 그 반 칸 옆) 가운데 어느 쪽이 박
      // 위인지 친 것만으로는 알 수 없어요. 코드가 바뀐 칸의 첫 타격이 덜 밀린 쪽에 모여 있으면
      // 그쪽으로 읽어요 (코드는 보통 박 위에서 바꿔 치니까요). 더 밀린 쪽으로 옮기는 데에는
      // 쓰지 않아요: 코드를 늘 조금 늦게 바꾸는 사람을 "기기가 늦다"로 읽으면 안 돼요.
      if (known != null) {
        // 반 칸 옆에도 꽤 쳤으면 (16분음표를 섞어 친 것) 잰 값에 가까운 쪽으로 읽어요.
        if (fold == 2 || around(shift + grid / 2) * 4 >= around(shift)) {
          final other = refined(shift + grid / 2);
          if (apart(other) < apart(shift)) shift = other;
        }
        return (
          shift: beside(shift),
          period: grid,
          swing: fold == 1 ? swing : 0.0,
          swingAt: fold == 1 ? swingAt : 0.0,
        );
      }
      final vote = side(shift);
      double size(double value) => _lateSide(value, grid).abs();
      if (fold == 1) {
        // "반 칸 옆"을 더 많이 쳐서 그쪽이 눈금으로 보인 것일 수 있어요 (반대쪽에도 꽤 쳤을 때만).
        if (vote < 0 && around(shift + grid / 2) * 4 >= around(shift)) {
          final other = refined(shift + grid / 2);
          if (size(other) < size(shift)) shift = other;
        }
        return (
          shift: _lateSide(shift, grid),
          period: grid,
          swing: swing,
          swingAt: swingAt,
        );
      }
      if (vote != 0) {
        final other = refined(shift + grid / 2);
        final to = vote < 0 ? other : shift, from = vote < 0 ? shift : other;
        // 이때는 한 칸까지 아는 거예요.
        if (size(to) < size(from)) {
          return (
            shift: _lateSide(to, grid),
            period: grid,
            swing: 0.0,
            swingAt: 0.0,
          );
        }
      }
      // 16분음표 눈금에서 찾은 값은 8분음표 눈금 위의 두 자리 가운데 하나예요. 어느 쪽인지는
      // 알 수 없지만 ([period]는 반 칸), 한쪽에 뚜렷하게 더 많이 쳤으면 그쪽으로 읽어요
      // (8분음표에 16분음표를 조금 섞어 친 것이 흔하니까요).
      final here = near(shift).length, there = near(shift + grid / 2).length;
      if (there * 2 >= here * 3) {
        shift = _lateSide(shift + grid / 2, grid);
      } else if (here * 2 >= there * 3) {
        shift = _lateSide(shift, grid);
      } else {
        shift = _lateSide(shift, grid / 2);
      }
      return (shift: shift, period: grid / 2, swing: 0.0, swingAt: 0.0);
    }
    return null;
  }

  /// [shift]와 가를 수 없는 값들([period]씩 떨어진 값) 가운데 [near]에 가장 가까운 것.
  /// 같은 기기에서 전에 찾아 둔 값이 있으면 그것과 이어지게 읽으려고 써요.
  static double nearest(double shift, double period, double near) =>
      period > 0 ? shift + ((near - shift) / period).round() * period : shift;

  /// [fallbackShift]: 이번에 친 것만으로는 밀린 정도를 알 수 없을 때 쓸 값
  /// (같은 기기에서 조금 전까지 친 것으로 찾아 둔 값. 짧은 구간은 몇 번 안 쳐요).
  /// 0이면 찾아 둔 값이 없는 거예요.
  /// [fallbackSwing], [fallbackSwingAt]: 조금 전까지 스윙으로 치고 있었으면 그 늦춘 정도
  /// (눈금 간격의 몇 배)와 제자리에 친 무리의 자리 ([estimate]가 준 값). 몇 번 안 친
  /// 것으로는 스윙인지 알 수 없어서, 알고 있으면 그대로 써요.
  /// [starts], [known]: [estimate]에 그대로 넘겨요 (화면에서 찾은 값과 같은 쪽을 보게).
  static TimingScore of(
    Iterable<TimingJudgement> hits, {
    double fallbackShift = 0,
    double fallbackSwing = 0,
    double fallbackSwingAt = 0,
    List<double> starts = const [],
    double? known,
  }) {
    var list = hits.toList();
    if (list.isEmpty) return const TimingScore();

    double shift, swing;
    if (fallbackSwing > 0) {
      // 찾아 둔 리듬대로 뒤 박을 제자리로 당겨 놓고 봐요.
      list = _straightened(list, fallbackSwingAt, fallbackSwing);
      final found = estimate(
        list,
        findSwing: false,
        starts: starts,
        known: known,
      );
      shift = found == null
          ? fallbackShift
          : known != null
          ? found.shift
          : nearest(found.shift, found.period, fallbackShift);
      swing = fallbackSwing;
    } else {
      // 이번에 친 것으로 찾은 값은 전에 찾아 둔 값과 이어지게 읽어요 (눈금 한 칸
      // 차이 나는 값을 골라 "150ms 늦다가 갑자기 40ms 이르다"가 되지 않게).
      final found = estimate(list, starts: starts, known: known);
      shift = found == null
          ? fallbackShift
          : fallbackShift == 0 || known != null
          ? found.shift
          : nearest(found.shift, found.period, fallbackShift);
      swing = found?.swing ?? 0;
      if (swing > 0) list = _straightened(list, found!.swingAt, swing);
    }

    var counted = 0, onTime = 0, between = 0;
    var sum = 0.0;
    for (final t in list) {
      final off = TimingJudge.wrap(t.offset - shift, t.grid);
      if (off.abs() > TimingJudge.fairFor(t.grid)) {
        between++;
        continue;
      }
      counted++;
      sum += off + shift;
      if (off.abs() <= TimingJudge.goodFor(t.grid)) onTime++;
    }
    return TimingScore(
      counted: counted,
      onTime: onTime,
      between: between,
      shift: shift,
      meanOffset: counted == 0 ? 0 : sum / counted,
      swing: swing,
    );
  }
}
