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

void main() {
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
