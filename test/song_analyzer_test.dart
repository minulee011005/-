import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/chord/sheet_editing.dart';
import 'package:korean_chord_app/transcribe/song_analyzer.dart';

import 'practice_test.dart' show addStrum, sampleRate;

/// [bars]의 코드를 한 마디(4박)씩, 박마다 한 번씩 친 소리를 만들어요.
Float32List playBars(
  List<String> bars, {
  required double bpm,
  double lead = 0.4,
  int beatsPerChord = 4,
}) {
  final beat = 60 / bpm;
  final total = lead + bars.length * beatsPerChord * beat + 1.0;
  final out = Float32List((total * sampleRate).round());
  for (var b = 0; b < bars.length; b++) {
    for (var k = 0; k < beatsPerChord; k++) {
      final at = lead + (b * beatsPerChord + k) * beat;
      // 첫 박을 조금 세게, 다음 박 직전에 손을 떼요.
      addStrum(
        out,
        bars[b],
        at: at,
        gain: k == 0 ? 0.1 : 0.07,
        until: at + beat - 0.03,
      );
    }
  }
  return out;
}

/// 박마다 소리가 커지는 정도를 흉내 낸 값. [strong]박마다 한 번은 세게 쳐요.
/// (드럼이 섞이면 이렇게 두 박·네 박마다 센 박이 생겨요.)
Float64List pulses({
  required double bpm,
  required double hopSeconds,
  int strong = 1,
  double weak = 0.3,
  double seconds = 30,
}) {
  final out = Float64List((seconds / hopSeconds).round());
  final beat = 60 / bpm / hopSeconds;
  for (var k = 0; k * beat < out.length - 2; k++) {
    final i = (0.5 / hopSeconds + k * beat).round();
    if (i + 1 >= out.length) break;
    final level = k % strong == 0 ? 1.0 : weak;
    out[i] += level;
    out[i + 1] += level * 0.4;
  }
  return out;
}

void main() {
  group('빠르기 찾기', () {
    const hop = 0.0116;

    test('두 박마다 센 박이 있어도 절반 빠르기로 잡지 않아요', () {
      // 150 BPM인데 두 박마다 세게 → 75 BPM으로 보이기 쉬워요.
      final found = SongAnalyzer.estimateTempo(
        pulses(bpm: 150, hopSeconds: hop, strong: 2, weak: 0.15),
        hop,
      );
      expect(found!.$1, closeTo(150, 4));
    });

    test('너무 빠르게 잡힌 빠르기는 절반으로 접어요', () {
      // 92 BPM인데 박 사이(8분음표)도 같은 세기로 쳐서 184 BPM으로 보여요.
      final found = SongAnalyzer.estimateTempo(
        pulses(bpm: 184, hopSeconds: hop),
        hop,
      );
      expect(found!.$1, closeTo(92, 3));
    });

    test('보통 빠르기는 그대로 둬요', () {
      for (final bpm in [84.0, 100.0, 120.0, 140.0, 150.0]) {
        final found = SongAnalyzer.estimateTempo(
          pulses(bpm: bpm, hopSeconds: hop),
          hop,
        );
        expect(found!.$1, closeTo(bpm, bpm * 0.03), reason: '$bpm BPM');
      }
    });

    test('찾은 빠르기는 항상 접는 범위 안이에요', () {
      for (final bpm in [62.0, 70.0, 78.0, 176.0, 188.0]) {
        final found = SongAnalyzer.estimateTempo(
          pulses(bpm: bpm, hopSeconds: hop),
          hop,
        );
        expect(
          found!.$1,
          inInclusiveRange(
            SongAnalyzer.foldLowBpm * 0.95,
            SongAnalyzer.foldHighBpm * 1.05,
          ),
          reason: '$bpm BPM',
        );
      }
    });
  });

  group('음원에서 코드 뽑기', () {
    test('빠르기와 마디마다의 코드를 찾아요', () async {
      const bars = ['C', 'G', 'Am', 'F', 'C', 'G', 'Am', 'F'];
      final result = await SongAnalyzer.analyze(
        playBars(bars, bpm: 100),
        sampleRate,
      );
      expect(result, isNotNull);
      expect(result!.bpm, closeTo(100, 2));
      expect(result.beatsPerChord, 4);
      expect(result.chords, bars);
      expect(result.toSheet(), '[C] [G] [Am] [F]\n[C] [G] [Am] [F]');
    });

    test('다른 빠르기, 다른 키에서도 찾아요', () async {
      const bars = ['G', 'Em', 'C', 'D', 'G', 'Em', 'C', 'D'];
      final result = await SongAnalyzer.analyze(
        playBars(bars, bpm: 132, lead: 0.25),
        sampleRate,
      );
      expect(result!.bpm, closeTo(132, 3));
      expect(result.chords, bars);
    });

    test('반 마디마다 바뀌는 곡은 코드 하나를 2박으로 적어요', () async {
      const halves = [
        'C', 'G', 'Am', 'F', 'C', 'G', 'Am', 'F', //
        'C', 'G', 'Am', 'F', 'C', 'G', 'Am', 'F',
      ];
      final result = await SongAnalyzer.analyze(
        playBars(halves, bpm: 90, beatsPerChord: 2),
        sampleRate,
      );
      expect(result!.bpm, closeTo(90, 2));
      expect(result.beatsPerChord, 2);
      expect(result.chords, halves);
    });

    test('긴 곡에서도 박이 밀리지 않고 끝까지 마디가 맞아요', () async {
      final bars = <String>[
        for (var i = 0; i < 10; i++) ...['C', 'G', 'Am', 'F'],
      ];
      // 박 간격이 분석 눈금에 딱 떨어지지 않는 빠르기
      final result = await SongAnalyzer.analyze(
        playBars(bars, bpm: 100.7),
        sampleRate,
      );
      expect(result!.bpm, closeTo(100.7, 1));
      expect(result.beatsPerChord, 4);
      expect(result.chords, bars);
    });

    test('플랫 키는 b로 적어요', () async {
      const bars = ['F', 'Bb', 'C', 'F', 'Dm', 'Bb', 'C', 'F'];
      final result = await SongAnalyzer.analyze(
        playBars(bars, bpm: 110),
        sampleRate,
      );
      expect(result!.chords, bars);
    });

    test('너무 짧거나 조용한 소리는 결과가 없어요', () async {
      expect(
        await SongAnalyzer.analyze(Float32List(44100), sampleRate),
        isNull,
      );
      expect(
        await SongAnalyzer.analyze(Float32List(44100 * 10), sampleRate),
        isNull,
      );
    });

    test('뽑은 악보 글은 곡 등록 화면의 줄로 바뀌어요', () async {
      const analysis = SongAnalysis(
        bpm: 100,
        chords: ['C', 'G', 'Am', 'F', 'C'],
        beatsPerChord: 4,
        beatTimes: [],
        beatChords: [],
      );
      final lines = EditLine.parse(analysis.toSheet());
      expect(lines.length, 2);
      expect(EditLine.join(lines), '${analysis.toSheet()}\n');
    });
  });
}
