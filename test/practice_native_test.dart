import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/audio/click_track.dart';
import 'package:korean_chord_app/practice/audio/metronome_engine.dart';
import 'package:korean_chord_app/practice/audio/mic_buffer.dart';
import 'package:korean_chord_app/transcribe/audio_file_native.dart';

/// 휴대폰 앱용 소리 부분 (메트로놈 소리 만들기, 마이크 소리 모으기, 음원 파일 풀기).
/// 기기의 스피커·마이크 없이 계산만 확인해요.
void main() {
  group('메트로놈 소리 만들기', () {
    test('박이 정확한 샘플 위치에 오고, 조각을 어떻게 나눠도 같다', () {
      List<(int, int)> beatsWith(int chunk) {
        final track = ClickTrack()
          ..bpm = 120
          ..reset(leadSeconds: 0.1);
        final beats = <(int, int)>[];
        while (track.frames < 44100 * 3) {
          track.next(chunk, beats);
        }
        return beats;
      }

      final beats = beatsWith(2205);
      expect(beats.take(4).toList(), [
        (0, 4410),
        (1, 4410 + 22050),
        (2, 4410 + 44100),
        (3, 4410 + 66150),
      ]);
      expect(beatsWith(777), beats);
    });

    test('박 자리에서 소리가 시작하고, 첫 박이 더 크다', () {
      final track = ClickTrack()
        ..bpm = 60
        ..beatsPerBar = 2
        ..reset(leadSeconds: 0.1);
      final beats = <(int, int)>[];
      final out = track.next(44100 * 3, beats);
      int peak(int from) {
        var best = 0;
        for (var i = from; i < from + 2000; i++) {
          best = math.max(best, out[i].abs());
        }
        return best;
      }

      expect(out.sublist(0, 4410).every((v) => v == 0), isTrue);
      expect(peak(4410), greaterThan(peak(4410 + 44100)));
      expect(peak(4410 + 44100), greaterThan(5000));
      // 박 사이(0.5초 뒤)는 조용해요.
      expect(peak(4410 + 22050), 0);
    });

    test('소리를 끄면 박은 세고 소리는 없다', () {
      final track = ClickTrack()
        ..sound = false
        ..reset();
      final beats = <(int, int)>[];
      final out = track.next(44100 * 2, beats);
      expect(beats.length, greaterThan(2));
      expect(out.every((v) => v == 0), isTrue);
    });

    test('빠르기를 바꾸면 다음 박 간격부터 반영된다', () {
      final track = ClickTrack()
        ..bpm = 60
        ..reset(leadSeconds: 0);
      final beats = <(int, int)>[];
      track.next(44100 + 100, beats); // 0번, 1번 박
      track.bpm = 120;
      track.next(44100 * 2, beats);
      final at = [for (final b in beats) b.$2];
      expect(at[1] - at[0], 44100);
      expect(at[2] - at[1], 44100); // 1번 박을 만들 때 이미 정해진 간격
      expect(at[3] - at[2], 22050);
    });
  });

  group('마이크 소리 모으기', () {
    Uint8List pcm(List<int> values) {
      final data = ByteData(values.length * 2);
      for (var i = 0; i < values.length; i++) {
        data.setInt16(i * 2, values[i], Endian.little);
      }
      return data.buffer.asUint8List();
    }

    test('가장 최근 소리가 맨 뒤에 오고, 홀수 바이트로 끊겨도 이어진다', () {
      final mic = MicBuffer(size: 4, sampleRate: 100);
      expect(mic.read(), isNull);
      final bytes = pcm([16384, -16384, 8192, -8192, 32767, -32768]);
      mic.add(bytes.sublist(0, 3), 1.0);
      mic.add(bytes.sublist(3, 8), 1.0);
      mic.add(bytes.sublist(8), 1.0);
      final frame = mic.read()!;
      expect(mic.count, 6);
      expect(frame.samples[0], closeTo(0.25, 1e-6));
      expect(frame.samples[1], closeTo(-0.25, 1e-6));
      expect(frame.samples[2], closeTo(32767 / 32768, 1e-6));
      expect(frame.samples[3], -1.0);
      expect(frame.sampleRate, 100);
    });

    test('덜 찼을 때는 앞쪽이 조용하다', () {
      final mic = MicBuffer(size: 4, sampleRate: 100);
      mic.add(pcm([16384]), 0.5);
      expect(mic.read()!.samples, [0, 0, 0, 0.5]);
    });

    test('조각이 들쭉날쭉 늦게 도착해도 시각이 흔들리지 않는다', () {
      const rate = 1000;
      final mic = MicBuffer(size: 64, sampleRate: rate);
      final random = math.Random(1);
      final chunk = pcm(List.filled(20, 0)); // 20ms 조각
      var worst = 0.0;
      for (var i = 1; i <= 400; i++) {
        final ideal = 5.0 + i * 0.02; // 조각의 마지막 샘플이 들어온 시각
        // 열 번에 한 번은 지연 없이, 나머지는 최대 30ms 늦게 도착해요.
        final late = i % 10 == 0 ? 0.0 : random.nextDouble() * 0.03;
        mic.add(chunk, ideal + late);
        if (i > 20) {
          worst = math.max(worst, (mic.read()!.endTime - ideal).abs());
        }
      }
      expect(worst, lessThan(0.002));
    });
  });

  group('메트로놈 엔진', () {
    testWidgets('소리 낼 곳이 없으면 소리 없이 박만 센다', (tester) async {
      var t = 100.0;
      final engine = MetronomeEngine(now: () => t);
      final beats = <(int, double)>[];
      engine.start(
        bpm: 120,
        beatsPerBar: 4,
        sound: true,
        onBeat: (i, time) => beats.add((i, time)),
      );
      for (var i = 0; i < 230; i++) {
        t += 0.01;
        await tester.pump(const Duration(milliseconds: 10));
      }
      engine.stop();
      expect([for (final b in beats) b.$1], [0, 1, 2, 3, 4]);
      expect(beats[0].$2, closeTo(100.15, 1e-3));
      for (var i = 1; i < beats.length; i++) {
        expect(beats[i].$2 - beats[i - 1].$2, closeTo(0.5, 1e-3));
      }
      expect(engine.playing, isFalse);
    });

    testWidgets('소리를 내보내고, 실제로 나가는 시각에 맞춰 박을 알린다', (tester) async {
      var t = 0.0;
      final output = _FakeOutput(() => t, startDelay: 0.08);
      final engine = MetronomeEngine(now: () => t, output: output);
      final beats = <(int, double)>[];
      engine.start(
        bpm: 120,
        beatsPerBar: 4,
        sound: true,
        onBeat: (i, time) => beats.add((i, time)),
      );
      for (var i = 0; i < 300; i++) {
        t += 0.01;
        output.tick();
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(engine.playing, isTrue);
      expect(output.underruns, 0);
      expect(beats.length, greaterThanOrEqualTo(5));
      // 스피커가 0.08초 늦게 소리를 내기 시작했으니 박도 그만큼 뒤예요.
      // (알림이 10ms 단위로 오는 만큼의 오차는 있어요.)
      final start = output.startedAt!;
      for (final (i, time) in beats.skip(1)) {
        expect(time, closeTo(start + 0.15 + i * 0.5, 0.012));
      }
      for (var i = 2; i < beats.length; i++) {
        expect(beats[i].$2 - beats[i - 1].$2, closeTo(0.5, 0.012));
      }
      // 실제로 박 자리에 소리가 들어 있어요.
      final at = (0.15 * 44100).round();
      expect(output.all.sublist(at, at + 500).any((v) => v.abs() > 5000), isTrue);
      expect(output.all.sublist(0, at).every((v) => v == 0), isTrue);

      engine.stop();
      await tester.pump();
      expect(output.closed, isTrue);
      final count = beats.length;
      t += 2;
      await tester.pump(const Duration(seconds: 2));
      expect(beats.length, count);
    });

    testWidgets('소리가 끊기면 박만 이어서 센다', (tester) async {
      var t = 0.0;
      final output = _FakeOutput(() => t);
      final engine = MetronomeEngine(now: () => t, output: output);
      final beats = <int>[];
      engine.start(
        bpm: 120,
        beatsPerBar: 4,
        sound: true,
        onBeat: (i, _) => beats.add(i),
      );
      Future<void> run(double seconds) async {
        for (var i = 0; i < seconds * 100; i++) {
          t += 0.01;
          output.tick();
          await tester.pump(const Duration(milliseconds: 10));
        }
      }

      await run(1);
      expect(engine.playing, isTrue);
      output.dead = true; // 스피커가 더는 소식을 주지 않아요
      await run(4);
      expect(engine.playing, isFalse);
      expect(beats.last, greaterThanOrEqualTo(6));
      expect(beats, [for (var i = 0; i < beats.length; i++) i]);
      engine.stop();
    });

    testWidgets('소리 준비에 실패해도 박은 센다', (tester) async {
      var t = 0.0;
      final engine = MetronomeEngine(
        now: () => t,
        output: _FakeOutput(() => t, failOpen: true),
      );
      final beats = <int>[];
      engine.start(
        bpm: 120,
        beatsPerBar: 4,
        sound: true,
        onBeat: (i, _) => beats.add(i),
      );
      for (var i = 0; i < 120; i++) {
        t += 0.01;
        await tester.pump(const Duration(milliseconds: 10));
      }
      engine.stop();
      expect(beats, [0, 1, 2]);
    });
  });

  group('음원 파일 풀기', () {
    test('확장자나 파일 종류로 형식을 알아낸다', () {
      expect(audioFormatHint('노래.MP3', null), 'mp3');
      expect(audioFormatHint('rec.m4a', 'audio/mp4'), 'm4a');
      expect(audioFormatHint('audio:1234', 'audio/mpeg'), 'mp3');
      expect(audioFormatHint('audio:1234', 'audio/x-wav'), 'wav');
      expect(audioFormatHint('무제', null), 'm4a');
    });

    test('16비트 소리를 -1~1 값으로 바꾸고, 너무 길면 앞부분만 쓴다', () {
      final data = ByteData(8)
        ..setInt16(0, 16384, Endian.little)
        ..setInt16(2, -32768, Endian.little)
        ..setInt16(4, 0, Endian.little)
        ..setInt16(6, 8192, Endian.little);
      final bytes = data.buffer.asUint8List();
      expect(pcm16ToSamples(bytes), [0.5, -1.0, 0.0, 0.25]);
      expect(pcm16ToSamples(bytes, maxSamples: 2), [0.5, -1.0]);
    });
  });
}

/// 시험용 스피커: 넣어 준 소리를 [startDelay] 뒤부터 실제 속도로 "재생"하고,
/// 남은 양이 0.15초 아래로 내려가면 더 달라고 알려요.
class _FakeOutput implements ClickOutput {
  _FakeOutput(this.now, {this.startDelay = 0, this.failOpen = false});

  final double Function() now;
  final double startDelay;
  final bool failOpen;

  static const rate = 44100;
  void Function(int remaining)? _onNeed;
  final List<int> all = [];
  double? startedAt;
  bool asked = false;
  bool dead = false;
  bool closed = false;
  int underruns = 0;

  @override
  Future<void> open(void Function(int remaining) onNeed) async {
    if (failOpen) throw StateError('소리를 낼 수 없어요');
    _onNeed = onNeed;
  }

  @override
  Future<void> feed(Int16List samples) async {
    if (all.isEmpty) startedAt = now() + startDelay;
    all.addAll(samples);
    asked = false;
  }

  @override
  Future<void> close() async {
    closed = true;
    _onNeed = null;
  }

  /// 시간이 흐를 때마다 불러요.
  void tick() {
    final start = startedAt;
    if (dead || start == null || now() < start) return;
    final played = ((now() - start) * rate).round();
    final remaining = all.length - played;
    if (remaining <= 0) underruns++;
    if (remaining <= rate * 0.15 && !asked) {
      asked = true;
      _onNeed?.call(math.max(0, remaining));
    }
  }
}
