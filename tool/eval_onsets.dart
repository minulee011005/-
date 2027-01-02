// "친 순간 찾기"와 박자 판정을, 친 순간과 박의 시각이 적혀 있는 실제 기타 녹음으로 재요.
//
//     dart run tool/eval_onsets.dart 목록.csv
//
// 목록.csv 의 한 줄 (ml/onset_manifest.py 가 GuitarSet 으로 만들어요):
//     묶음;소리 파일;빠르기;박 시각들;친 순간들;친 순간마다 같이 시작한 음의 수;코드가 바뀌는 시각들
//
// 재는 것:
//   1. 친 순간 찾기 (OnsetDetector): 실제로 친 것을 얼마나 찾는지, 안 친 것을 쳤다고 하는지,
//      찾은 시각이 실제와 얼마나 어긋나는지.
//   2. 박자 판정 (TimingJudge): 실제 친 시각으로 판정한 것과, 앱이 찾은 시각으로 판정한 것.
//      앱은 찾는 데 걸리는 지연을 "박자 맞추기"로 재서 빼니까, 여기서는 전체 가운데값을 빼요.
//
// 녹음한 사람들은 전문 연주자이고 메트로놈에 맞춰 쳤어요. 그래도 "실제 친 시각으로 한 판정"이
// 정박이 아닌 경우가 있어요: 16분음표, 스윙, 일부러 밀고 당긴 것. 그건 앱의 8분음표 눈금이
// 못 담는 부분이에요.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:korean_chord_app/practice/dsp/note_spectrum.dart';
import 'package:korean_chord_app/practice/dsp/onset_detector.dart';
import 'package:korean_chord_app/practice/timing_judge.dart';

import 'eval_recordings.dart' show readAudio, tick;

/// 찾은 시각이 실제 친 순간에서 이만큼 안에 있으면 "찾았다"고 봐요 (지연을 뺀 뒤).
const matchWindow = 0.07;

class Recording {
  Recording(
    this.group,
    this.path,
    this.bpm,
    this.beats,
    this.strums,
    this.size,
    this.changes,
  );
  final String group, path;
  final double bpm;

  /// 박 시각, 실제 친 순간, 코드가 바뀌는 시각.
  final List<double> beats, strums, changes;
  final List<int> size;
}

/// 녹음 하나에서 앱이 찾은 "친 순간"들.
List<double> detect(Float32List samples, double rate, {double? ratio}) {
  const n = NoteSpectrum.windowSize;
  final detector = ratio == null
      ? OnsetDetector(rate)
      : OnsetDetector(rate, ratio: ratio);
  final hits = <double>[];
  final length = samples.length / rate;
  final w = Float32List(n);
  for (var t = 0.0; t <= length; t += tick) {
    final end = (t * rate).round();
    for (var i = 0; i < n; i++) {
      final src = end - n + i;
      w[i] = src >= 0 && src < samples.length ? samples[src] : 0;
    }
    hits.addAll(detector.process(w, t));
  }
  return hits;
}

/// 실제 친 순간마다 짝이 된 찾은 시각 (없으면 null). 가까운 것부터 하나씩만 짝지어요.
List<double?> match(List<double> truth, List<double> found, double delay) {
  final pairs = <(double, int, int)>[];
  for (var i = 0; i < truth.length; i++) {
    for (var j = 0; j < found.length; j++) {
      final d = (found[j] - delay - truth[i]).abs();
      if (d <= matchWindow) pairs.add((d, i, j));
    }
  }
  pairs.sort((a, b) => a.$1.compareTo(b.$1));
  final out = List<double?>.filled(truth.length, null);
  final used = <int>{};
  for (final (_, i, j) in pairs) {
    if (out[i] != null || used.contains(j)) continue;
    out[i] = found[j];
    used.add(j);
  }
  return out;
}

TimingJudgement judgeAt(double at, Recording r, int subdivision) {
  var last = r.beats.first;
  for (final b in r.beats) {
    if (b <= at) last = b;
  }
  return TimingJudge.judge(
    onset: at,
    lastBeat: last,
    interval: 60 / r.bpm,
    subdivision: subdivision,
  );
}

double median(List<double> v) {
  if (v.isEmpty) return 0;
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

String pct(num n, num of) => of == 0 ? '-' : (n / of).toStringAsFixed(3);

class Tally {
  var strums = 0, found = 0, hits = 0, matchedHits = 0;
  var single = 0, singleFound = 0, full = 0, fullFound = 0;
  final errors = <double>[];
  final truthVerdicts = <TimingVerdict, int>{};
  final appVerdicts = <TimingVerdict, int>{};
  var pairs = 0, sameVerdict = 0, truthOnTime = 0, appSaysOffWhenOnTime = 0;
}

void main(List<String> args) {
  final paths = args.where((a) => !a.startsWith('--')).toList();
  if (paths.isEmpty) {
    print('쓰는 법: dart run tool/eval_onsets.dart 목록.csv [--grid=2]');
    exit(64);
  }
  final subdivision =
      args
          .where((a) => a.startsWith('--grid='))
          .map((a) => int.tryParse(a.substring(7)))
          .firstOrNull ??
      2;
  // --ratio=2.2 : 친 순간 찾기의 민감도를 바꿔서 재 볼 때 (앱의 값은 OnsetDetector 에 있어요).
  final ratio = args
      .where((a) => a.startsWith('--ratio='))
      .map((a) => double.tryParse(a.substring(8)))
      .firstOrNull;
  List<double> numbers(String s) => [
    for (final v in s.split(' '))
      if (v.isNotEmpty) double.parse(v),
  ];
  final recordings = <Recording>[];
  for (final line in File(paths.first).readAsLinesSync()) {
    final p = line.split(';');
    if (p.length < 6) continue;
    recordings.add(
      Recording(p[0], p[1], double.parse(p[2]), numbers(p[3]), numbers(p[4]), [
        for (final v in numbers(p[5])) v.round(),
      ], p.length > 6 ? numbers(p[6]) : const []),
    );
  }

  // 1. 녹음마다 친 순간 찾기
  final temp = Directory.systemTemp.createTempSync('eval_onsets');
  final found = <Recording, List<double>>{};
  try {
    for (final r in recordings) {
      final audio = readAudio(File(r.path), temp);
      if (audio == null) {
        stderr.writeln('소리를 못 읽음: ${r.path}');
        continue;
      }
      found[r] = detect(audio.$1, audio.$2, ratio: ratio);
    }
  } finally {
    temp.deleteSync(recursive: true);
  }

  // 2. 찾는 데 걸리는 지연: 먼저 대충 짝지어서 가운데값을 구하고, 그걸 빼고 다시 짝지어요.
  var delay = 0.0;
  for (var round = 0; round < 3; round++) {
    final errors = <double>[];
    for (final e in found.entries) {
      final m = match(e.key.strums, e.value, delay);
      for (var i = 0; i < m.length; i++) {
        if (m[i] != null) errors.add(m[i]! - e.key.strums[i]);
      }
    }
    delay = median(errors);
  }

  // --dump=파일 : 녹음마다 앱이 찾은 시각을 적어 둬요 (지연은 빼지 않은 값).
  final dumpPath = args
      .where((a) => a.startsWith('--dump='))
      .map((a) => a.substring(7))
      .firstOrNull;
  if (dumpPath != null) {
    File(dumpPath).writeAsStringSync(
      [
        for (final e in found.entries)
          '${e.key.path};${e.value.map((v) => v.toStringAsFixed(4)).join(' ')}',
      ].join('\n'),
    );
  }

  final tallies = <String, Tally>{};
  for (final e in found.entries) {
    final r = e.key;
    final m = match(r.strums, e.value, delay);
    for (final key in ['전체', r.group]) {
      final t = tallies.putIfAbsent(key, Tally.new);
      t.strums += r.strums.length;
      t.hits += e.value.length;
      for (var i = 0; i < m.length; i++) {
        final one = r.size[i] == 1;
        if (one) {
          t.single++;
        } else if (r.size[i] >= 3) {
          t.full++;
        }
        final truth = judgeAt(r.strums[i], r, subdivision).verdict;
        t.truthVerdicts[truth] = (t.truthVerdicts[truth] ?? 0) + 1;
        final at = m[i];
        if (at == null) continue;
        t.found++;
        t.matchedHits++;
        if (one) {
          t.singleFound++;
        } else if (r.size[i] >= 3) {
          t.fullFound++;
        }
        t.errors.add(at - delay - r.strums[i]);
        final app = judgeAt(at - delay, r, subdivision).verdict;
        t.pairs++;
        if (app == truth) t.sameVerdict++;
        if (truth == TimingVerdict.onTime) {
          t.truthOnTime++;
          if (app == TimingVerdict.off) t.appSaysOffWhenOnTime++;
        }
      }
      for (final h in e.value) {
        final v = judgeAt(h - delay, r, subdivision).verdict;
        t.appVerdicts[v] = (t.appVerdicts[v] ?? 0) + 1;
      }
    }
  }

  print('녹음 ${found.length}개. 찾는 데 걸리는 지연(가운데값): ${(delay * 1000).round()}ms');
  print('박자 눈금: 한 박을 $subdivision(으)로 나눔\n');
  print('친 순간 찾기\n');
  print(
    '| 묶음 | 실제 친 횟수 | 찾은 비율 | 한 음만 친 것 | 세 줄 넘게 친 것 '
    '| 찾은 것 가운데 실제로 친 것 | 어긋남 ±30ms 안 | ±50ms 안 |',
  );
  print('| --- | --- | --- | --- | --- | --- | --- | --- |');
  for (final e in tallies.entries) {
    final t = e.value;
    final in30 = t.errors.where((v) => v.abs() <= 0.03).length;
    final in50 = t.errors.where((v) => v.abs() <= 0.05).length;
    print(
      '| ${e.key} | ${t.strums} | ${pct(t.found, t.strums)} '
      '| ${pct(t.singleFound, t.single)} | ${pct(t.fullFound, t.full)} '
      '| ${pct(t.matchedHits, t.hits)} | ${pct(in30, t.errors.length)} '
      '| ${pct(in50, t.errors.length)} |',
    );
  }
  String verdicts(Map<TimingVerdict, int> m) {
    final total = m.values.fold(0, (a, b) => a + b);
    return [for (final v in TimingVerdict.values) pct(m[v] ?? 0, total)]
        .join(' / ');
  }

  print('\n한 번씩 따로 본 박자 판정 (정박 / 조금 빠름 / 조금 느림 / 눈금 사이)\n');
  print(
    '| 묶음 | 실제 친 시각으로 | 앱이 찾은 시각으로 | 두 판정이 같은 비율 '
    '| 실제는 정박인데 앱은 "많이 벗어남" |',
  );
  print('| --- | --- | --- | --- | --- |');
  for (final e in tallies.entries) {
    final t = e.value;
    print(
      '| ${e.key} | ${verdicts(t.truthVerdicts)} | ${verdicts(t.appVerdicts)} '
      '| ${pct(t.sameVerdict, t.pairs)} '
      '| ${pct(t.appSaysOffWhenOnTime, t.truthOnTime)} |',
    );
  }

  // 코드를 바꾼 뒤 첫 박을 놓쳤는지 ("늦게 바꿈"). 앱의 기준 그대로:
  // 바뀌는 박의 1/4박 앞부터 친 것 가운데 첫 번째가, 박에서 1/4박(적어도 0.12초) 넘게 지났으면 늦은 것.
  bool? late(List<double> hits, double change, double interval) {
    // PracticeController.lateStartWindow 와 같은 값 (그 파일은 화면 코드를 끌고 와서 여기서 못 써요).
    final window = interval * 0.25 > 0.12 ? interval * 0.25 : 0.12;
    for (final h in hits) {
      if (h < change - interval * 0.25) continue;
      if (h > change + interval * 2) return null; // 그 코드를 아예 안 친 것
      return h - change > window;
    }
    return null;
  }

  print('\n코드를 바꾼 뒤 첫 타격 ("늦게 바꿈")\n');
  print(
    '| 묶음 | 코드가 바뀐 횟수 | 실제 친 시각으로 "늦음" | 앱이 찾은 시각으로 "늦음" '
    '| 실제는 제때인데 앱은 "늦음" | 앱이 못 잼 |',
  );
  print('| --- | --- | --- | --- | --- | --- |');
  final lateTally = <String, List<int>>{};
  for (final e in found.entries) {
    final r = e.key;
    final interval = 60 / r.bpm;
    final hits = [for (final h in e.value) h - delay];
    for (final change in r.changes) {
      final truth = late(r.strums, change, interval);
      if (truth == null) continue;
      final app = late(hits, change, interval);
      for (final key in ['전체', r.group]) {
        final t = lateTally.putIfAbsent(key, () => List.filled(6, 0));
        t[0]++;
        if (truth) t[1]++;
        if (app == true) t[2]++;
        if (!truth) t[3]++;
        if (!truth && app == true) t[4]++;
        if (app == null) t[5]++;
      }
    }
  }
  for (final e in lateTally.entries) {
    final t = e.value;
    print(
      '| ${e.key} | ${t[0]} | ${pct(t[1], t[0])} | ${pct(t[2], t[0])} '
      '| ${pct(t[4], t[3])} | ${pct(t[5], t[0])} |',
    );
  }

  // 3. 코치가 쓰는 박자 점수: 한 바퀴에 [passHits]번 친 것으로 끊어서, 앱이 매기는 정박 비율.
  //    "예전 방식"은 한 번씩 따로 판정해서 정박 수 / 전체 수.
  //    흐트러진 연주는 실제 녹음이 없어서, 찾은 시각을 일부러 흔들어서 만들어요.
  const passHits = 40;
  const lower = 0.65, raise = 0.8, oldLower = 0.5;
  final random = math.Random(1);
  double gauss() {
    var sum = 0.0;
    for (var i = 0; i < 12; i++) {
      sum += random.nextDouble();
    }
    return sum - 6;
  }

  final kinds = <String, List<double> Function(List<double>)>{
    '그대로 (메트로놈에 맞춰 친 전문 연주자)': (h) => h,
    '전부 80ms 늦게 들림 (기기 지연)': (h) => [for (final t in h) t + 0.08],
    '30ms쯤 흔들림': (h) => [for (final t in h) t + gauss() * 0.03],
    '50ms쯤 흔들림': (h) => [for (final t in h) t + gauss() * 0.05],
    '80ms쯤 흔들림': (h) => [for (final t in h) t + gauss() * 0.08],
    '아무 때나 침': (h) => [
      for (final _ in h) h.first + random.nextDouble() * (h.last - h.first),
    ],
  };
  print('\n빠르기 추천에 쓰는 박자 점수 (한 바퀴에 $passHits번 친 것으로 끊어서)\n');
  print(
    '| 연주 | 바퀴 수 | 지금: 정박 비율 가운데값 | "낮추세요" | "올려도 돼요" '
    '| 예전: 정박 비율 가운데값 | "낮추세요" | "올려도 돼요" |',
  );
  print('| --- | --- | --- | --- | --- | --- | --- | --- |');
  for (final kind in kinds.entries) {
    final now = <double>[], before = <double>[];
    for (final e in found.entries) {
      final hits = kind.value([for (final h in e.value) h - delay])..sort();
      for (var i = 0; i + passHits <= hits.length; i += passHits) {
        final judged = [
          for (final h in hits.sublist(i, i + passHits))
            judgeAt(h, e.key, subdivision),
        ];
        final score = TimingScore.of(judged);
        if (score.counted >= 8) now.add(score.onTime / score.counted);
        before.add(
          judged.where((t) => t.verdict == TimingVerdict.onTime).length /
              judged.length,
        );
      }
    }
    String share(List<double> v, bool Function(double) test) =>
        pct(v.where(test).length, v.length);
    print(
      '| ${kind.key} | ${now.length} | ${median(now).toStringAsFixed(2)} '
      '| ${share(now, (v) => v < lower)} | ${share(now, (v) => v >= raise)} '
      '| ${median(before).toStringAsFixed(2)} '
      '| ${share(before, (v) => v < oldLower)} '
      '| ${share(before, (v) => v >= raise)} |',
    );
  }
}
