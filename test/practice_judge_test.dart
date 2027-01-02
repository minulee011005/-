import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/models/song.dart';
import 'package:korean_chord_app/practice/audio/practice_audio_base.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/chord_tones.dart';
import 'package:korean_chord_app/practice/practice_coach.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/practice/string_check.dart';
import 'package:korean_chord_app/practice/string_probe.dart';
import 'package:korean_chord_app/practice/string_probe_sheet.dart';
import 'package:korean_chord_app/screens/song_detail_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart'
    show FakeAudio, addClick, addStrum, sampleRate, stepsOf;

/// 마이크를 허락받지 못한 기기.
class NoMicAudio extends FakeAudio {
  NoMicAudio(this.status);
  final MicStatus status;

  @override
  Future<MicStatus> startMic() async => status;
}

/// 음마다 울릴 확률: [loud]에 적힌 음만 그 값, 나머지는 거의 0.
Float64List notes(Map<int, double> loud) {
  final out = Float64List(45)..fillRange(0, 45, 0.02);
  loud.forEach((midi, p) => out[midi - 40] = p);
  return out;
}

void main() {
  // C 코드(x32010): 5번 줄부터 C3 E3 G3 C4 E4
  const cShape = [null, 48, 52, 55, 60, 64];
  final cTones = ChordTones.expected('C')!;

  group('확실하지 않은 소리', () {
    test('약하게 들린 줄은 "약함"으로 남기고 틀렸다고 세지 않는다', () {
      final heard = notes({48: 0.9, 52: 0.9, 55: 0.3, 60: 0.9, 64: 0.9});
      final j = StringCheck.judge(heard, cTones, cShape);
      expect(j.verdict, ChordVerdict.good);
      expect(j.badStrings, isEmpty);
      expect(j.weakStrings.map((s) => s.string), [3]);
    });

    test('거의 안 들린 줄은 "안 울림"이고, 줄이 많은 코드는 한 줄까지 봐준다', () {
      // 1번 줄(E4)이 안 울려도 같은 음이름이 4번 줄(E3)에 있어서 코드 소리는 맞아요.
      final one = notes({48: 0.9, 52: 0.9, 55: 0.9, 60: 0.9, 64: 0.05});
      final j = StringCheck.judge(one, cTones, cShape);
      expect(j.badStrings.single.string, 1);
      expect(j.badStrings.single.state, StringState.silent);
      expect(j.verdict, ChordVerdict.good);

      // 3번 줄(G3)은 이 코드에서 하나뿐인 5음이라, 안 울리면 맞다고 하지 않아요.
      final fifth = notes({48: 0.9, 52: 0.9, 55: 0.05, 60: 0.9, 64: 0.9});
      expect(
        StringCheck.judge(fifth, cTones, cShape).verdict,
        ChordVerdict.close,
      );

      final two = notes({48: 0.9, 52: 0.05, 55: 0.9, 60: 0.9, 64: 0.05});
      expect(
        StringCheck.judge(two, cTones, cShape).verdict,
        isNot(ChordVerdict.good),
      );
    });

    test('코드에 없는 음은 아주 또렷할 때만 틀렸다고 본다', () {
      // F#3(54)은 C 코드에 없는 음
      final faint = notes({
        48: 0.9,
        52: 0.9,
        55: 0.9,
        60: 0.9,
        64: 0.9,
        54: 0.6,
      });
      expect(
        StringCheck.judge(faint, cTones, cShape).verdict,
        ChordVerdict.good,
      );
      final clear = notes({
        48: 0.9,
        52: 0.9,
        55: 0.9,
        60: 0.9,
        64: 0.9,
        54: 0.9,
      });
      expect(
        StringCheck.judge(clear, cTones, cShape).verdict,
        isNot(ChordVerdict.good),
      );
    });

    test('못 들었거나 너무 짧게 들은 칸은 결과와 기록에 넣지 않는다', () {
      final audio = FakeAudio();
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [G] [Am]'),
      );
      c.start();
      for (var b = 0; b <= 4; b++) {
        audio.onBeat!(b, b * 0.5);
      }
      c.results[0] = StepResult()
        ..chord = const ChordJudgement(ChordVerdict.unsure);
      c.results[1] = StepResult()
        ..chord = const ChordJudgement(ChordVerdict.silent);
      c.results[2] = StepResult()
        ..chord = const ChordJudgement(ChordVerdict.good);
      c.stop();

      final summary = c.summary!;
      expect(summary.judgedChords, 1);
      expect(summary.goodChords, 1);
      expect(summary.unheardChords, 2);

      final history = PracticeHistory();
      final record = history.addRun('song', c)!;
      expect(record.chords, 1);
      expect(history.chords.keys, ['Am']);
    });

    test('아주 짧은 칸은 들을 시간이 모자라서 틀렸다고 하지 않는다', () async {
      // 한 칸이 0.36초: 앞 코드 소리가 가라앉기를 기다리면 들을 시간이 거의 없어요.
      const interval = 0.36;
      final signal = Float32List((sampleRate * 5).round());
      for (var b = 4; b < 9; b++) {
        addStrum(signal, 'G', at: b * interval, gain: 0.25);
      }
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [C] [C] [C]'),
        bpm: 167,
        beatsPerChord: 1,
        // 모델은 "G 코드가 들린다"고 답해요 (C 자리에서는 틀린 소리).
        predict: (_) =>
            notes({43: 0.95, 47: 0.95, 50: 0.95, 55: 0.95, 59: 0.95}),
      );
      await c.setMic(true);
      c.start();
      var beat = 0;
      for (var t = 0.0; t < 4.5 && c.running; t += 0.015) {
        while (beat * interval <= t) {
          audio.onBeat?.call(beat, beat * interval);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }
      expect(c.running, isFalse);
      for (final r in c.results.values) {
        expect(r.chord?.verdict.judged ?? false, isFalse);
      }
      expect(c.summary!.judgedChords, 0);
      expect(PracticeHistory().addRun('song', c)?.chords ?? 0, 0);
    });
  });

  group('기타가 아닌 소리 (메트로놈 소리와 함께 들릴 때)', () {
    /// 11초짜리 소리를 만들어 [C] [G] [Am] [F]를 한 마디씩 연습시켜요.
    Future<PracticeController> practise(
      JudgeMode mode,
      void Function(Float32List signal, math.Random random) fill,
    ) async {
      final signal = Float32List((sampleRate * 12).round());
      fill(signal, math.Random(7));
      for (var b = 0; b < 24; b++) {
        addClick(signal, at: b * 0.5, accent: b % 4 == 0, gain: 0.3);
      }
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [G] [Am] [F]'),
        bpm: 120,
        judgeMode: mode,
      );
      await c.setMic(true);
      c.start();
      var beat = 0;
      for (var t = 0.0; t < 11.5 && c.running; t += 0.015) {
        while (beat * 0.5 <= t) {
          audio.onBeat?.call(beat, beat * 0.5);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }
      expect(c.running, isFalse);
      return c;
    }

    void whiteNoise(Float32List signal, math.Random random) {
      for (var i = 0; i < signal.length; i++) {
        signal[i] = 0.2 * (random.nextDouble() * 2 - 1);
      }
    }

    /// 책상을 두드리는 것 같은 짧은 잡음.
    void taps(Float32List signal, math.Random random) {
      for (var t = 2.1; t < 11; t += 0.37) {
        final start = (t * sampleRate).round();
        for (var i = 0; i < 2000; i++) {
          signal[start + i] +=
              0.3 * (random.nextDouble() * 2 - 1) * math.exp(-i / 300);
        }
      }
    }

    /// 한 줄만 울리는 소리 (G3).
    void oneString(Float32List signal, math.Random random) {
      for (var i = 0; i < signal.length; i++) {
        final t = i / sampleRate;
        var v = 0.0;
        for (var h = 1; h <= 5; h++) {
          v += math.sin(2 * math.pi * 196 * h * t) / h;
        }
        signal[i] += 0.2 * v * math.exp(-1.5 * (t % 1.0));
      }
    }

    void expectNothingCounted(PracticeController c) {
      final summary = c.summary!;
      expect(summary.judgedChords, 0);
      expect(summary.unheardChords, 4);
      // 기타 소리를 확인하지 못한 칸은 박자와 코드 바꾸기 기록에도 안 들어가요.
      expect(summary.strums, 0);
      expect(summary.starts, 0);
      final history = PracticeHistory();
      expect(history.addRun('song', c), isNull);
      expect(history.chords, isEmpty);
      expect(history.spots, isEmpty);
    }

    test('모델: 잡음, 두드리는 소리, 한 줄만 울리는 소리는 틀렸다고 하지 않는다', () async {
      expectNothingCounted(await practise(JudgeMode.model, whiteNoise));
      expectNothingCounted(await practise(JudgeMode.model, taps));
      expectNothingCounted(await practise(JudgeMode.model, oneString));
    });

    test('규칙: 잡음은 틀렸다고 하지 않는다 (음이 있는 소리는 규칙으로는 못 가려요)', () async {
      expectNothingCounted(await practise(JudgeMode.rules, whiteNoise));
    });

    for (final mode in JudgeMode.values) {
      test('${mode.name}: 작게 쳐도 다른 코드는 여전히 틀렸다고 한다', () async {
        final c = await practise(mode, (signal, _) {
          for (var b = 4; b < 22; b++) {
            addStrum(signal, 'G', at: b * 0.5, gain: 0.02);
          }
        });
        expect(
          [for (final r in c.results.values) r.chord!.verdict],
          [
            ChordVerdict.wrong,
            ChordVerdict.good,
            ChordVerdict.wrong,
            ChordVerdict.wrong,
          ],
        );
        expect(c.summary!.strums, greaterThan(8));
      });
    }
  });

  group('한 줄씩 튕겨서 확인', () {
    /// 지금 묻는 줄을 [at]초에 튕겼고 모델이 [heard]를 들었다고 넣어 줘요.
    void pluck(StringProbe probe, double at, Float64List? heard) {
      probe.add(at - 0.5, const [], null); // 튕기기 전의 조용한 시간
      expect(probe.add(at, [at], heard), isTrue);
      expect(probe.listening, isTrue);
      for (var t = at + 0.09; t < at + 0.7 && probe.listening; t += 0.09) {
        probe.add(t, const [], heard);
      }
      expect(probe.listening, isFalse);
    }

    test('굵은 줄부터 차례로 묻고, 맞게 울리면 다음 줄로 넘어간다', () {
      final probe = StringProbe(chord: 'C', expected: cShape);
      expect(probe.strings, [5, 4, 3, 2, 1]);
      expect(probe.current, 5);
      pluck(probe, 1.0, notes({48: 0.9}));
      expect(probe.readings[5]!.state, ProbeState.ok);
      expect(probe.current, 4);
    });

    test('치기 전의 조용한 시간은 틀린 것으로 세지 않는다', () {
      final probe = StringProbe(chord: 'C', expected: cShape);
      for (var t = 0.0; t < 5; t += 0.09) {
        expect(probe.add(t, const [], null), isFalse);
      }
      expect(probe.readings, isEmpty);
      expect(probe.current, 5);
    });

    test('음이 안 들리면 먼저 한 번 더 튕겨 보라고 하고, 또 안 들리면 "안 울려요"', () {
      final probe = StringProbe(chord: 'C', expected: cShape);
      pluck(probe, 1.0, notes({}));
      // 한 번으로는 정하지 않아요 (주변 소리였을 수도, 살짝 스쳤을 수도 있어요).
      expect(probe.readings, isEmpty);
      expect(probe.unclear, isTrue);
      expect(probe.current, 5);
      pluck(probe, 2.0, notes({}));
      expect(probe.readings[5]!.state, ProbeState.muted);
      expect(probe.unclear, isFalse);

      // 소리가 너무 작아서 분석하지 못했어도 친 순간은 잡혔으니 같아요.
      probe.retry(5);
      pluck(probe, 4.0, null);
      pluck(probe, 5.0, null);
      expect(probe.readings[5]!.state, ProbeState.muted);
      expect(probeAdvice(probe.readings[5]!, 3), contains('프렛 바로 뒤'));
    });

    test('한 번 안 들렸어도 다시 쳐서 잘 울리면 맞다고 한다', () {
      final probe = StringProbe(chord: 'C', expected: cShape);
      pluck(probe, 1.0, notes({}));
      pluck(probe, 2.0, notes({48: 0.9}));
      expect(probe.readings[5]!.state, ProbeState.ok);
      // 다음 줄은 다시 처음부터 세요.
      pluck(probe, 3.0, notes({}));
      expect(probe.readings.containsKey(4), isFalse);
    });

    test('묻기 시작한 직후의 소리(버튼 소리, 앞줄의 남은 소리)는 받지 않는다', () {
      final probe = StringProbe(chord: 'C', expected: cShape);
      probe.add(1.0, const [], null);
      expect(probe.add(1.2, [1.2], notes({})), isFalse);
      expect(probe.listening, isFalse);
      expect(probe.add(1.5, [1.5], notes({48: 0.9})), isTrue);
      expect(probe.listening, isTrue);
    });

    test('다른 프렛을 눌렀으면 높은지 낮은지 알려 준다', () {
      final probe = StringProbe(chord: 'C', expected: cShape);
      pluck(probe, 1.0, notes({49: 0.9})); // C3 대신 C#3
      final r = probe.readings[5]!;
      expect(r.state, ProbeState.wrongPitch);
      expect(r.offset, 1);
      expect(probeAdvice(r, 3), contains('1프렛 낮은 칸'));
    });

    test('옆줄을 쳤으면 다시 치라고 한다', () {
      final probe = StringProbe(chord: 'C', expected: cShape);
      pluck(probe, 1.0, notes({52: 0.9})); // 5번 줄 차례에 4번 줄 소리
      expect(probe.readings[5]!.state, ProbeState.otherString);
      expect(probe.problems, hasLength(1));
    });

    test('문제가 있던 줄만 다시 확인할 수 있다', () {
      final probe = StringProbe(chord: 'C', expected: cShape);
      pluck(probe, 1.0, notes({}));
      pluck(probe, 2.0, notes({}));
      for (final (i, midi) in [52, 55, 60, 64].indexed) {
        pluck(probe, 3.0 + i, notes({midi: 0.9}));
      }
      expect(probe.done, isTrue);
      expect(probe.problems.single.string, 5);

      probe.retry(5);
      expect(probe.current, 5);
      pluck(probe, 9.0, notes({48: 0.9}));
      expect(probe.done, isTrue);
      expect(probe.problems, isEmpty);
    });

    /// 줄 하나를 튕긴 소리 (배음 6개, 서서히 작아져요). [dead]면 음 없이 툭 치는 소리만.
    void addPluck(
      Float32List out,
      int midi, {
      required double at,
      bool dead = false,
    }) {
      final start = (at * sampleRate).round();
      final random = math.Random(midi);
      final hz = 440 * math.pow(2, (midi - 69) / 12).toDouble();
      for (var i = start; i < out.length && i < start + sampleRate; i++) {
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

    /// [signal]을 마이크로 들려주면서 C 코드를 한 줄씩 확인해요.
    Future<StringProbe> probeWith(Float32List signal) async {
      final audio = FakeAudio()..signal = signal;
      final c = PracticeController(audio: audio, steps: stepsOf('[C]'));
      expect(await c.startProbe(), MicStatus.ok);
      final probe = c.probe!;
      final seconds = signal.length / sampleRate;
      for (var t = 0.0; t < seconds; t += 0.015) {
        audio.now = t;
        c.listenNow();
      }
      c.endProbe();
      return probe;
    }

    test('소리로: 다섯 줄을 차례로 잘 튕기면 모두 "잘 울려요" (학습 모델, 합성음)', () async {
      final signal = Float32List((sampleRate * 9).round());
      for (final (i, midi) in [48, 52, 55, 60, 64].indexed) {
        addPluck(signal, midi, at: 1.0 + i * 1.5);
      }
      final probe = await probeWith(signal);
      expect(probe.done, isTrue);
      expect(probe.problems, isEmpty);
    });

    test('소리로: 100분의 1 크기로 들어와도 확인한다 (맨 처음 튕긴 소리는 놓쳐서 한 번 더)', () async {
      final signal = Float32List((sampleRate * 11).round());
      // 마이크가 소리를 작게 받는 기기. 처음에는 얼마나 키워야 할지 몰라서, 첫 줄을 처음
      // 튕긴 소리는 못 들어요. 한 번 더 튕기면 그때부터는 다 들어요.
      addPluck(signal, 48, at: 1.0);
      for (final (i, midi) in [48, 52, 55, 60, 64].indexed) {
        addPluck(signal, midi, at: 2.5 + i * 1.5);
      }
      final random = math.Random(5);
      for (var i = 0; i < signal.length; i++) {
        signal[i] = signal[i] * 0.01 + 0.00003 * (random.nextDouble() * 2 - 1);
      }
      final probe = await probeWith(signal);
      expect(probe.done, isTrue);
      expect(probe.problems, isEmpty);
    });

    test('소리로: 막힌 줄과 한 프렛 높게 누른 줄을 짚어 준다 (학습 모델, 합성음)', () async {
      final signal = Float32List((sampleRate * 11).round());
      addPluck(signal, 48, at: 1.0);
      addPluck(signal, 52, at: 2.5, dead: true); // 4번 줄: 툭 소리만
      addPluck(signal, 52, at: 4.0, dead: true); // 한 번 더 쳐도 같아요
      addPluck(signal, 56, at: 5.5); // 3번 줄: G3 대신 G#3
      addPluck(signal, 60, at: 7.0);
      addPluck(signal, 64, at: 8.5);
      final probe = await probeWith(signal);
      expect(probe.done, isTrue);
      expect(probe.readings[5]!.state, ProbeState.ok);
      expect(probe.readings[4]!.state, ProbeState.muted);
      expect(probe.readings[3]!.state, ProbeState.wrongPitch);
      expect(probe.readings[3]!.offset, 1);
      expect(probe.readings[2]!.state, ProbeState.ok);
      expect(probe.readings[1]!.state, ProbeState.ok);
    });

    test('연습 화면에서 시작하면 지금 칸의 코드를 확인하고, 끝내면 마이크를 돌려놓는다', () async {
      final audio = FakeAudio();
      final c = PracticeController(audio: audio, steps: stepsOf('[N.C.] [C]'));
      expect(await c.startProbe(), MicStatus.unsupported); // 쉬는 칸
      expect(c.probe, isNull);

      expect(await c.startProbe(1), MicStatus.ok);
      expect(c.probe!.chord, 'C');
      expect(c.micOn, isTrue);
      c.endProbe();
      expect(c.probe, isNull);
      expect(c.micOn, isFalse); // 확인하려고 켠 마이크는 다시 꺼요
    });

    test('연습을 시작하면 확인은 끝난다', () async {
      final audio = FakeAudio();
      final c = PracticeController(audio: audio, steps: stepsOf('[C] [G]'));
      await c.startProbe();
      c.start();
      expect(c.probe, isNull);
      expect(c.running, isTrue);
      c.stop();
    });
  });

  group('마이크를 쓸 수 없을 때', () {
    for (final status in [
      MicStatus.denied,
      MicStatus.unsupported,
      MicStatus.error,
    ]) {
      test('${status.name}: 알려 주고, 메트로놈과 구간 반복은 그대로 된다', () async {
        final audio = NoMicAudio(status);
        final c = PracticeController(
          audio: audio,
          steps: stepsOf('[C] [G] [Am] [F]'),
          bpm: 120,
          beatsPerChord: 2,
        );
        expect(await c.setMic(true), status);
        expect(c.micOn, isFalse);
        expect(micProblemText(status), isNotNull);
        expect(await c.startProbe(), status);
        expect(c.probe, isNull);

        c.setLoop(2, 3);
        c.start();
        for (var b = 0; b <= 4; b++) {
          audio.onBeat!(b, b * 0.5);
        }
        expect(c.step, 2);
        audio.onBeat!(6, 3.0);
        expect(c.step, 3);
        audio.onBeat!(8, 4.0); // 구간 끝: 예비박
        expect(c.countIn, greaterThan(0));
        for (var b = 9; b <= 12; b++) {
          audio.onBeat!(b, b * 0.5);
        }
        expect(c.step, 2);
        expect(c.running, isTrue);
        c.stop();
        // 판정이 없으니 결과도 기록도 없어요.
        expect(c.summary, isNull);
        expect(c.passes, isEmpty);
      });
    }
  });

  group('화면에서 (작은 휴대폰)', () {
    const song = Song(
      id: 't',
      title: '시험곡',
      artist: '시험',
      originalKey: 'C',
      sheet: '[C]하나 [G]둘 [Am]셋 [F]넷',
    );

    Future<void> open(WidgetTester tester, FakeAudio audio) async {
      SharedPreferences.setMockInitialValues({});
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      await tester.pumpWidget(
        MaterialApp(
          home: SongDetailScreen(song: song, practiceAudio: audio),
        ),
      );
      await tester.tap(find.byTooltip('연습 모드'));
      await tester.pumpAndSettle();
    }

    Future<void> openProbe(WidgetTester tester) async {
      await tester.tap(find.byTooltip('연습 설정'));
      await tester.pumpAndSettle();
      final button = find.text('C 코드 한 줄씩 확인');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets('한 줄씩 확인: 지금 코드의 줄을 차례로 묻고, 닫으면 마이크를 끈다', (tester) async {
      await open(tester, FakeAudio());
      await openProbe(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('C 한 줄씩 확인'), findsOneWidget);
      expect(find.text('코드를 잡은 채로 5번 줄만 튕겨 주세요.'), findsOneWidget);
      expect(find.text('튕겨 주세요'), findsOneWidget);
      // C 코드는 6번 줄을 치지 않아요.
      expect(find.text('6번 줄'), findsNothing);
      expect(find.text('1번 줄'), findsOneWidget);

      await tester.tap(find.text('닫기'));
      await tester.pumpAndSettle();
      expect(find.text('C 한 줄씩 확인'), findsNothing);
      expect(find.byTooltip('소리 판정 켜기'), findsOneWidget);
    });

    testWidgets('마이크를 허락받지 못하면 까닭을 알려 주고, 연습은 그대로 할 수 있다', (tester) async {
      await open(tester, NoMicAudio(MicStatus.denied));
      await openProbe(tester);
      expect(find.text('C 한 줄씩 확인'), findsNothing);
      expect(find.textContaining('마이크를 쓸 수 없어요'), findsOneWidget);

      ScaffoldMessenger.of(tester.element(find.byType(SongDetailScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('소리 판정 켜기'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('마이크 없이도 메트로놈과 구간 반복은 쓸 수 있어요'),
        findsOneWidget,
      );

      // 메트로놈은 그대로 시작돼요.
      await tester.tap(find.byIcon(Icons.play_arrow));
      await tester.pump();
      expect(find.textContaining('준비…'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.stop));
      await tester.pumpAndSettle();
    });
  });
}
