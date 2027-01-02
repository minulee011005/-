// 샘플레이트가 낮은 마이크 (블루투스 이어폰 마이크를 쓰면 16000Hz나 24000Hz로 들어오기도 해요).
// 소리 조각은 늘 16384개라서 그런 기기에서는 1초 가까운 길이가 돼요. 그것을 통째로 분석하면
// 코드를 바꾼 뒤에도 한참 동안 앞 코드가 섞여 들려요. 어느 기기에서나 같은 길이(0.37초)만 봐요.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/chord/chord_shapes.dart';
import 'package:korean_chord_app/practice/audio/practice_audio_base.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/dsp/note_spectrum.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'practice_test.dart' show FakeAudio, openMidi, stepsOf;

/// practice_test.dart 의 addStrum 과 같은 소리를 [rate]Hz로 만들어요.
void addStrumAt(
  Float32List out,
  double rate,
  String chord, {
  required double at,
  double gain = 0.3,
  double? until,
}) {
  final frets = ChordShapes.lookup(chord)!.frets;
  final start = (at * rate).round();
  final stop = until == null ? out.length : (until * rate).round();
  final fade = (0.03 * rate).round();
  final end = math.min(out.length, stop + fade);
  for (var s = 0; s < 6; s++) {
    if (frets[s] < 0) continue;
    final hz = 440 * math.pow(2, (openMidi[s] + frets[s] - 69) / 12).toDouble();
    for (var h = 1; h <= 6; h++) {
      if (hz * h > rate * 0.45) continue;
      final w = 2 * math.pi * hz * h / rate;
      for (var i = math.max(0, start); i < end; i++) {
        final t = (i - start) / rate;
        final damp = i < stop ? 1.0 : 1 - (i - stop) / fade;
        final env = damp * math.exp(-2.2 * t) * (1 - math.exp(-t * 900));
        out[i] += gain / h * env * math.sin(w * (i - start) + s);
      }
    }
  }
}

/// 마이크 소리를 [rate]Hz로 내주는 가짜 소리 장치.
class RateAudio extends FakeAudio {
  RateAudio(this.rate);
  final double rate;

  @override
  AudioFrame? read() {
    final all = signal!;
    const n = 16384;
    final end = (now * rate).round();
    final window = Float32List(n);
    for (var i = 0; i < n; i++) {
      final src = end - n + i;
      if (src >= 0 && src < all.length) window[i] = all[src];
    }
    return AudioFrame(window, now, rate);
  }
}

/// 조각의 맨 뒤가 [at]초인 16384개짜리 조각.
Float32List frameAt(Float32List signal, double rate, double at) {
  final end = (at * rate).round();
  return Float32List.sublistView(signal, end - 16384, end);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final rate in [16000.0, 24000.0, 32000.0]) {
    test('${rate.round()}Hz: 같은 소리는 44100Hz에서와 같게 들린다', () {
      NoteSpectrum heard(double rate) {
        final signal = Float32List((rate * 2).round());
        addStrumAt(signal, rate, 'G', at: 0.2);
        return NoteSpectrum.analyze(frameAt(signal, rate, 1.5), rate)!;
      }

      final low = heard(rate), normal = heard(44100);
      for (var i = 0; i < NoteSpectrum.size; i++) {
        expect(low.notes[i], closeTo(normal.notes[i], 0.03), reason: '음 $i');
      }
      expect(low.strength, closeTo(normal.strength, normal.strength * 0.1));
      expect(low.scale, closeTo(normal.scale, normal.scale * 0.15));
    });

    test('${rate.round()}Hz: 코드를 바꾸고 0.4초 뒤에는 새 코드만 들린다', () {
      final signal = Float32List((rate * 3).round());
      addStrumAt(signal, rate, 'C', at: 0.2, until: 1.5);
      addStrumAt(signal, rate, 'G', at: 1.5);
      final heard = NoteSpectrum.analyze(frameAt(signal, rate, 1.95), rate)!;
      // C 코드에만 있는 음 (C3, E3 = 5번 줄 3프렛, 4번 줄 2프렛)은 안 들려요.
      expect(heard.notes[48 - NoteSpectrum.lowMidi], lessThan(0.01));
      expect(heard.notes[52 - NoteSpectrum.lowMidi], lessThan(0.01));
      // G 코드의 가장 낮은 음 (G2)은 들려요.
      expect(heard.notes[43 - NoteSpectrum.lowMidi], greaterThan(0.05));
    });

    test('${rate.round()}Hz: 한 박씩 바뀌는 코드도 맞게 판정한다', () async {
      // 120 BPM, 코드마다 2박(1초).
      const chords = ['C', 'G', 'Am', 'F'];
      final signal = Float32List((rate * 8).round());
      for (var k = 0; k < 4; k++) {
        for (var b = 0; b < 2; b++) {
          addStrumAt(
            signal,
            rate,
            chords[k],
            at: 2.0 + k + b * 0.5,
            until: 2.0 + k + 0.97,
          );
        }
      }
      final audio = RateAudio(rate)..signal = signal;
      final c = PracticeController(
        audio: audio,
        steps: stepsOf('[C] [G] [Am] [F]'),
        bpm: 120,
        beatsPerChord: 2,
      );
      await c.setMic(true);
      c.start();
      var beat = 0;
      for (var t = 0.0; t < 7.5 && c.running; t += 0.015) {
        while (beat * 0.5 <= t) {
          audio.onBeat?.call(beat, beat * 0.5);
          beat++;
        }
        audio.now = t;
        c.listenNow();
      }
      expect([
        for (var i = 0; i < 4; i++) c.results[i]?.chord?.verdict,
      ], List.filled(4, ChordVerdict.good));
      expect(c.summary!.lateStarts, 0);
    });
  }
}
