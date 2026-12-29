import 'dart:typed_data';

import 'model/note_model.dart';
import 'string_check.dart';

/// 줄 하나를 튕겨 본 결과.
enum ProbeState {
  /// 맞는 음이 또렷하게 났어요.
  ok,

  /// 다른 프렛의 음이 났어요 ([ProbeReading.offset]만큼 높거나 낮아요).
  wrongPitch,

  /// 이 코드의 다른 줄 소리가 났어요 (옆줄을 쳤을 수 있어요).
  otherString,

  /// 치는 소리는 났는데 음이 울리지 않았어요
  /// (덜 눌렀거나 다른 손가락에 닿아 줄이 막혔어요).
  muted,
}

class ProbeReading {
  const ProbeReading(this.string, this.state, {this.offset = 0});

  /// 기타 줄 번호 (6 = 가장 굵은 줄).
  final int string;
  final ProbeState state;

  /// [ProbeState.wrongPitch]일 때: 들린 음이 맞는 음보다 몇 반음 높은지.
  final int offset;
}

/// 코드의 줄을 굵은 줄부터 **하나씩** 튕겨서 확인해요.
///
/// 여러 줄을 한꺼번에 치면 "안 울린 줄"이 덜 눌러서인지 안 쳐서인지 소리만으로는
/// 알 수 없어요. 한 줄만 치면 "쳤는데 안 울렸다"를 가릴 수 있어요:
/// 치는 순간(소리가 커지는 순간)은 잡혔는데 음이 안 들리면 줄이 막힌 거예요.
class StringProbe {
  StringProbe({required this.chord, required this.expected});

  /// 화면에 보이는 코드 이름.
  final String chord;

  /// 줄마다 나야 하는 음 (6번 줄 → 1번 줄, 안 치는 줄은 null).
  final List<int?> expected;

  /// 친 순간부터 이만큼 지난 뒤부터, 이만큼까지 들어요 (초).
  static const settle = 0.1;
  static const listenSeconds = 0.5;

  /// 한 줄을 묻기 시작하고 이만큼(초)은 친 소리를 받지 않아요
  /// (버튼 누르는 소리, 앞줄의 남은 소리에 속지 않게).
  static const armDelay = 0.4;

  /// 음이 안 들린 채 이만큼 연달아 쳐야 "안 울려요"라고 해요. 주변 소리 한 번이나
  /// 살짝 스친 것만으로 틀렸다고 하지 않고, 먼저 한 번 더 튕겨 보라고 해요.
  static const mutedStrikes = 2;

  /// 확인할 줄들 (6번 줄부터).
  late final List<int> strings = [
    for (var s = 0; s < 6; s++)
      if (expected[s] != null) 6 - s,
  ];

  /// 줄 번호 → 결과.
  final Map<int, ProbeReading> readings = {};

  final _heard = NoteAccumulator();
  double? _hitTime;
  double? _armedAt;
  int _unclearHits = 0;

  /// 방금 친 소리에서 음이 안 들려서, 같은 줄을 한 번 더 튕겨 달라고 하는 중인지.
  bool get unclear => _unclearHits > 0 && _hitTime == null;

  /// 지금 튕겨야 하는 줄. 다 확인했으면 null.
  int? get current {
    for (final s in strings) {
      if (!readings.containsKey(s)) return s;
    }
    return null;
  }

  bool get done => current == null;

  /// 방금 친 소리를 듣고 있는 중인지.
  bool get listening => _hitTime != null;

  /// 문제가 있는 줄들.
  List<ProbeReading> get problems => [
    for (final s in strings)
      if (readings[s] != null && readings[s]!.state != ProbeState.ok)
        readings[s]!,
  ];

  /// 처음부터 다시.
  void restart() {
    readings.clear();
    _rearm();
  }

  /// 한 줄만 다시 확인해요.
  void retry(int string) {
    readings.remove(string);
    _rearm();
  }

  void _rearm() {
    _hitTime = null;
    _armedAt = null;
    _unclearHits = 0;
  }

  /// 마이크 소리 한 조각을 넣어요. 화면을 다시 그려야 하면 true.
  ///
  /// [hits]: 이 조각에서 찾은 "친 순간"들의 시각.
  /// [probs]: 음마다 울릴 확률 (조용해서 분석하지 못했으면 null).
  bool add(double endTime, List<double> hits, Float64List? probs) {
    final string = current;
    if (string == null) return false;
    final hit = _hitTime;
    if (hit == null) {
      final armed = _armedAt ??= endTime;
      for (final h in hits) {
        if (h < armed + armDelay) continue;
        _hitTime = h;
        _heard.reset();
        return true;
      }
      return false;
    }
    if (probs != null && endTime >= hit + settle) _heard.add(probs);
    if (endTime < hit + listenSeconds) return false;
    final reading = _decide(string);
    _hitTime = null;
    _armedAt = endTime;
    if (reading.state == ProbeState.muted && ++_unclearHits < mutedStrikes) {
      // 음이 안 들렸어요. 바로 "안 울려요"라고 하지 않고 한 번 더 들어 봐요.
      return true;
    }
    _unclearHits = 0;
    readings[string] = reading;
    return true;
  }

  ProbeReading _decide(int string) {
    final midi = expected[6 - string]!;
    final heard = _heard.heard;
    const clear = StringCheck.threshold;
    if (_heard.frames > 0 && NoteModel.at(heard, midi) >= clear) {
      return ProbeReading(string, ProbeState.ok);
    }
    if (_heard.frames > 0) {
      final wanted = {for (final m in expected) ?m};
      for (final d in const [-1, 1, -2, 2]) {
        if (!wanted.contains(midi + d) &&
            NoteModel.at(heard, midi + d) >= clear) {
          return ProbeReading(string, ProbeState.wrongPitch, offset: d);
        }
      }
      for (final other in wanted) {
        if (other != midi && NoteModel.at(heard, other) >= clear) {
          return ProbeReading(string, ProbeState.otherString);
        }
      }
    }
    return ProbeReading(string, ProbeState.muted);
  }
}
