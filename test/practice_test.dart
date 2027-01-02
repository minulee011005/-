import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/chord/chord_shapes.dart';
import 'package:korean_chord_app/chord/chord_sheet_parser.dart';
import 'package:korean_chord_app/practice/audio/practice_audio_base.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/chord_tones.dart';
import 'package:korean_chord_app/practice/dsp/chroma.dart';
import 'package:korean_chord_app/practice/dsp/onset_detector.dart';
import 'package:korean_chord_app/practice/latency_calibrator.dart';
import 'package:korean_chord_app/practice/practice_coach.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/practice/practice_timeline.dart';
import 'package:korean_chord_app/practice/string_check.dart';
import 'package:korean_chord_app/practice/timing_judge.dart';

const sampleRate = 44100.0;

/// 표준 튜닝 개방현의 MIDI 번호 (6번 줄 → 1번 줄).
const openMidi = [40, 45, 50, 55, 59, 64];

/// 운지 사전의 운지대로 친 기타 비슷한 소리를 [out]에 더해요.
/// 줄마다 배음 6개, 친 뒤로 서서히 작아져요.
void addStrum(
  Float32List out,
  String chord, {
  required double at,
  int capo = 0,
  double gain = 0.08,
  double? until,
}) {
  final frets = ChordShapes.lookup(chord)!.frets;
  final start = (at * sampleRate).round();
  // [until]: 코드를 바꾸려고 손을 떼는 시각. 그 뒤로는 0.03초 만에 멎어요.
  final stop = until == null ? out.length : (until * sampleRate).round();
  final fade = (0.03 * sampleRate).round();
  final end = math.min(out.length, stop + fade);
  for (var s = 0; s < 6; s++) {
    if (frets[s] < 0) continue;
    final hz =
        440 * math.pow(2, (openMidi[s] + frets[s] + capo - 69) / 12).toDouble();
    for (var h = 1; h <= 6; h++) {
      final w = 2 * math.pi * hz * h / sampleRate;
      for (var i = math.max(0, start); i < end; i++) {
        final t = (i - start) / sampleRate;
        final damp = i < stop ? 1.0 : 1 - (i - stop) / fade;
        final env = damp * math.exp(-2.2 * t) * (1 - math.exp(-t * 900));
        out[i] += gain / h * env * math.sin(w * (i - start) + s);
      }
    }
  }
}

/// 스피커에서 나와 마이크로 들어간 메트로놈 소리를 [out]에 더해요.
/// web/practice.js 의 click()과 같은 소리예요.
void addClick(
  Float32List out, {
  required double at,
  bool accent = false,
  double gain = 0.4,
}) {
  final start = (at * sampleRate).round();
  final w = 2 * math.pi * (accent ? 3520 : 2637) / sampleRate;
  final length = (0.06 * sampleRate).round();
  for (var i = math.max(0, start); i < start + length && i < out.length; i++) {
    final t = (i - start) / sampleRate;
    final env = t < 0.002 ? t / 0.002 : math.exp(-(t - 0.002) * 170);
    out[i] += gain * env * math.sin(w * (i - start));
  }
}

/// [signal]을 마이크로 듣는 것처럼 조금씩 넘겨주면서 친 순간을 찾아요.
List<double> findOnsets(Float32List signal) {
  final audio = FakeAudio()..signal = signal;
  final detector = OnsetDetector(sampleRate);
  final found = <double>[];
  final end = signal.length / sampleRate - 0.1;
  while (audio.now < end) {
    audio.now += 0.015;
    final frame = audio.read()!;
    found.addAll(detector.process(frame.samples, frame.endTime));
  }
  return found;
}

Float32List strummed(String chord, {int capo = 0}) {
  final out = Float32List(16384);
  addStrum(out, chord, at: 0, capo: capo);
  return out;
}

ChordVerdict hear(String played, String expected, {int capo = 0}) {
  final chroma = Chroma.fromSamples(strummed(played, capo: capo), sampleRate);
  return ChordJudge.judge(
    chroma,
    ChordTones.expected(expected, soundShift: capo)!,
  ).verdict;
}

/// 테스트가 박자와 마이크 소리를 직접 넣어 주는 가짜 소리 장치.
class FakeAudio implements PracticeAudio {
  void Function(int beat, double time)? onBeat;
  double? bpm;
  bool? sound;
  Float32List? signal; // 0초부터의 전체 소리
  double now = 0;

  @override
  bool get canPlaySound => true;
  @override
  bool get canListen => true;
  @override
  double get outputLatency => 0;

  @override
  void start({
    required double bpm,
    required int beatsPerBar,
    required bool sound,
    required void Function(int beat, double time) onBeat,
  }) {
    this.bpm = bpm;
    this.sound = sound;
    this.onBeat = onBeat;
  }

  @override
  void setBpm(double bpm) => this.bpm = bpm;
  @override
  void setBeatsPerBar(int beatsPerBar) {}
  @override
  void setSound(bool on) => sound = on;
  @override
  void stop() => onBeat = null;
  @override
  Future<MicStatus> startMic() async => MicStatus.ok;
  @override
  void stopMic() {}

  @override
  AudioFrame? read() {
    final all = signal;
    if (all == null) return null;
    const n = 16384;
    final end = (now * sampleRate).round();
    final window = Float32List(n);
    for (var i = 0; i < n; i++) {
      final src = end - n + i;
      if (src >= 0 && src < all.length) window[i] = all[src];
    }
    return AudioFrame(window, now, sampleRate);
  }
}

List<PracticeStep> stepsOf(String sheet) =>
    buildPracticeSteps(ChordSheetParser.parse(sheet));

void main() {
  group('코드 구성음', () {
    test('코드 종류까지 아는 코드와 3화음으로만 판정하는 코드를 가른다', () {
      for (final chord in ['G', 'Am7', 'C#7sus4', 'Eadd9/G#', 'G(High)']) {
        expect(ChordTones.knows(chord), isTrue, reason: chord);
      }
      expect(ChordTones.knows('G7#9b13'), isFalse);
      expect(ChordTones.parse('G7#9b13'), isNotNull); // 그래도 G 3화음으로는 판정해요
      expect(ChordTones.knows('가사'), isFalse);
    });

    test('코드 이름에서 음을 뽑는다', () {
      expect(ChordTones.parse('C')!.$1, [0, 4, 7]);
      expect(ChordTones.parse('Am7')!.$1, [9, 0, 4, 7]);
      expect(ChordTones.parse('F#m7b5')!.$1, [6, 9, 0, 4]);
      expect(ChordTones.parse('D/F#'), isA<(List<int>, int?)>());
      expect(ChordTones.parse('D/F#')!.$2, 6);
      expect(ChordTones.parse('G(High)')!.$1, [7, 11, 2]);
      expect(ChordTones.parse('F(Dm7)')!.$1, [5, 9, 0]);
      expect(ChordTones.parse('N.C.'), isNull);
    });

    test('카포를 끼우면 실제로 들리는 음이 그만큼 올라간다', () {
      final open = ChordTones.expected('G')!;
      final capo2 = ChordTones.expected('G', soundShift: 2)!;
      expect(open.required, {7, 11, 2});
      expect(capo2.required, {9, 1, 4}); // A 코드 소리
    });

    test('운지에 없는 음은 꼭 들려야 하는 음에서 뺀다', () {
      // 사전의 A9 운지(002200)는 A, E, B만 울려요. 3음(C#)이 없어요.
      final a9 = ChordTones.expected('A9')!;
      expect(a9.required.contains(1), isFalse);
      expect(a9.required, containsAll([9, 4]));
      expect(a9.allowed, contains(11));
    });
  });

  group('코드 소리 판정', () {
    test('맞게 친 코드는 맞다고 한다', () {
      for (final chord in ['C', 'G', 'D', 'Am', 'Em', 'F', 'G7', 'Dm', 'E']) {
        expect(hear(chord, chord), ChordVerdict.good, reason: chord);
      }
    });

    test('다른 코드를 치면 맞다고 하지 않는다', () {
      for (final (played, expected) in [
        ('Am', 'C'),
        ('C', 'Am'),
        ('G', 'C'),
        ('Em', 'G'),
        ('G', 'Em'),
        ('D', 'G'),
        ('E', 'Em'),
        ('Dm', 'D'),
      ]) {
        expect(
          hear(played, expected),
          isNot(ChordVerdict.good),
          reason: '$expected 자리에 $played',
        );
      }
    });

    test('전혀 다른 코드는 틀렸다고 한다', () {
      expect(hear('F', 'G'), ChordVerdict.wrong);
      expect(hear('E', 'C'), ChordVerdict.wrong);
    });

    test('카포를 끼워도 운지 모양 기준으로 판정한다', () {
      expect(hear('G', 'G', capo: 3), ChordVerdict.good);
      expect(hear('C', 'G', capo: 3), isNot(ChordVerdict.good));
    });

    test('소리가 없으면 소리 없음', () {
      final chroma = Chroma.fromSamples(Float32List(16384), sampleRate);
      expect(chroma, isNull);
      expect(
        ChordJudge.judge(chroma, ChordTones.expected('C')!).verdict,
        ChordVerdict.silent,
      );
    });
  });

  group('친 순간 찾기', () {
    test('스트럼한 시각을 10ms 안쪽으로 찾는다', () {
      final signal = Float32List((sampleRate * 3).round());
      const strums = [0.5, 1.0, 1.5, 2.25];
      for (final at in strums) {
        addStrum(signal, 'G', at: at);
      }
      final audio = FakeAudio()..signal = signal;
      final detector = OnsetDetector(sampleRate);
      final found = <double>[];
      // 화면이 버벅일 때처럼 읽는 간격이 들쭉날쭉해도 놓치지 않아야 해요.
      final gaps = [0.015, 0.02, 0.011, 0.034, 0.016];
      for (var i = 0; audio.now < 2.9; i++) {
        audio.now += gaps[i % gaps.length];
        final frame = audio.read()!;
        found.addAll(detector.process(frame.samples, frame.endTime));
      }
      expect(found, hasLength(strums.length));
      for (var i = 0; i < strums.length; i++) {
        expect(found[i], closeTo(strums[i], 0.01));
      }
    });
  });

  group('메트로놈 소리가 마이크로 같이 들어올 때', () {
    test('메트로놈 소리만 들리면 쳤다고도, 코드가 들린다고도 하지 않는다', () {
      final signal = Float32List((sampleRate * 3).round());
      for (var b = 0; b < 5; b++) {
        addClick(signal, at: 0.4 + b * 0.5, accent: b % 4 == 0);
      }
      expect(findOnsets(signal), isEmpty);

      final audio = FakeAudio()
        ..signal = signal
        ..now = 0.45; // 메트로놈 소리가 한창 울리는 순간
      final frame = audio.read()!;
      expect(Chroma.fromSamples(frame.samples, sampleRate), isNull);
    });

    test('메트로놈이 기타보다 훨씬 크게 들어와도 (휴대폰 스피커) 그 소리를 친 것으로 보지 않는다', () {
      // 조용한 데서, 그리고 코드가 울리고 있는 위에서.
      for (final guitar in [0.0, 0.03, 0.3]) {
        final signal = Float32List((sampleRate * 5).round());
        if (guitar > 0) {
          addStrum(signal, 'C', at: 0.1, gain: guitar, until: 4.9);
        }
        for (var b = 0; b < 8; b++) {
          addClick(signal, at: 0.5 + b * 0.5, accent: b % 4 == 0, gain: 1.5);
        }
        expect(
          findOnsets(signal).where((t) => t > 0.3),
          isEmpty,
          reason: '기타 크기 $guitar',
        );
      }
    });

    test('메트로놈이 크게 들어오는 순간에 같이 친 스트로크는 그대로 찾는다', () {
      final signal = Float32List((sampleRate * 5).round());
      final strums = <double>[];
      for (var b = 0; b < 8; b++) {
        final beat = 0.5 + b * 0.5;
        addClick(signal, at: beat, accent: b % 4 == 0, gain: 1.5);
        strums.add(beat);
        addStrum(signal, 'Am', at: beat, gain: 0.15, until: beat + 0.45);
      }
      final found = findOnsets(signal);
      expect(found, hasLength(strums.length));
      for (var i = 0; i < strums.length; i++) {
        expect(found[i], closeTo(strums[i], 0.012));
      }
    });

    test('메트로놈과 겹쳐 쳐도 기타를 친 순간만 찾는다', () {
      final signal = Float32List((sampleRate * 4).round());
      final strums = <double>[];
      for (var b = 0; b < 6; b++) {
        final beat = 0.5 + b * 0.5;
        addClick(signal, at: beat, accent: b % 4 == 0);
        // 박마다 조금씩 다르게: 정박, 40ms 늦게, 70ms 빠르게
        final strum = beat + const [0.0, 0.04, -0.07][b % 3];
        strums.add(strum);
        addStrum(signal, 'Am', at: strum);
      }
      final found = findOnsets(signal);
      expect(found, hasLength(strums.length));
      for (var i = 0; i < strums.length; i++) {
        expect(found[i], closeTo(strums[i], 0.012));
      }
    });

    test('메트로놈이 섞여도 코드 판정은 그대로다', () {
      for (final (played, expected, verdict) in [
        ('C', 'C', ChordVerdict.good),
        ('G', 'G', ChordVerdict.good),
        ('Am', 'Am', ChordVerdict.good),
        ('F', 'G', ChordVerdict.wrong),
      ]) {
        final signal = strummed(played);
        addClick(signal, at: 0.05, accent: true);
        addClick(signal, at: 0.25);
        final chroma = Chroma.fromSamples(signal, sampleRate);
        expect(
          ChordJudge.judge(chroma, ChordTones.expected(expected)!).verdict,
          verdict,
          reason: '$expected 자리에 $played + 메트로놈',
        );
      }
    });
  });

  group('줄 단위 진단 (모델이 들은 음으로)', () {
    /// [midis] 음들이 또렷하게 들렸다고 치고 만든 모델 출력.
    Float64List heardNotes(List<int> midis) {
      final heard = Float64List(45)..fillRange(0, 45, 0.03);
      for (final m in midis) {
        heard[m - 40] = 0.9;
      }
      return heard;
    }

    final cShape = StringCheck.expectedNotes('C')!;
    final cTones = ChordTones.expected('C')!;

    test('운지에서 줄마다 나야 하는 음을 구한다', () {
      expect(cShape, [null, 48, 52, 55, 60, 64]); // x32010
      expect(StringCheck.expectedNotes('G'), [43, 47, 50, 55, 59, 67]);
      // 카포 2: 모든 줄이 두 반음 위
      expect(StringCheck.expectedNotes('C', soundShift: 2), [
        null,
        50,
        54,
        57,
        62,
        66,
      ]);
      expect(StringCheck.expectedNotes('N.C.'), isNull);
    });

    test('다 울리면 모든 줄이 정상이고 코드도 맞음', () {
      final heard = heardNotes([48, 52, 55, 60, 64]);
      final readings = StringCheck.diagnose(heard, cShape);
      expect(readings.map((r) => r.string), [5, 4, 3, 2, 1]);
      expect(readings.every((r) => r.ok), isTrue);
      final j = StringCheck.judge(heard, cTones, cShape);
      expect(j.verdict, ChordVerdict.good);
      expect(j.badStrings, isEmpty);
    });

    test('안 울린 줄을 짚어 준다', () {
      // 2번 줄(1프렛 C)이 안 울림
      final heard = heardNotes([48, 52, 55, 64]);
      final j = StringCheck.judge(heard, cTones, cShape);
      expect(j.badStrings, hasLength(1));
      expect(j.badStrings.single.string, 2);
      expect(j.badStrings.single.state, StringState.silent);
      // 다섯 줄 가운데 한 줄만 빠졌으면 코드는 맞다고 봐요.
      expect(j.verdict, ChordVerdict.good);
    });

    test('다른 프렛을 누른 줄은 얼마나 벗어났는지 알려 준다', () {
      // 4번 줄을 2프렛(E) 대신 3프렛(F)으로 누름
      final heard = heardNotes([48, 53, 55, 60, 64]);
      final j = StringCheck.judge(heard, cTones, cShape);
      final bad = j.badStrings.single;
      expect(bad.string, 4);
      expect(bad.state, StringState.wrongPitch);
      expect(bad.offset, 1);
      // 코드에 없는 음(F)이 들리니까 맞음은 아니에요.
      expect(j.verdict, ChordVerdict.close);
    });

    test('다른 코드를 치면 다름', () {
      final heard = heardNotes([41, 48, 53, 57, 60, 65]); // F 코드
      expect(
        StringCheck.judge(
          heard,
          ChordTones.expected('G')!,
          StringCheck.expectedNotes('G'),
        ).verdict,
        ChordVerdict.wrong,
      );
    });

    test('아무 음도 또렷하지 않으면 소리 없음', () {
      final heard = heardNotes([]);
      expect(
        StringCheck.judge(heard, cTones, cShape).verdict,
        ChordVerdict.silent,
      );
      expect(
        StringCheck.judge(null, cTones, cShape).verdict,
        ChordVerdict.silent,
      );
    });

    test('한 칸 동안 가장 또렷하게 들린 순간을 남긴다', () {
      final acc = NoteAccumulator();
      acc.add(heardNotes([48, 52]));
      acc.add(heardNotes([48, 52]));
      acc.add(heardNotes([])); // 잦아듦
      expect(acc.heard[48 - 40], closeTo(0.9, 1e-9));
      expect(acc.heard[60 - 40], lessThan(0.1));
      acc.reset();
      expect(acc.frames, 0);
      expect(acc.heard[48 - 40], 0);
    });
  });

  group('박자 판정', () {
    TimingJudgement at(double onset, {double bpm = 120}) =>
        TimingJudge.judge(onset: onset, lastBeat: 10, interval: 60 / bpm);

    test('박에 맞으면 정박', () {
      expect(at(10.0).verdict, TimingVerdict.onTime);
      expect(at(10.03).verdict, TimingVerdict.onTime);
      expect(at(10.49).verdict, TimingVerdict.onTime); // 다음 박 직전
      expect(at(10.49).offsetMs, -10);
    });

    test('박 사이(8분음표)에 쳐도 정박', () {
      expect(at(10.25).verdict, TimingVerdict.onTime);
    });

    test('조금 늦거나 빠르면 그렇게 알려 준다', () {
      expect(at(10.08).verdict, TimingVerdict.late);
      expect(at(10.08).offsetMs, 80);
      expect(at(9.93).verdict, TimingVerdict.early);
    });

    test('많이 벗어나면 어긋남', () {
      expect(at(10.12).verdict, TimingVerdict.off);
    });
  });

  group('연습 진행', () {
    const sheet = '''
# 전주
[C] [Am]

[F]가사 [N.C.]쉬고 [G]끝
''';

    test('악보의 코드 순서대로 칸을 만든다', () {
      final steps = stepsOf(sheet);
      expect([for (final s in steps) s.chord], ['C', 'Am', 'F', 'N.C.', 'G']);
      expect(steps[3].isRest, isTrue);
    });

    test('예비박 한 마디 뒤에 한 마디마다 다음 코드로 넘어간다', () {
      final audio = FakeAudio();
      final c = PracticeController(audio: audio, steps: stepsOf(sheet));
      c.start();
      expect(c.running, isTrue);
      expect(audio.bpm, 90);

      var beat = 0;
      void beats(int n) {
        for (var i = 0; i < n; i++) {
          audio.onBeat?.call(beat, beat * 0.5);
          beat++;
        }
      }

      beats(1);
      expect(c.countIn, 4);
      beats(3);
      expect(c.countIn, 1);
      expect(c.step, 0);

      beats(1); // 첫 마디 첫 박
      expect(c.countIn, 0);
      expect(c.step, 0);
      expect(c.beatInBar, 0);
      beats(3);
      expect(c.step, 0);
      beats(1);
      expect(c.step, 1);

      beats(4 * 4); // 나머지 네 칸
      expect(c.running, isFalse);
      expect(c.summary, isNotNull);
      expect(audio.onBeat, isNull); // 메트로놈도 멈춤
    });

    test('코드 길이를 2박으로 바꾸면 2박마다 넘어간다', () {
      final audio = FakeAudio();
      final c = PracticeController(audio: audio, steps: stepsOf(sheet))
        ..setBeatsPerChord(2)
        ..start();
      for (var b = 0; b < 4 + 2; b++) {
        audio.onBeat!(b, b * 0.5);
      }
      expect(c.step, 0);
      audio.onBeat!(6, 3.0);
      expect(c.step, 1);
    });

    test('연주 중에 빠르기를 바꾸면 메트로놈에 바로 전달된다', () {
      final audio = FakeAudio();
      final c = PracticeController(audio: audio, steps: stepsOf(sheet))
        ..start();
      c.setBpm(132);
      expect(audio.bpm, 132);
      c.setBpm(999);
      expect(c.bpm, PracticeController.maxBpm);
      c.setSound(false);
      expect(audio.sound, isFalse);
    });

    test('앞뒤 버튼으로 시작할 코드를 옮긴다', () {
      final c = PracticeController(audio: FakeAudio(), steps: stepsOf(sheet));
      c.nudge(2);
      expect(c.step, 2);
      c.nudge(-5);
      expect(c.step, 0);
    });

    test('메트로놈이 같이 들려도 마이크 소리로 코드와 박자를 판정한다', () async {
      // C, Am 두 칸을 120BPM으로. 첫 칸은 C를 정박에, 둘째 칸은 Am 자리에
      // G를 80ms 늦게 쳐요.
      const interval = 0.5;
      final signal = Float32List((sampleRate * 7).round());
      // 스피커로 튼 메트로놈이 예비박부터 계속 마이크로 들어와요.
      for (var b = 0; b < 12; b++) {
        addClick(signal, at: b * interval, accent: b % 4 == 0);
      }
      for (var b = 4; b < 8; b++) {
        addStrum(signal, 'C', at: b * interval + 0.01, gain: 0.05);
      }
      for (var b = 8; b < 12; b++) {
        addStrum(signal, 'G', at: b * interval + 0.08, gain: 0.3);
      }
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [Am]'),
        bpm: 120,
        judgeMode: JudgeMode.rules,
      );
      await c.setMic(true);
      c.start();

      var beat = 0;
      for (var t = 0.0; t < 6.3 && c.running; t += 0.015) {
        while (beat * interval <= t) {
          audio.onBeat?.call(beat, beat * interval);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }

      expect(c.running, isFalse);
      final first = c.results[0]!, second = c.results[1]!;
      expect(first.chord!.verdict, ChordVerdict.good);
      expect(first.timings, hasLength(4));
      expect(first.meanOffsetMs, closeTo(10, 12));
      expect(
        first.timings.every((t) => t.verdict == TimingVerdict.onTime),
        isTrue,
      );

      expect(second.chord!.verdict, isNot(ChordVerdict.good));
      expect(second.timings, hasLength(4));
      expect(second.meanOffsetMs, closeTo(80, 12));
      expect(second.timings.first.verdict, TimingVerdict.late);

      final summary = c.summary!;
      expect(summary.judgedChords, 2);
      expect(summary.goodChords, 1);
      expect(summary.strums, 8);
      expect(summary.onTimeStrums, 4);
    });

    test('소리로 따라가기: 다음 코드가 들릴 때 넘어간다', () async {
      // 코드마다 길이가 달라요: C는 1.2초, G는 2.3초, 그다음 Am.
      // 박자 수(한 마디 = 2초)로 넘기면 어긋나지만, 소리를 들으면 따라가요.
      final signal = Float32List((sampleRate * 10).round());
      const cAt = 2.0, gAt = 3.2, amAt = 5.5;
      for (final (chord, from, to) in [
        ('C', cAt, gAt),
        ('G', gAt, amAt),
        ('Am', amAt, 8.0),
      ]) {
        for (var t = from; t < to - 0.01; t += 0.5) {
          addStrum(signal, chord, at: t, gain: 0.25, until: to);
        }
      }
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [G] [Am]'),
        bpm: 120,
        judgeMode: JudgeMode.rules,
      )..setFollowBySound(true);
      await c.setMic(true);
      c.start();

      final changedAt = <int, double>{};
      var beat = 0, lastStep = 0;
      for (var t = 0.0; t < 9.9 && c.running; t += 0.015) {
        while (beat * 0.5 <= t) {
          audio.onBeat?.call(beat, beat * 0.5);
          beat++;
        }
        audio.now = t;
        c.listenNow();
        if (c.step != lastStep) {
          lastStep = c.step;
          changedAt[c.step] = t;
        }
      }
      // 코드가 바뀐 뒤 0.5초 안에 따라가요 (소리 창이 0.37초라 조금 늦어요).
      expect(changedAt[1], inInclusiveRange(gAt, gAt + 0.5));
      expect(changedAt[2], inInclusiveRange(amAt, amAt + 0.5));
      // 마지막 칸은 한 마디를 치고 끝나요.
      expect(c.running, isFalse);
      expect(c.results[1]!.chord!.verdict, ChordVerdict.good);
    });

    test('소리로 따라가기: 같은 코드가 이어지면 그 칸은 박자 수로 넘어간다', () async {
      final audio = FakeAudio()..signal = Float32List((sampleRate * 8).round());
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [C] [G]'),
        bpm: 120,
        judgeMode: JudgeMode.rules,
      )..setFollowBySound(true);
      await c.setMic(true);
      c.start();
      for (var b = 0; b < 8; b++) {
        audio.onBeat!(b, b * 0.5);
      }
      expect(c.step, 0);
      audio.onBeat!(8, 4.0); // 한 마디가 지나면 둘째 C로
      expect(c.step, 1);
      for (var b = 9; b < 20; b++) {
        audio.onBeat!(b, b * 0.5);
      }
      expect(c.step, 1); // G는 소리가 들릴 때까지 기다려요
    });

    test('모델 판정에서는 칸마다 줄 단위 진단이 남는다', () async {
      // 소리는 계속 C 코드. 모델 대신 "C 코드 음이 들린다"고 답하는 가짜를 끼워요.
      const interval = 0.5;
      final signal = Float32List((sampleRate * 7).round());
      for (var b = 4; b < 12; b++) {
        addStrum(signal, 'C', at: b * interval);
      }
      final audio = FakeAudio()..signal = signal;
      final cNotes = Float64List(45)..fillRange(0, 45, 0.02);
      for (final m in [48, 52, 55, 60, 64]) {
        cNotes[m - 40] = 0.95;
      }
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [Am]'),
        bpm: 120,
        predict: (_) => cNotes,
      );
      expect(c.judgeMode, JudgeMode.model);
      await c.setMic(true);
      c.start();
      var beat = 0;
      for (var t = 0.0; t < 6.3 && c.running; t += 0.015) {
        while (beat * interval <= t) {
          audio.onBeat?.call(beat, beat * interval);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }

      final first = c.results[0]!.chord!, second = c.results[1]!.chord!;
      expect(first.verdict, ChordVerdict.good);
      expect(first.strings, hasLength(5));
      expect(first.badStrings, isEmpty);

      // Am(x02210) 자리에 C를 침: 5번 줄(A)이 없고, 3번 줄은 두 반음 낮은 G가 들려요.
      expect(second.verdict, isNot(ChordVerdict.good));
      expect(second.badStrings.map((s) => s.string), [5, 3]);
      expect(second.badStrings[0].state, StringState.silent);
      expect(second.badStrings[1].state, StringState.wrongPitch);
      expect(second.badStrings[1].offset, -2);
    });
  });

  group('박자 보정 자동 맞추기', () {
    test('늦게 들리는 만큼을 보정값으로 재요', () {
      final calibrator = LatencyCalibrator();
      const interval = 0.75;
      // 박마다 0.12초쯤 늦게 들림 (조금씩 흔들림)
      const jitter = [0.0, 0.01, -0.01, 0.015, -0.005, 0.0, 0.02, -0.015];
      for (var i = 0; i < jitter.length; i++) {
        expect(calibrator.result, isNull);
        calibrator.addHit(
          onset: i * interval + 0.12 + jitter[i],
          lastBeat: i * interval,
          interval: interval,
        );
      }
      expect(calibrator.done, isTrue);
      expect(calibrator.result, closeTo(0.12, 0.01));
    });

    test('박보다 조금 일찍 친 것은 음수로 재요', () {
      final calibrator = LatencyCalibrator();
      for (var i = 1; i <= 8; i++) {
        // 다음 박 0.03초 전에 침 (그때 가장 최근 박은 앞의 박)
        calibrator.addHit(
          onset: i * 0.75 - 0.03,
          lastBeat: (i - 1) * 0.75,
          interval: 0.75,
        );
      }
      expect(calibrator.result, closeTo(-0.03, 0.001));
    });

    test('박자가 고르지 않으면 재지 못해요', () {
      final calibrator = LatencyCalibrator();
      const offsets = [0.0, 0.2, 0.05, 0.3, 0.1, 0.4, 0.15, 0.5];
      for (var i = 0; i < offsets.length; i++) {
        calibrator.addHit(
          onset: i * 0.75 + offsets[i],
          lastBeat: i * 0.75,
          interval: 0.75,
        );
      }
      expect(calibrator.done, isTrue);
      expect(calibrator.result, isNull);
    });

    test('메트로놈에 맞춰 8번 치면 보정값이 정해지고 저절로 멈춰요', () async {
      const interval = 60 / PracticeController.calibrationBpm;
      const delay = 0.14; // 이 기기에서는 친 소리가 0.14초 늦게 들려요
      final signal = Float32List((sampleRate * 12).round());
      for (var b = 0; b < 12; b++) {
        addClick(signal, at: b * interval, accent: b % 4 == 0);
        if (b >= 1) addStrum(signal, 'G', at: b * interval + delay, gain: 0.2);
      }
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(audio: audio, steps: stepsOf('[G]가 [C]나'));
      expect(await c.startCalibration(), MicStatus.ok);
      expect(c.calibrating, isTrue);
      expect(audio.bpm, PracticeController.calibrationBpm);
      expect(audio.sound, isTrue);

      var nextBeat = 0;
      while (audio.now < 11 && c.calibrating) {
        audio.now += 0.015;
        if (audio.now >= nextBeat * interval) {
          audio.onBeat!(nextBeat, nextBeat * interval);
          nextBeat++;
        }
        c.listenNow();
      }
      expect(c.calibrating, isFalse);
      expect(c.calibrationOk, isTrue);
      expect(c.latency, closeTo(delay, 0.03));
      expect(c.latencyCustom, isTrue);
      expect(c.micOn, isFalse, reason: '재려고 켠 마이크는 다시 꺼요');
      expect(audio.onBeat, isNull, reason: '메트로놈도 멈춰요');
      c.dispose();
    });

    test('재는 도중에 그만두면 보정값은 그대로예요', () async {
      final audio = FakeAudio()..signal = Float32List(44100);
      final c = PracticeController(audio: audio, steps: stepsOf('[G]가'));
      await c.setMic(true);
      await c.startCalibration();
      c.cancelCalibration();
      expect(c.calibrating, isFalse);
      expect(c.calibrationOk, isNull);
      expect(c.latencyCustom, isFalse);
      expect(c.micOn, isTrue, reason: '원래 켜져 있던 마이크는 그대로 둬요');
      c.dispose();
    });
  });

  group('연습 코치', () {
    SessionRecord session({
      double bpm = 90,
      int chords = 10,
      int good = 10,
      int close = 0,
      int strums = 40,
      int onTime = 40,
      int offset = 0,
    }) => SessionRecord(
      songId: 's',
      bpm: bpm,
      chords: chords,
      goodChords: good,
      closeChords: close,
      strums: strums,
      onTime: onTime,
      meanOffsetMs: offset,
    );

    test('판정한 코드가 서넛뿐이어도, 그게 틀렸으면 박자만 보고 올리자고 하지 않는다', () {
      // 코드 3개를 다 틀렸는데 박자는 다 맞았어요.
      var advice = CoachAdvice.forSession(session(chords: 3, good: 0));
      expect(advice.suggestedBpm, isNull);
      // 셋 다 "비슷"(다른 코드를 치고 있을 수 있어요)이어도 올리지 않아요.
      advice = CoachAdvice.forSession(session(chords: 3, good: 0, close: 3));
      expect(advice.suggestedBpm, isNull);
      // 셋 다 맞았으면 올려요. 판정한 코드가 없으면 (마이크로 코드를 못 들음) 박자만 봐요.
      expect(
        CoachAdvice.forSession(session(chords: 3, good: 3)).suggestedBpm,
        95,
      );
      expect(
        CoachAdvice.forSession(session(chords: 0, good: 0)).suggestedBpm,
        95,
      );
    });

    test('잘 쳤으면 빠르기를 올리자고 한다', () {
      final advice = CoachAdvice.forSession(session(good: 9, onTime: 34));
      expect(advice.suggestedBpm, 95);
      expect(advice.message, contains('95 BPM'));
    });

    test('코드가 많이 틀리면 빠르기를 낮추자고 한다', () {
      final advice = CoachAdvice.forSession(session(good: 5));
      expect(advice.suggestedBpm, 80);
      expect(advice.message, contains('코드'));
    });

    test('"비슷"은 절반으로 친다: 꾸밈음이 좀 섞인 연주에 낮추라고 하지 않는다', () {
      // 열 개 가운데 다섯은 맞음, 다섯은 비슷 (음 하나가 더 들리거나 덜 울림).
      final advice = CoachAdvice.forSession(session(good: 5, close: 5));
      expect(advice.suggestedBpm, isNull);
      expect(advice.message, contains('한 번 더'));
    });

    test('거의 다 "비슷"이면 (장조 자리에 단조를 침) 낮추자고 한다', () {
      final advice = CoachAdvice.forSession(session(good: 0, close: 10));
      expect(advice.suggestedBpm, 80);
      expect(advice.message, contains('코드'));
    });

    test('"비슷"이 섞여 있으면 올리자고는 하지 않는다', () {
      final advice = CoachAdvice.forSession(session(good: 7, close: 3));
      expect(advice.suggestedBpm, isNull);
    });

    test('"비슷"의 수도 저장했다가 다시 읽는다 (옛 기록에는 없어서 0)', () {
      final saved = SessionRecord.fromJson(session(good: 5, close: 5).toJson());
      expect(saved.closeChords, 5);
      expect(saved.chordRate, 0.75);
      final old = SessionRecord.fromJson(const {'chords': 10, 'good': 5});
      expect(old.closeChords, 0);
      expect(old.chordRate, 0.5);
    });

    test('박자가 많이 흔들려도 빠르기를 낮추자고 한다', () {
      final advice = CoachAdvice.forSession(session(onTime: 15, offset: 45));
      expect(advice.suggestedBpm, 80);
      expect(advice.message, contains('박자'));
      expect(advice.message, contains('45ms 늦게'));
    });

    test('애매하면 지금 빠르기로 한 번 더', () {
      final advice = CoachAdvice.forSession(session(good: 8, onTime: 30));
      expect(advice.suggestedBpm, isNull);
    });

    test('너무 짧게 쳤으면 추천을 미룬다', () {
      final advice = CoachAdvice.forSession(
        session(chords: 2, good: 2, strums: 3, onTime: 3),
      );
      expect(advice.suggestedBpm, isNull);
    });

    test('가장 느린 빠르기에서는 더 낮추자고 하지 않는다', () {
      final advice = CoachAdvice.forSession(session(bpm: 40, good: 2));
      expect(advice.suggestedBpm, isNull);
    });

    test('연습을 기록하고 약한 코드를 찾는다', () {
      final history = PracticeHistory();
      final c = PracticeController(
        audio: FakeAudio(),
        steps: stepsOf('[C] [F] [C] [F] [F]'),
      );
      ChordJudgement wrongF() => const ChordJudgement(
        ChordVerdict.wrong,
        strings: [
          StringReading(6, StringState.ok),
          StringReading(2, StringState.silent),
        ],
      );
      c.results[0] = StepResult()
        ..chord = const ChordJudgement(ChordVerdict.good);
      c.results[1] = StepResult()..chord = wrongF();
      c.results[2] = StepResult()
        ..chord = const ChordJudgement(ChordVerdict.good);
      c.results[3] = StepResult()..chord = wrongF();
      c.results[4] = StepResult()
        ..chord = const ChordJudgement(ChordVerdict.good)
        ..timings.add(const TimingJudgement(0.01, TimingVerdict.onTime));

      final record = history.addRun('song', c)!;
      expect(record.chords, 5);
      expect(record.goodChords, 3);
      expect(record.strums, 1);
      expect(history.chords['F']!.tries, 3);
      expect(history.chords['F']!.good, 1);
      expect(history.chords['F']!.worstString, 2);

      final weak = history.weakChords();
      expect(weak.map((e) => e.key), ['F']); // C는 두 번뿐이라 아직 판단하지 않아요
    });

    test('기록은 저장했다가 다시 읽을 수 있다', () {
      final stat = ChordStat(tries: 4, good: 1, badStrings: {2: 3});
      final back = ChordStat.fromJson(stat.toJson());
      expect(back.tries, 4);
      expect(back.good, 1);
      expect(back.badStrings, {2: 3});
      final s = SessionRecord.fromJson(session(bpm: 104, offset: -30).toJson());
      expect(s.bpm, 104);
      expect(s.meanOffsetMs, -30);
    });
  });
}
