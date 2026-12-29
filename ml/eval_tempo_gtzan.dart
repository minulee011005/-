// ignore_for_file: avoid_print
// 음원 → 빠르기 찾기를 실제 음악(GTZAN, 장르 10개 × 100곡, 30초씩)으로 평가해요.
// 노래·드럼·베이스가 섞인 진짜 음원에서 빠르기를 얼마나 맞히는지 보려는 거예요.
// (GuitarSet은 기타만 녹음한 소리라서 이걸 알 수 없어요.)
//
// 데이터 (저장소에는 올리지 않아요):
//   ml/data/gtzan/genres/<장르>/<장르>.00000.wav     https://huggingface.co/datasets/marsyas/gtzan
//   ml/data/gtzan/annotations/tempo/gtzan_<장르>_00000.bpm
//                                                   https://github.com/TempoBeatDownbeat/gtzan_tempo_beat
//
// 쓰는 법 (저장소 맨 위에서):
//   dart run ml/eval_tempo_gtzan.dart              # 전체 1,000곡
//   dart run ml/eval_tempo_gtzan.dart pop rock     # 고른 장르만
import 'dart:io';

import 'package:korean_chord_app/transcribe/song_analyzer.dart';

import 'eval_song_analyzer.dart' show ratioName, readWav;

Future<void> main(List<String> args) async {
  final only = args.toSet();
  final files =
      Directory('ml/data/gtzan/annotations/tempo')
          .listSync()
          .map((f) => f.path)
          .where((p) => p.endsWith('.bpm'))
          .toList()
        ..sort();
  final exact = <String, int>{},
      octave = <String, int>{},
      count = <String, int>{};
  final ratios = <String, List<int>>{};
  var failed = 0;
  final watch = Stopwatch()..start();

  for (final path in files) {
    final parts = path.split('/').last.replaceAll('.bpm', '').split('_');
    final genre = parts[1];
    if (only.isNotEmpty && !only.contains(genre)) continue;
    final tempo = double.parse(File(path).readAsStringSync().trim());
    final wav = File('ml/data/gtzan/genres/$genre/$genre.${parts[2]}.wav');
    if (!wav.existsSync()) continue;
    double? found;
    try {
      final (samples, rate) = readWav(wav.path);
      found = (await SongAnalyzer.analyze(samples, rate))?.bpm;
    } catch (_) {
      // 깨진 파일이 몇 개 있어요.
    }
    for (final key in [genre, '전체']) {
      count[key] = (count[key] ?? 0) + 1;
      if (found == null) continue;
      final ratio = found / tempo;
      if ((ratio - 1).abs() <= 0.04) exact[key] = (exact[key] ?? 0) + 1;
      if ([
        1.0,
        2.0,
        0.5,
        3.0,
        1 / 3,
      ].any((m) => (ratio / m - 1).abs() <= 0.04)) {
        octave[key] = (octave[key] ?? 0) + 1;
      }
    }
    if (found == null) {
      failed++;
    } else {
      ratios.putIfAbsent(ratioName(found / tempo), () => []).add(tempo.round());
    }
  }

  String pct(String key, Map<String, int> hits) =>
      ((hits[key] ?? 0) / count[key]!).toStringAsFixed(3);
  print('장르         곡수  빠르기  2배허용');
  for (final key in count.keys.toList()..sort()) {
    print(
      '${key.padRight(10)} ${'${count[key]}'.padLeft(5)}  ${pct(key, exact)}  ${pct(key, octave)}',
    );
  }
  print('찾은 빠르기 ÷ 정답 빠르기:');
  for (final name in ratios.keys.toList()..sort()) {
    final list = ratios[name]!..sort();
    print('  $name배: ${list.length}곡 (정답 ${list.first}~${list.last} BPM)');
  }
  print(
    '분석 못 한 곡 $failed곡, ${(watch.elapsedMilliseconds / 1000).toStringAsFixed(0)}초 걸림',
  );
}
