import 'chord_tones.dart';
import 'string_check.dart';

/// 코드 소리 판정 결과.
enum ChordVerdict {
  /// 맞는 코드예요.
  good,

  /// 대체로 맞지만 다른 음이 섞였거나 빠진 음이 있어요.
  close,

  /// 다른 코드로 들려요.
  wrong,

  /// 소리가 안 들렸어요.
  silent,
}

class ChordJudgement {
  const ChordJudgement(
    this.verdict, {
    this.inTone = 0,
    this.missing = const {},
    this.strings = const [],
  });

  final ChordVerdict verdict;

  /// 전체 소리 가운데 코드 구성음이 차지한 비율 (0~1).
  final double inTone;

  /// 들려야 하는데 안 들린 음 (음이름 번호).
  final Set<int> missing;

  /// 줄마다의 진단 (학습 모델로 판정했을 때만 채워져요).
  final List<StringReading> strings;

  /// 제대로 울리지 않은 줄들.
  List<StringReading> get badStrings => [
    for (final s in strings)
      if (!s.ok) s,
  ];
}

/// 음이름별 세기(크로마)를 기대한 코드의 구성음과 비교해요.
///
/// 학습 모델 없이 규칙으로 판정해요 (모델 판정은 [StringCheck.judge]):
/// 1. 코드 구성음이 전체 소리에서 차지하는 비율
/// 2. 꼭 들려야 하는 음(근음·3음·5음)이 실제로 들리는지
///
/// 기준값은 합성한 소리로 맞춘 초깃값이라, 실제 기타 녹음으로 다시 맞춰야 해요.
class ChordJudge {
  /// 구성음 비율이 이 이상이면 맞음.
  static const goodRatio = 0.72;

  /// 구성음 비율이 이 이상이면 비슷함.
  static const closeRatio = 0.55;

  /// 가장 센 음의 이 비율보다 약하면 "안 들린 음"으로 봐요.
  static const presence = 0.12;

  static ChordJudgement judge(List<double>? chroma, ChordToneSet expected) {
    if (chroma == null) return const ChordJudgement(ChordVerdict.silent);
    var total = 0.0, inTone = 0.0, peak = 0.0;
    for (var pc = 0; pc < 12; pc++) {
      final v = chroma[pc];
      total += v;
      if (v > peak) peak = v;
      if (expected.allowed.contains(pc)) inTone += v;
    }
    if (total <= 0) return const ChordJudgement(ChordVerdict.silent);
    final ratio = inTone / total;
    final missing = {
      for (final pc in expected.required)
        if (chroma[pc] < peak * presence) pc,
    };

    final ChordVerdict verdict;
    if (ratio >= goodRatio && missing.isEmpty) {
      verdict = ChordVerdict.good;
    } else if (ratio >= closeRatio && missing.length <= 1) {
      verdict = ChordVerdict.close;
    } else {
      verdict = ChordVerdict.wrong;
    }
    return ChordJudgement(verdict, inTone: ratio, missing: missing);
  }
}
