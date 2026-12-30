// 독립 검토에서 직접 돌려 확인된 문제들이 다시 생기지 않는지 확인해요.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/models/song.dart';
import 'package:korean_chord_app/practice/audio/practice_audio_base.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/dsp/note_spectrum.dart';
import 'package:korean_chord_app/practice/practice_bar.dart';
import 'package:korean_chord_app/practice/practice_coach.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/practice/string_check.dart';
import 'package:korean_chord_app/practice/string_probe.dart';
import 'package:korean_chord_app/practice/string_probe_sheet.dart';
import 'package:korean_chord_app/practice/timing_judge.dart';
import 'package:korean_chord_app/screens/song_detail_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show FakeAudio, sampleRate, stepsOf;

/// 마이크가 실제로 켜져 있는지 기억하고, 켜는 데 시간이 걸리는 가짜 소리 장치.
class MicAudio extends FakeAudio {
  bool micLive = false;
  Duration micDelay = Duration.zero;

  @override
  Future<MicStatus> startMic() async {
    await Future<void>.delayed(micDelay);
    micLive = true;
    return MicStatus.ok;
  }

  @override
  void stopMic() => micLive = false;
}

/// 모델 대신: [chord]를 운지 사전대로 친 소리가 들린다고 답해요.
Float64List Function(Float64List) hears(String Function() chord) => (_) {
  final out = Float64List(45)..fillRange(0, 45, 0.02);
  for (final m in StringCheck.expectedNotes(chord())!) {
    if (m != null) out[m - 40] = 0.95;
  }
  return out;
};

/// 소리 분석이 "조용하지 않다"고 볼 만한 아무 소리.
Float32List buzz(double seconds) {
  final out = Float32List((seconds * sampleRate).round());
  for (var i = 0; i < out.length; i++) {
    out[i] = (i % 200) < 100 ? 0.2 : -0.2;
  }
  return out;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('소리로 따라가기 + 구간 반복: 구간 끝에서 멈춰 서지 않고 바퀴가 돈다', () async {
    final audio = FakeAudio()..signal = buzz(30);
    var playing = 'C';
    final c = PracticeController(
      audio: audio,
      steps: stepsOf('[C] [G] [Am] [F]'),
      bpm: 120,
      beatsPerChord: 2,
      predict: hears(() => playing),
    )..setFollowBySound(true);
    await c.setMic(true);
    c.setLoop(0, 1); // C → G 만 되풀이. 구간 다음 코드는 Am
    c.start();
    var beat = 0;
    double? enteredC;
    for (var t = 0.0; t < 20 && c.running; t += 0.015) {
      while (beat * 0.5 <= t) {
        audio.onBeat?.call(beat, beat * 0.5);
        beat++;
      }
      // 구간을 맞게 쳐요: C를 1초 치고 G로 바꿔요. G에서는 계속 G.
      if (c.countIn > 0 || c.step != 0) enteredC = null;
      if (c.countIn == 0 && c.step == 0) enteredC ??= t;
      playing = c.step == 0 && (enteredC == null || t - enteredC < 1.0)
          ? 'C'
          : 'G';
      audio.now = t;
      c.listenNow();
    }
    c.stop();
    // 고치기 전에는 한 바퀴도 못 돌고 G에 서 있었어요.
    expect(c.passes.where((p) => p.complete).length, greaterThanOrEqualTo(3));
    expect(c.step, lessThanOrEqualTo(1));
  });

  test('마이크를 허용할지 묻는 동안 화면을 나가면 마이크가 켜진 채 남지 않는다', () async {
    final audio = MicAudio()..micDelay = const Duration(milliseconds: 30);
    final c = PracticeController(audio: audio, steps: stepsOf('[C] [G]'));
    final pending = c.setMic(true);
    c.dispose();
    await pending; // 고치기 전에는 여기서 오류가 났고 마이크가 켜져 있었어요.
    expect(audio.micLive, isFalse);
  });

  test('한 줄씩 확인·박자 맞추기를 켜는 도중에 화면을 나가도 마찬가지다', () async {
    for (final begin in <Future<MicStatus> Function(PracticeController)>[
      (c) => c.startProbe(0),
      (c) => c.startCalibration(),
    ]) {
      final audio = MicAudio()..micDelay = const Duration(milliseconds: 30);
      final c = PracticeController(audio: audio, steps: stepsOf('[C] [G]'));
      final pending = begin(c);
      c.dispose();
      await pending;
      expect(audio.micLive, isFalse);
      expect(audio.onBeat, isNull);
    }
  });

  test('마이크 없이 끝까지 친 뒤 다시 시작하면 처음부터 친다', () {
    final audio = FakeAudio();
    final c = PracticeController(
      audio: audio,
      steps: stepsOf('[C] [G] [Am]'),
      beatsPerChord: 1,
    );
    Set<int> play() {
      c.start();
      final seen = <int>{};
      for (var b = 0; c.running && b < 50; b++) {
        audio.onBeat!(b, b * 0.5);
        if (c.running && c.countIn == 0) seen.add(c.step);
      }
      return seen;
    }

    expect(play(), {0, 1, 2});
    expect(c.results, isEmpty);
    expect(play(), {0, 1, 2}); // 고치기 전에는 {2}

    // 마지막 코드로 일부러 옮긴 뒤 시작하면 거기서부터 쳐요.
    c.nudge(-1);
    c.nudge(1);
    expect(play(), {2});
  });

  test('치는 도중에 다음 코드로 옮기면 옮긴 칸을 처음부터 세고, 그 바퀴는 끝까지 친 것으로 치지 않는다', () {
    final audio = FakeAudio();
    final c = PracticeController(
      audio: audio,
      steps: stepsOf('[C] [G] [Am] [F]'),
      beatsPerChord: 4,
    );
    c.start();
    for (var b = 0; b <= 6; b++) {
      audio.onBeat!(b, b * 0.5); // 4, 5, 6번 박이 첫 칸
    }
    expect(c.step, 0);
    c.nudge(1); // C의 셋째 박에서 "다음 코드"
    expect(c.step, 1);
    for (var b = 7; b <= 9; b++) {
      audio.onBeat!(b, b * 0.5);
      expect(c.step, 1, reason: '$b번 박'); // 고치기 전에는 8번 박에 넘어갔어요.
    }
    audio.onBeat!(10, 5.0);
    expect(c.step, 2);

    c.results[1] = StepResult()
      ..chord = const ChordJudgement(ChordVerdict.good);
    for (var b = 11; c.running && b < 40; b++) {
      audio.onBeat!(b, b * 0.5);
    }
    expect(c.running, isFalse);
    expect(c.passes.single.complete, isFalse);
  });

  test('멈출 때 치다 만 칸에서 잡힌 소리는 박자 기록에 남기지 않는다', () async {
    final audio = FakeAudio();
    final c = PracticeController(
      audio: audio,
      steps: stepsOf('[C] [G]'),
      beatsPerChord: 4,
    );
    await c.setMic(true);
    c.start();
    for (var b = 0; b <= 5; b++) {
      audio.onBeat!(b, b * 0.5);
    }
    // 멈춤 버튼을 누르는 소리가 "친 순간"으로 잡혔어요. 코드는 아직 판정 전.
    c.results[0] = StepResult()
      ..timings.add(const TimingJudgement(0.2, TimingVerdict.off));
    c.stop();
    expect(c.summary, isNull);
    expect(c.newPasses, isEmpty);

    // 앞 칸을 제대로 판정한 뒤라면 그 칸의 기록은 남아요.
    c.start();
    for (var b = 0; b <= 9; b++) {
      audio.onBeat!(b, b * 0.5);
    }
    expect(c.step, 1);
    c.results[0] = StepResult()
      ..chord = const ChordJudgement(ChordVerdict.good)
      ..timings.add(const TimingJudgement(0.0, TimingVerdict.onTime));
    c.results[1] = StepResult()
      ..timings.add(const TimingJudgement(0.2, TimingVerdict.off));
    c.stop();
    expect(c.summary!.strums, 1);
    expect(c.summary!.onTimeStrums, 1);
    final session = PracticeHistory().addPass('s', c, c.newPasses.single)!;
    expect(session.strums, 1);
  });

  testWidgets('연주 중에 "한 줄씩 확인"을 열면 결과 창이 그 위에 겹치지 않는다', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    final audio = FakeAudio()..signal = Float32List(16384);
    await tester.pumpWidget(
      MaterialApp(
        home: SongDetailScreen(
          song: const Song(
            id: 't',
            title: '시험',
            artist: '시험',
            originalKey: 'C',
            sheet: '[C]하나 [G]둘 [Am]셋 [F]넷',
          ),
          practiceAudio: audio,
        ),
      ),
    );
    await tester.tap(find.byTooltip('연습 모드'));
    await tester.pumpAndSettle();
    final c = tester.widget<PracticeBar>(find.byType(PracticeBar)).controller;
    await c.setMic(true);
    c.start();
    for (var b = 0; b <= 9; b++) {
      audio.onBeat!(b, b * 0.5);
    }
    await tester.pump();
    expect(c.running, isTrue);
    c.results[0] = StepResult()
      ..chord = const ChordJudgement(ChordVerdict.good);

    // 화면의 "한 줄씩 확인 ›"이 하는 일
    showStringProbe(tester.element(find.byType(PracticeBar)), c);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(c.probe, isNotNull);
    expect(find.byType(BottomSheet), findsOneWidget); // 고치기 전에는 두 개
    expect(find.text('연습 결과'), findsNothing);
    c.endProbe();
    await tester.pumpAndSettle();
  });

  group('한 줄씩 확인: 앞에 튕긴 줄이 아직 울릴 때', () {
    // C 코드(x32010): 5번 줄부터 C3 E3 G3 C4 E4
    const cShape = [null, 48, 52, 55, 60, 64];

    Float64List probs(Map<int, double> loud) {
      final out = Float64List(45)..fillRange(0, 45, 0.02);
      loud.forEach((midi, p) => out[midi - 40] = p);
      return out;
    }

    Float64List levels(Map<int, double> loud) {
      final out = Float64List(NoteSpectrum.size);
      loud.forEach((midi, a) => out[midi - NoteSpectrum.lowMidi] = a);
      return out;
    }

    /// 5번 줄(C3)은 잘 울렸고, 그 소리가 남은 채로 4번 줄을 [at]초에 튕겨요.
    /// 치기 전 C3의 크기는 [before], 친 뒤에는 [after].
    void pluckFourth(
      StringProbe probe,
      double at, {
      required double before,
      required double after,
    }) {
      final heard = probs({48: 0.95});
      for (var t = at - 0.6; t < at - 0.01; t += 0.09) {
        probe.add(t, const [], heard, levels: levels({48: before}));
      }
      expect(probe.add(at, [at], heard, levels: levels({48: after})), isTrue);
      for (var t = at + 0.09; t < at + 0.7 && probe.listening; t += 0.09) {
        probe.add(t, const [], heard, levels: levels({48: after}));
      }
      expect(probe.listening, isFalse);
    }

    StringProbe atFourth() {
      final probe = StringProbe(chord: 'C', expected: cShape);
      probe.add(0.5, const [], null);
      probe.add(1.0, [1.0], probs({48: 0.9}), levels: levels({48: 0.2}));
      for (var t = 1.09; probe.listening; t += 0.09) {
        probe.add(t, const [], probs({48: 0.9}), levels: levels({48: 0.2}));
      }
      expect(probe.readings[5]!.state, ProbeState.ok);
      expect(probe.current, 4);
      return probe;
    }

    test('막힌 줄을 쳤는데 앞줄 소리만 남아 있으면 "옆줄"이 아니라 "안 울려요"', () {
      final probe = atFourth();
      pluckFourth(probe, 2.5, before: 0.10, after: 0.08);
      expect(probe.readings[4], isNull); // 한 번 더 튕겨 보라고 해요
      expect(probe.unclear, isTrue);
      pluckFourth(probe, 4.0, before: 0.05, after: 0.04);
      expect(probe.readings[4]!.state, ProbeState.muted);
    });

    test('앞줄을 정말로 다시 쳤으면 (소리가 뚜렷이 커지면) "옆줄을 쳤을 수 있어요"', () {
      final probe = atFourth();
      pluckFourth(probe, 2.5, before: 0.05, after: 0.2);
      expect(probe.readings[4]!.state, ProbeState.otherString);
    });

    test('소리로: 5번 줄이 길게 울리는 동안 막힌 4번 줄을 쳐도 "안 울려요" (학습 모델, 합성음)', () async {
      final signal = Float32List((sampleRate * 6).round());
      addPluck(signal, 48, at: 1.0, ring: 6);
      addPluck(signal, 52, at: 2.5, dead: true);
      addPluck(signal, 52, at: 4.0, dead: true);
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(audio: audio, steps: stepsOf('[C]'));
      expect(await c.startProbe(), MicStatus.ok);
      final probe = c.probe!;
      for (var t = 0.0; t < 6; t += 0.015) {
        audio.now = t;
        c.listenNow();
      }
      c.endProbe();
      expect(probe.readings[5]!.state, ProbeState.ok);
      expect(probe.readings[4]!.state, ProbeState.muted); // 고치기 전: otherString
    });

    test('소리로: 4번 줄 차례에 5번 줄을 다시 치면 여전히 "옆줄"이라고 한다 (학습 모델, 합성음)', () async {
      final signal = Float32List((sampleRate * 5).round());
      addPluck(signal, 48, at: 1.0, ring: 6);
      addPluck(signal, 48, at: 2.5, ring: 6);
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(audio: audio, steps: stepsOf('[C]'));
      expect(await c.startProbe(), MicStatus.ok);
      final probe = c.probe!;
      for (var t = 0.0; t < 5; t += 0.015) {
        audio.now = t;
        c.listenNow();
      }
      c.endProbe();
      expect(probe.readings[4]!.state, ProbeState.otherString);
    });
  });
}

/// 줄 하나를 튕긴 소리를 [out]에 더해요. [dead]면 음 없이 툭 소리만 나요.
void addPluck(
  Float32List out,
  int midi, {
  required double at,
  bool dead = false,
  double ring = 1.0,
}) {
  final start = (at * sampleRate).round();
  final random = math.Random(midi);
  final hz = 440 * math.pow(2, (midi - 69) / 12).toDouble();
  for (var i = start; i < out.length && i < start + sampleRate * ring; i++) {
    final t = (i - start) / sampleRate;
    if (dead) {
      out[i] += 0.3 * (random.nextDouble() * 2 - 1) * math.exp(-t * 60);
      continue;
    }
    for (var h = 1; h <= 6; h++) {
      out[i] +=
          0.2 /
          h *
          math.exp(-2.2 * t) *
          (1 - math.exp(-t * 900)) *
          math.sin(2 * math.pi * hz * h * t);
    }
  }
}
