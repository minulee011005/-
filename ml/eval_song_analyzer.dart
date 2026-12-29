// 음원 → 코드 악보 분석기(lib/transcribe/song_analyzer.dart)를
// GuitarSet의 반주(comp) 녹음으로 평가해요. 앱이 쓰는 Dart 코드를 그대로 돌려요.
//
// 쓰는 법 (저장소 맨 위에서):
//   dart run ml/eval_song_analyzer.dart            # 전체 180곡
//   dart run ml/eval_song_analyzer.dart --player 5 # 학습에 안 쓴 연주자만
//   dart run ml/eval_song_analyzer.dart --model    # 음 인식 모델이 들은 음으로
//   dart run ml/eval_song_analyzer.dart --drums 1  # 드럼 소리를 합성해 섞어서 (1 = 기타와 비슷한 크기)
//
// 재는 것:
//   빠르기   추정 BPM이 정답의 ±4% 안인지 (2배·절반도 맞다고 치는 값도 같이)
//   코드     0.1초마다 정답 코드와 견줘서 근음+장/단이 같은 시간의 비율
//            (정답은 악보에 적힌 코드. 7 → 장, hdim7은 근음만 채점)
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:korean_chord_app/transcribe/guitar_notes.dart';
import 'package:korean_chord_app/transcribe/song_analyzer.dart';

const names = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
const flats = {'Db': 1, 'Eb': 3, 'Gb': 6, 'Ab': 8, 'Bb': 10};

/// 16비트 모노 WAV를 읽어요.
(Float32List, double) readWav(String path) {
  final bytes = File(path).readAsBytesSync();
  final data = ByteData.sublistView(bytes);
  var rate = 44100, channels = 1, bits = 16;
  var offset = 12;
  while (offset + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
    final size = data.getUint32(offset + 4, Endian.little);
    if (id == 'fmt ') {
      channels = data.getUint16(offset + 10, Endian.little);
      rate = data.getUint32(offset + 12, Endian.little);
      bits = data.getUint16(offset + 22, Endian.little);
    } else if (id == 'data') {
      if (bits != 16) throw StateError('16비트 WAV만 읽어요: $path');
      final frames = size ~/ (2 * channels);
      final out = Float32List(frames);
      for (var i = 0; i < frames; i++) {
        var sum = 0;
        for (var c = 0; c < channels; c++) {
          sum += data.getInt16(
            offset + 8 + (i * channels + c) * 2,
            Endian.little,
          );
        }
        out[i] = sum / channels / 32768;
      }
      return (out, rate.toDouble());
    }
    offset += 8 + size + (size & 1);
  }
  throw StateError('WAV 데이터가 없어요: $path');
}

/// 'D#:maj' → (근음, 장/단/기타). 코드 없음은 null.
(int, String)? parseReference(String value) {
  if (!value.contains(':')) return null;
  final parts = value.split(':');
  final root = flats[parts[0]] ?? names.indexOf(parts[0]);
  final quality = switch (parts[1]) {
    'maj' || '7' => 'maj',
    'min' => 'min',
    _ => 'other',
  };
  return (root, quality);
}

/// 'C#m' → (근음, 장/단). 'N.C.'는 null.
(int, String)? parseEstimate(String chord) {
  if (chord == 'N.C.') return null;
  final minor = chord.endsWith('m');
  final name = minor ? chord.substring(0, chord.length - 1) : chord;
  final root = flats[name] ?? names.indexOf(name);
  return (root, minor ? 'min' : 'maj');
}

/// 드럼 소리를 합성해서 [samples]에 섞어요 (노래 음원처럼 만들어 보려는 시험용).
/// 1·3박에 킥, 2·4박에 스네어, 8분음표마다 하이햇. [level] 1이면 기타와 비슷한 크기.
void addDrums(
  Float32List samples,
  double rate,
  List<(double, int)> beats, // (시각, 마디 안에서 몇 번째 박)
  double level,
) {
  var energy = 0.0;
  for (final v in samples) {
    energy += v * v;
  }
  final rms = math.sqrt(energy / samples.length);
  final random = math.Random(7);
  void hit(double at, double seconds, double Function(double t) wave) {
    final start = (at * rate).round();
    final length = (seconds * rate).round();
    for (var i = 0; i < length && start + i < samples.length; i++) {
      if (start + i >= 0) samples[start + i] += wave(i / rate);
    }
  }

  for (var b = 0; b < beats.length; b++) {
    final (time, position) = beats[b];
    final next = b + 1 < beats.length ? beats[b + 1].$1 : time + 0.5;
    if (position.isOdd) {
      // 킥: 120Hz에서 45Hz로 떨어지는 낮은 소리
      var phase = 0.0;
      hit(time, 0.18, (t) {
        phase += 2 * math.pi * (45 + 75 * math.exp(-t * 30)) / rate;
        return 5 * rms * level * math.exp(-t * 22) * math.sin(phase);
      });
    } else {
      // 스네어: 잡음 + 180Hz 통 소리
      hit(
        time,
        0.15,
        (t) =>
            rms *
            level *
            math.exp(-t * 28) *
            (3 * (random.nextDouble() * 2 - 1) +
                2 * math.sin(2 * math.pi * 180 * t)),
      );
    }
    // 하이햇: 높은 잡음 (앞 값과의 차이를 써서 낮은 소리를 빼요)
    for (final at in [time, (time + next) / 2]) {
      var previous = 0.0;
      hit(at, 0.04, (t) {
        final noise = random.nextDouble() * 2 - 1;
        final high = noise - previous;
        previous = noise;
        return 1.2 * rms * level * math.exp(-t * 90) * high;
      });
    }
  }
}

/// 빠르기 비율을 흔한 배수 이름으로 (±4% 안이면 그 배수, 아니면 '기타').
String ratioName(double ratio) {
  const known = {
    '0.33': 1 / 3,
    '0.50': 0.5,
    '0.67': 2 / 3,
    '0.75': 0.75,
    '1.00': 1.0,
    '1.33': 4 / 3,
    '1.50': 1.5,
    '2.00': 2.0,
    '3.00': 3.0,
  };
  for (final e in known.entries) {
    if ((ratio / e.value - 1).abs() <= 0.04) return e.key;
  }
  return '기타';
}

class Score {
  var files = 0, tempoExact = 0, tempoOctave = 0, failed = 0;
  var majminTime = 0.0, majminRight = 0.0; // 박마다의 코드
  var rootTime = 0.0, rootRight = 0.0;
  var sheetTime = 0.0, sheetRight = 0.0; // 악보에 적힌 코드

  String line(String label) {
    String pct(num a, num b) => b == 0 ? '   - ' : (a / b).toStringAsFixed(3);
    return '${label.padRight(14)} ${files.toString().padLeft(4)}  '
        '${pct(tempoExact, files)}  ${pct(tempoOctave, files)}  '
        '${pct(rootRight, rootTime)}  ${pct(majminRight, majminTime)}  '
        '${pct(sheetRight, sheetTime)}';
  }
}

Future<void> main(List<String> args) async {
  String? player;
  var useModel = false;
  var drums = 0.0; // 섞을 드럼 크기 (0이면 안 섞어요)
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--player') player = args[i + 1].padLeft(2, '0');
    if (args[i] == '--model') useModel = true;
    if (args[i] == '--drums') drums = double.parse(args[i + 1]);
  }
  final files =
      Directory('ml/data/annotation')
          .listSync()
          .map((f) => f.path)
          .where((p) => p.endsWith('_comp.jams'))
          .where((p) => player == null || p.split('/').last.startsWith(player))
          .toList()
        ..sort();

  final total = Score();
  final byStyle = <String, Score>{};
  // 찾은 빠르기 ÷ 정답 빠르기 → (곡 수, 정답 빠르기들). 어떻게 틀리는지 보려는 거예요.
  final ratios = <String, List<int>>{};
  final watch = Stopwatch()..start();
  var audioSeconds = 0.0;

  for (final path in files) {
    final name = path.split('/').last.replaceAll('.jams', '');
    final style = RegExp(r'_([A-Za-z]+)\d').firstMatch(name)!.group(1)!;
    final jams = jsonDecode(File(path).readAsStringSync()) as Map;
    final annotations = (jams['annotations'] as List).cast<Map>();
    final tempo =
        ((annotations.firstWhere((a) => a['namespace'] == 'tempo')['data']
                        as List)
                    .first
                as Map)['value']
            as num;
    final reference = [
      for (final o
          in (annotations.firstWhere((a) => a['namespace'] == 'chord')['data']
                  as List)
              .cast<Map>())
        (
          (o['time'] as num).toDouble(),
          (o['time'] as num).toDouble() + (o['duration'] as num),
          parseReference(o['value'] as String),
        ),
    ];

    final (samples, rate) = readWav('ml/data/audio/${name}_mic.wav');
    audioSeconds += samples.length / rate;
    if (drums > 0) {
      final beats = [
        for (final o
            in (annotations.firstWhere(
                      (a) => a['namespace'] == 'beat_position',
                    )['data']
                    as List)
                .cast<Map>())
          (
            (o['time'] as num).toDouble(),
            ((o['value'] as Map)['position'] as num).toInt(),
          ),
      ];
      addDrums(samples, rate, beats, drums);
    }
    final result = await SongAnalyzer.analyze(
      samples,
      rate,
      noteLevels: useModel ? guitarNoteLevels : null,
    );

    for (final score in [total, byStyle.putIfAbsent(style, Score.new)]) {
      score.files++;
      if (result == null) {
        score.failed++;
        continue;
      }
      final ratio = result.bpm / tempo;
      if (identical(score, total)) {
        ratios.putIfAbsent(ratioName(ratio), () => []).add(tempo.round());
      }
      if ((ratio - 1).abs() <= 0.04) score.tempoExact++;
      if ([
        1.0,
        2.0,
        0.5,
        3.0,
        1 / 3,
      ].any((m) => (ratio / m - 1).abs() <= 0.04)) {
        score.tempoOctave++;
      }
    }
    if (result == null) continue;

    // t초에 울리는 박의 번호 (없으면 -1)
    int beatAt(double t) {
      final times = result.beatTimes;
      if (times.isEmpty || t < times.first) return -1;
      var low = 0, high = times.length - 1;
      while (low < high) {
        final mid = (low + high + 1) ~/ 2;
        if (times[mid] <= t) {
          low = mid;
        } else {
          high = mid - 1;
        }
      }
      // 마지막 박은 한 박 길이만큼만 쳐요.
      if (low == times.length - 1 && t > times.last + 60 / result.bpm) {
        return -1;
      }
      return low;
    }

    (int, String)? beatChordAt(double t) {
      final b = beatAt(t);
      return b < 0 ? null : parseEstimate(result.beatChords[b]);
    }

    (int, String)? sheetChordAt(double t) {
      final b = beatAt(t);
      if (b < result.startBeat) return null;
      final i = (b - result.startBeat) ~/ result.beatsPerChord;
      return i >= result.chords.length ? null : parseEstimate(result.chords[i]);
    }

    for (final (from, to, chord) in reference) {
      if (chord == null) continue;
      for (var t = from + 0.05; t < to; t += 0.1) {
        final beat = beatChordAt(t), sheet = sheetChordAt(t);
        for (final score in [total, byStyle[style]!]) {
          score.rootTime++;
          if (beat?.$1 == chord.$1) score.rootRight++;
          if (chord.$2 == 'other') continue;
          score.majminTime++;
          score.sheetTime++;
          if (beat == chord) score.majminRight++;
          if (sheet == chord) score.sheetRight++;
        }
      }
    }
  }

  print(
    '${useModel ? '음 인식 모델로 들은 음' : '소리 스펙트럼 그대로'}'
    '${player == null ? '' : ' / 연주자 $player'}'
    '${drums > 0 ? ' / 드럼 섞음 (크기 $drums)' : ''}',
  );
  print('구분             곡수  빠르기  2배허용  근음     장/단    악보');
  for (final style in byStyle.keys.toList()..sort()) {
    print(byStyle[style]!.line(style));
  }
  print(total.line('전체'));
  print('찾은 빠르기 ÷ 정답 빠르기:');
  for (final name in ratios.keys.toList()..sort()) {
    final list = ratios[name]!..sort();
    print('  $name배: ${list.length}곡 (정답 ${list.first}~${list.last} BPM)');
  }
  print(
    '분석 못 한 곡 ${total.failed}곡, '
    '소리 ${audioSeconds.toStringAsFixed(0)}초를 '
    '${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)}초에 분석',
  );
}
