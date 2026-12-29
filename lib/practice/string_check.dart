import 'dart:typed_data';

import '../chord/chord_shapes.dart';
import 'chord_judge.dart';
import 'chord_tones.dart';
import 'model/note_model.dart';

/// 줄 하나의 상태.
enum StringState {
  /// 제대로 울려요.
  ok,

  /// 소리가 안 들려요 (덜 눌렀거나, 안 쳤거나, 다른 손가락에 닿아 막혔어요).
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

  /// 이 확률을 넘으면 "울린다"고 봐요.
  static const threshold = 0.5;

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
      if (NoteModel.at(heard, midi) >= threshold) {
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
        offset == 0
            ? StringReading(string, StringState.silent)
            : StringReading(string, StringState.wrongPitch, offset: offset),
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
      if (heard[i] < threshold) continue;
      any = true;
      final pc = (NoteModel.lowMidi + i) % 12;
      if (!tones.allowed.contains(pc)) foreign.add(pc);
    }
    if (!any) return const ChordJudgement(ChordVerdict.silent);

    // 꼭 들려야 하는 음이름 가운데 안 들린 것
    final missing = {
      for (final pc in tones.required)
        if (!_pitchClassHeard(heard, pc)) pc,
    };

    if (expected == null) {
      final verdict = missing.isEmpty && foreign.isEmpty
          ? ChordVerdict.good
          : missing.length <= 1 && foreign.length <= 1
          ? ChordVerdict.close
          : ChordVerdict.wrong;
      return ChordJudgement(verdict, missing: missing);
    }

    final readings = diagnose(heard, expected);
    final total = readings.length;
    final ok = readings.where((r) => r.ok).length;
    final bad = total - ok;
    // 줄이 5개 이상인 코드는 한 줄쯤 덜 울려도 맞다고 봐요.
    final allowance = total >= 5 ? 1 : 0;
    final ChordVerdict verdict;
    if (bad <= allowance && foreign.isEmpty && missing.isEmpty) {
      verdict = ChordVerdict.good;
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
      if ((NoteModel.lowMidi + i) % 12 == pc && heard[i] >= threshold) {
        return true;
      }
    }
    return false;
  }
}
