import 'dart:typed_data';

import '../chord/chord_shapes.dart';
import 'chord_judge.dart';
import 'chord_tones.dart';
import 'model/note_model.dart';

/// 줄 하나의 상태.
enum StringState {
  /// 제대로 울려요.
  ok,

  /// 약하게만 들려요. 울리긴 한 것 같은데 확실하지 않아요.
  /// (살짝 덜 눌렀거나 스치듯 쳤을 수 있어요. 그 줄만 튕겨 보면 알 수 있어요.)
  /// 코드 판정에서는 울린 것으로 쳐요.
  weak,

  /// 소리가 안 들려요 (덜 눌렀거나, 안 쳤거나, 다른 손가락에 닿아 막혔어요).
  /// 소리만으로는 이 셋을 가를 수 없어요.
  silent,

  /// 다른 음이 들려요 (다른 프렛을 눌렀어요).
  wrongPitch,
}

class StringReading {
  const StringReading(this.string, this.state, {this.offset = 0});

  /// 기타 줄 번호 (6 = 가장 굵은 줄, 1 = 가장 얇은 줄).
  final int string;
  final StringState state;

  /// [StringState.wrongPitch]일 때: 들린 음이 맞는 음보다 몇 반음 높은지 (낮으면 음수).
  final int offset;

  bool get ok => state == StringState.ok;

  /// 코드 판정에서 "울렸다"고 치는지 (약하게 들린 것도 포함).
  bool get sounding => state == StringState.ok || state == StringState.weak;

  @override
  String toString() =>
      '$string번 줄 ${state.name}${offset == 0 ? '' : ' $offset'}';
}

/// 한 코드 칸 동안 모델이 들은 음들을 모아요.
///
/// 줄마다 울리다 잦아드는 빠르기가 달라서, 음마다 "가장 또렷하게 들린 순간"의
/// 확률을 남겨요. 한 번 튄 값에 속지 않게 앞뒤 순간과 섞어서 봐요.
class NoteAccumulator {
  final Float64List _smooth = Float64List(NoteModel.size);
  final Float64List heard = Float64List(NoteModel.size);
  int frames = 0;

  void reset() {
    _smooth.fillRange(0, _smooth.length, 0);
    heard.fillRange(0, heard.length, 0);
    frames = 0;
  }

  void add(Float64List probs) {
    for (var i = 0; i < probs.length; i++) {
      _smooth[i] = frames == 0 ? probs[i] : 0.5 * _smooth[i] + 0.5 * probs[i];
      if (_smooth[i] > heard[i]) heard[i] = _smooth[i];
    }
    frames++;
  }
}

/// 운지대로 쳤는지를 모델이 들은 음으로 확인해요: 줄마다 진단하고, 코드 전체를 판정해요.
class StringCheck {
  /// 표준 튜닝 개방현의 MIDI 음 번호 (6번 줄 → 1번 줄).
  static const openMidi = [40, 45, 50, 55, 59, 64];

  /// 이 확률을 넘으면 "또렷하게 울린다"고 봐요.
  static const threshold = 0.5;

  /// 쳐야 하는 음은 이 확률만 넘어도 "울렸다"고 봐요 ([StringState.weak]).
  /// 치라고 한 음이니까, 조금만 들려도 쳤을 가능성이 높아요.
  static const expectedThreshold = 0.15;

  /// 코드에 없는 음은 이 확률을 넘어야 "들렸다"고 봐요.
  /// 배음이나 줄의 떨림 때문에 없는 음이 살짝 잡히는 일이 흔해요.
  static const foreignThreshold = 0.8;

  /// 줄이 이 개수 이상인 코드는 한 줄쯤 안 울려도 맞다고 봐요.
  static const lenientFrom = 4;

  /// "틀렸다"고 하려면 또렷한 음이 적어도 이만큼은 들려야 해요.
  /// 그보다 적으면 기타 코드를 친 소리인지 알 수 없어서 (말소리, 두드리는 소리,
  /// 한 줄만 스친 소리) 틀렸다고 하지 않고 "판정 못 함"으로 남겨요.
  static const minClearNotes = 2;

  // 위 세 값은 연주자 한 명씩 빼고 여섯 번 견줘서 고른 값이에요 (ml/crossval.py).
  // 값을 바꾸면 ml/crossval.py 의 값도 같이 바꿔야 해요.

  /// 화면의 코드 [shownChord]를 운지 사전대로 쳤을 때 줄마다 나야 하는 음.
  /// 치지 않는 줄은 null. 운지를 모르는 코드면 null을 돌려줘요.
  ///
  /// [soundShift]: 운지 모양에서 실제 소리까지의 반음 수 (카포 + 튜닝).
  static List<int?>? expectedNotes(String shownChord, {int soundShift = 0}) {
    final shape = ChordShapes.lookup(shownChord);
    if (shape == null) return null;
    return [
      for (var s = 0; s < 6; s++)
        shape.frets[s] < 0 ? null : openMidi[s] + shape.frets[s] + soundShift,
    ];
  }

  /// 줄마다의 상태. [heard]는 음마다 들린 확률 ([NoteAccumulator.heard]).
  static List<StringReading> diagnose(Float64List heard, List<int?> expected) {
    final wanted = {for (final m in expected) ?m};
    final readings = <StringReading>[];
    for (var s = 0; s < 6; s++) {
      final midi = expected[s];
      if (midi == null) continue;
      final string = 6 - s;
      final level = NoteModel.at(heard, midi);
      if (level >= threshold) {
        readings.add(StringReading(string, StringState.ok));
        continue;
      }
      // 맞는 음 대신 바로 옆 음(±2반음)이 들리면 다른 프렛을 누른 거예요.
      var offset = 0;
      for (final d in const [-1, 1, -2, 2]) {
        final near = midi + d;
        if (!wanted.contains(near) && NoteModel.at(heard, near) >= threshold) {
          offset = d;
          break;
        }
      }
      readings.add(
        offset != 0
            ? StringReading(string, StringState.wrongPitch, offset: offset)
            : StringReading(
                string,
                level >= expectedThreshold
                    ? StringState.weak
                    : StringState.silent,
              ),
      );
    }
    return readings;
  }

  /// 코드 전체 판정.
  ///
  /// - 맞음: 줄이 (거의) 다 울리고, 코드에 없는 음이 안 들려요.
  /// - 비슷: 절반 넘게 울리고, 코드에 없는 음이 하나 이하예요.
  /// - 다름: 그 밖.
  ///
  /// 쳐야 하는 음과 코드에 없는 음을 다른 기준으로 봐요
  /// ([expectedThreshold], [foreignThreshold]).
  ///
  /// [tones]: 코드 구성음 (운지를 모르는 코드는 이것만으로 판정해요).
  static ChordJudgement judge(
    Float64List? heard,
    ChordToneSet tones,
    List<int?>? expected,
  ) {
    if (heard == null) return const ChordJudgement(ChordVerdict.silent);

    // 코드에 없는 음이름이 또렷하게 들린 개수
    final foreign = <int>{};
    var any = false;
    for (var i = 0; i < heard.length; i++) {
      final pc = (NoteModel.lowMidi + i) % 12;
      if (tones.allowed.contains(pc)) {
        if (heard[i] >= expectedThreshold) any = true;
      } else if (heard[i] >= foreignThreshold) {
        any = true;
        foreign.add(pc);
      }
    }
    if (!any) return const ChordJudgement(ChordVerdict.silent);
    var clear = 0;
    for (var i = 0; i < heard.length; i++) {
      if (heard[i] >= threshold) clear++;
    }
    final enough = clear >= minClearNotes;

    // 꼭 들려야 하는 음이름 가운데 안 들린 것
    final missing = {
      for (final pc in tones.required)
        if (!_pitchClassHeard(heard, pc)) pc,
    };

    if (expected == null) {
      final verdict = missing.isEmpty && foreign.isEmpty
          ? ChordVerdict.good
          : !enough
          ? ChordVerdict.unsure
          : missing.length <= 1 && foreign.length <= 1
          ? ChordVerdict.close
          : ChordVerdict.wrong;
      return ChordJudgement(verdict, missing: missing);
    }

    final readings = diagnose(heard, expected);
    final total = readings.length;
    final ok = readings.where((r) => r.sounding).length;
    final bad = total - ok;
    final allowance = total >= lenientFrom ? 1 : 0;
    final ChordVerdict verdict;
    if (bad <= allowance && foreign.isEmpty && missing.isEmpty) {
      verdict = ChordVerdict.good;
    } else if (!enough) {
      verdict = ChordVerdict.unsure;
    } else if (ok * 2 > total && foreign.length <= 1 && missing.length <= 1) {
      verdict = ChordVerdict.close;
    } else {
      verdict = ChordVerdict.wrong;
    }
    return ChordJudgement(
      verdict,
      inTone: total == 0 ? 0 : ok / total,
      missing: missing,
      strings: readings,
    );
  }

  static bool _pitchClassHeard(Float64List heard, int pc) {
    for (var i = 0; i < heard.length; i++) {
      if ((NoteModel.lowMidi + i) % 12 == pc && heard[i] >= expectedThreshold) {
        return true;
      }
    }
    return false;
  }
}
