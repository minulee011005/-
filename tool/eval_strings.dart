// "한 줄씩 확인"과 줄별 진단을, 어느 줄 몇 프렛을 쳤는지 적혀 있는 실제 녹음으로 재요.
//
//     dart run tool/eval_strings.dart 목록.csv
//
// 목록.csv 는 ml/idmt_strings_manifest.py 가 공개 자료 IDMT-SMT-Guitar 로 만들어요
// (전기 기타 7가지 설정. 모델을 학습한 통기타 자료와 다른 기타, 다른 사람이에요).
//     note;기타;소리 파일;시작;끝;음(MIDI);줄;치는 법(PK 보통, MU 팜 뮤트)
//     chord;기타;소리 파일;시작;끝;줄마다의 음 6개(안 치는 줄은 -1);이름
//
// 결과에 나오는 말: "못 들음"은 친 순간 자체를 못 잡은 것 (앱은 아무 반응이 없어요),
// "한 번 더"는 친 순간은 잡았지만 음이 안 들려서 앱이 한 번 더 튕겨 달라고 하는 것.
//
// 재는 것:
//   1. 한 줄씩 확인 (StringProbe): 줄 하나를 튕긴 소리를 앱에 넣었을 때
//        - 그 음을 쳐야 하는 자리였다면 → "맞음"이 나와야 해요
//        - 한두 프렛 옆을 쳐야 하는 자리였다면 → "다른 프렛"과 몇 프렛 차이인지가 나와야 해요
//   2. 코드 (StringCheck): 바레 코드를 친 소리를
//        - 친 그대로의 운지로 판정 → "맞음", 줄마다 "울림"이 나와야 해요
//        - 장조를 쳤는데 단조 자리였다면 (한 줄이 한 프렛 다름) → "맞음"이 아니어야 하고,
//          그 줄이 "다른 프렛"으로 나와야 해요
//
// 손바닥으로 누르고 친 소리(팜 뮤트)는 정답이 따로 없어서 어떻게 나오는지만 보여 줘요.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:typed_data';

import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/chord_tones.dart';
import 'package:korean_chord_app/practice/dsp/note_spectrum.dart';
import 'package:korean_chord_app/practice/dsp/onset_detector.dart';
import 'package:korean_chord_app/practice/model/note_model.dart';
import 'package:korean_chord_app/practice/string_check.dart';
import 'package:korean_chord_app/practice/string_probe.dart';

import 'eval_recordings.dart' show every, maxRing, readAudio, settle, tick;

/// 튕기기 전에 두는 조용한 시간(초). 앱은 줄을 묻고 0.4초 뒤부터 친 소리를 받아요.
const lead = 0.6;

/// 마이크 창 하나에서 앱이 뽑는 것.
class Frame {
  Frame(this.time, this.hits, this.probs, this.levels);
  final double time;
  final List<double> hits;
  final Float64List? probs, levels;
}

/// 소리 [samples]의 [from]~[to]초를, 앞에 조용한 시간을 붙여서 앱이 듣는 대로 흘려 넣어요.
List<Frame> listen(
  Float32List samples,
  double rate,
  double from,
  double to,
  Tuning? tuning,
) {
  const n = NoteSpectrum.windowSize;
  final first = ((from - 0.03) * rate).round();
  final last = (to * rate).round();
  final pad = (lead * rate).round();
  final clip = Float32List(pad + (last - first));
  for (var i = 0; i < last - first; i++) {
    final src = first + i;
    if (src >= 0 && src < samples.length) clip[pad + i] = samples[src];
  }
  final detector = OnsetDetector(rate);
  final listener = NoteListener();
  final frames = <Frame>[];
  final w = Float32List(n);
  for (var t = 0.0; t <= clip.length / rate; t += tick) {
    final end = (t * rate).round();
    for (var i = 0; i < n; i++) {
      final src = end - n + i;
      w[i] = src >= 0 && src < clip.length ? clip[src] : 0;
    }
    final hits = detector.process(w, t);
    // 연습 화면이 하는 그대로 (PracticeController._listen 의 한 줄씩 확인 부분).
    final faint = NoteSpectrum.analyze(w, rate, silenceRms: 0, tuning: tuning);
    final heard = faint != null && faint.strength >= NoteSpectrum.silence
        ? faint
        : null;
    frames.add(
      Frame(
        t,
        hits,
        heard == null ? null : listener.hear(heard.notes, t),
        faint?.levels,
      ),
    );
  }
  return frames;
}

/// 그 소리를 "[expected]를 쳐야 하는 줄"로 물었을 때의 결과. 친 소리를 못 잡았으면 '못 들음'.
String probe(List<Frame> frames, int string, int expected) {
  final wanted = List<int?>.filled(6, null);
  wanted[6 - string] = expected;
  final p = StringProbe(chord: '', expected: wanted);
  var strikes = 0;
  var listening = false;
  for (final f in frames) {
    p.add(f.time, f.hits, f.probs, levels: f.levels);
    if (p.listening && !listening) strikes++;
    listening = p.listening;
    if (p.done) break;
  }
  final r = p.readings[string];
  // 친 소리를 한 번은 잡았는데 음이 안 들렸으면, 앱은 "한 번 더 튕겨 주세요"라고 해요.
  if (r == null) return strikes == 0 ? '못 들음' : '한 번 더';
  return switch (r.state) {
    ProbeState.ok => '맞음',
    ProbeState.wrongPitch => '다른 프렛 ${r.offset > 0 ? '+' : ''}${r.offset}',
    ProbeState.otherString => '다른 줄',
    ProbeState.muted => '음이 안 들림',
  };
}

class Count {
  final map = <String, int>{};
  var total = 0;
  void add(String key) {
    total++;
    map[key] = (map[key] ?? 0) + 1;
  }

  String rate(String key) =>
      total == 0 ? '-' : ((map[key] ?? 0) / total).toStringAsFixed(3);

  /// [key] 말고 나온 것들, 많은 순서로.
  String others(String key) {
    final rest = map.entries.where((e) => e.key != key).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return rest.isEmpty
        ? ''
        : rest.map((e) => '${e.key} ${e.value}').take(4).join(', ');
  }
}

String fretRange(int fret) => fret <= 4
    ? '0~4프렛'
    : fret <= 12
    ? '5~12프렛'
    : '13~20프렛';

void main(List<String> args) {
  final paths = args.where((a) => !a.startsWith('--')).toList();
  if (paths.isEmpty) {
    print('쓰는 법: dart run tool/eval_strings.dart 목록.csv');
    exit(64);
  }
  final rows = [
    for (final line in File(paths.first).readAsLinesSync())
      if (line.split(';').length >= 7) line.split(';'),
  ];
  final temp = Directory.systemTemp.createTempSync('eval_strings');
  final cache = <String, (Float32List, double)?>{};
  (Float32List, double)? audioOf(String path) =>
      cache.putIfAbsent(path, () => readAudio(File(path), temp));

  // 기타마다 조율을 한 번 어림해요 (앱은 연습 화면을 여는 동안 계속 어림해 둬요).
  final tunings = <String, Tuning>{};
  Tuning tuningOf(String group) => tunings.putIfAbsent(group, Tuning.new);
  for (final r in rows) {
    final audio = audioOf(r[2]);
    if (audio == null) continue;
    final (samples, rate) = audio;
    const n = NoteSpectrum.windowSize;
    final w = Float32List(n);
    final start = double.parse(r[3]), end = double.parse(r[4]);
    for (var t = start + 0.4; t <= end; t += 0.3) {
      final at = (t * rate).round();
      for (var i = 0; i < n; i++) {
        final src = at - n + i;
        w[i] = src >= 0 && src < samples.length ? samples[src] : 0;
      }
      NoteSpectrum.analyze(w, rate, tuning: tuningOf(r[1]));
    }
  }

  // 1. 한 줄씩 확인
  const shifts = [0, -1, 1, -2, 2];
  final right = <String, Count>{}; // 묶음 → 맞는 자리로 물었을 때
  final wrong = <int, Count>{}; // 몇 프렛 옆 자리로 물었을 때
  final palm = Count();
  final open = [40, 45, 50, 55, 59, 64];
  try {
    for (final r in rows.where((r) => r[0] == 'note')) {
      final audio = audioOf(r[2]);
      if (audio == null) continue;
      final start = double.parse(r[3]), end = double.parse(r[4]);
      final pitch = int.parse(r[5]), string = int.parse(r[6]);
      final frames = listen(
        audio.$1,
        audio.$2,
        start,
        end < start + 1.2 ? end : start + 1.2,
        tuningOf(r[1]),
      );
      if (r[7] == 'MU') {
        palm.add(probe(frames, string, pitch));
        continue;
      }
      final fret = pitch - open[6 - string];
      for (final shift in shifts) {
        // shift 만큼 옆을 쳐야 하는 자리: 들리는 음은 쳐야 하는 음보다 -shift 만큼 높아요.
        final result = probe(frames, string, pitch + shift);
        if (shift == 0) {
          for (final key in ['전체', r[1], fretRange(fret), '$string번 줄']) {
            right.putIfAbsent(key, Count.new).add(result);
          }
        } else {
          wrong.putIfAbsent(shift, Count.new).add(result);
        }
      }
    }

    print('한 줄씩 확인: 맞는 음을 튕긴 소리 (낱음 ${right['전체']?.total ?? 0}개)\n');
    print('| 묶음 | 낱음 | "맞음" | 그 밖에 나온 것 |');
    print('| --- | --- | --- | --- |');
    final keys = right.keys.toList()
      ..sort((a, b) {
        int rank(String k) => k == '전체'
            ? 0
            : k.endsWith('프렛')
            ? 2
            : k.endsWith('번 줄')
            ? 3
            : 1;
        final d = rank(a) - rank(b);
        return d != 0 ? d : a.compareTo(b);
      });
    for (final k in keys) {
      final c = right[k]!;
      print('| $k | ${c.total} | ${c.rate('맞음')} | ${c.others('맞음')} |');
    }
    print('\n한 줄씩 확인: 옆 프렛을 튕긴 소리\n');
    print('| 쳐야 하는 음보다 | 낱음 | 그대로 짚어냄 | 그 밖에 나온 것 |');
    print('| --- | --- | --- | --- |');
    for (final shift in shifts.skip(1)) {
      final c = wrong[shift];
      if (c == null) continue;
      final want = '다른 프렛 ${-shift > 0 ? '+' : ''}${-shift}';
      print(
        '| ${-shift > 0 ? '${-shift}프렛 높게' : '$shift프렛 낮게'} 침 '
        '| ${c.total} | ${c.rate(want)} | ${c.others(want)} |',
      );
    }
    if (palm.total > 0) {
      print('\n손바닥으로 누르고 친 소리 ${palm.total}개 (정답 없음): ${palm.others('')}');
    }

    // 2. 코드
    final chords = rows.where((r) => r[0] == 'chord').toList();
    var good = 0, total = 0, strings = 0, stringsOk = 0, stringsWeak = 0;
    var swapped = 0, swappedGood = 0, pinned = 0;
    final swapOthers = Count();
    // 같은 기타, 같은 모양(E·A), 같은 프렛의 장조·단조 짝.
    final byName = {for (final r in chords) '${r[1]};${r[6]}': r};
    for (final r in chords) {
      final audio = audioOf(r[2]);
      if (audio == null) continue;
      final (samples, rate) = audio;
      final start = double.parse(r[3]), end = double.parse(r[4]);
      final expected = [
        for (final v in r[5].split(' ')) int.parse(v) < 0 ? null : int.parse(v),
      ];
      const n = NoteSpectrum.windowSize;
      final notes = NoteAccumulator();
      final listener = NoteListener();
      final w = Float32List(n);
      final to = end < start + maxRing ? end : start + maxRing;
      for (var t = start + settle; t <= to; t += every) {
        final at = (t * rate).round();
        for (var i = 0; i < n; i++) {
          final src = at - n + i;
          w[i] = src >= 0 && src < samples.length ? samples[src] : 0;
        }
        final heard = NoteSpectrum.analyze(w, rate, tuning: tuningOf(r[1]));
        if (heard == null) continue;
        notes.add(listener.hear(heard.notes, t));
      }
      if (notes.frames == 0) continue;
      ChordToneSet tonesOf(List<int?> e) {
        final pcs = {for (final m in e) ?m}.map((m) => m % 12).toSet();
        return ChordToneSet(allowed: pcs, required: pcs);
      }

      final j = StringCheck.judge(notes.heard, tonesOf(expected), expected);
      total++;
      if (j.verdict == ChordVerdict.good) good++;
      for (final s in j.strings) {
        strings++;
        if (s.state == StringState.ok) stringsOk++;
        if (s.state == StringState.weak) stringsWeak++;
      }

      // 장조 ↔ 단조: 이름의 Major/Minor 만 바꾼 녹음의 운지를 "쳐야 하는 것"으로.
      final name = r[6];
      final other = name.contains('Major')
          ? name.replaceFirst('Major', 'Minor')
          : name.replaceFirst('Minor', 'Major');
      // 파일 이름 앞의 번호가 모양마다 달라요 (1-E1-Major, 2-E1-Minor, ...).
      final pair = byName.entries
          .where(
            (e) =>
                e.key.startsWith('${r[1]};') &&
                e.key.split(';')[1].substring(2) == other.substring(2),
          )
          .map((e) => e.value)
          .firstOrNull;
      if (pair == null) continue;
      final wanted = [
        for (final v in pair[5].split(' '))
          int.parse(v) < 0 ? null : int.parse(v),
      ];
      final diff = [
        for (var s = 0; s < 6; s++)
          if (wanted[s] != expected[s]) s,
      ];
      if (diff.length != 1) continue;
      final k = StringCheck.judge(notes.heard, tonesOf(wanted), wanted);
      swapped++;
      if (k.verdict == ChordVerdict.good) swappedGood++;
      final string = 6 - diff.single;
      final offset = expected[diff.single]! - wanted[diff.single]!;
      final reading = k.strings.where((s) => s.string == string).firstOrNull;
      if (reading?.state == StringState.wrongPitch &&
          reading?.offset == offset) {
        pinned++;
      } else {
        swapOthers.add(reading?.state.name ?? '없음');
      }
    }
    String pct(int a, int b) => b == 0 ? '-' : (a / b).toStringAsFixed(3);
    print('\n코드 (바레 코드 $total개, 친 그대로의 운지로 판정)\n');
    print('- "맞음": ${pct(good, total)}');
    print(
      '- 줄마다: 또렷이 울림 ${pct(stringsOk, strings)}, 약하게 들림 ${pct(stringsWeak, strings)} '
      '(줄 $strings개)',
    );
    print('\n장조를 쳤는데 단조 자리 (또는 그 반대): 한 줄이 한 프렛 다름 ($swapped개)\n');
    print('- "맞음"이라고 한 비율 (낮을수록 좋음): ${pct(swappedGood, swapped)}');
    print(
      '- 그 줄을 "다른 프렛"으로, 방향까지 맞게 짚은 비율: ${pct(pinned, swapped)}'
      '${swapOthers.total > 0 ? ' (못 짚었을 때 그 줄의 상태: ${swapOthers.others('')})' : ''}',
    );
    print(
      '\n어림한 조율 (센트): ${tunings.entries.map((e) => '${e.key} ${e.value.cents}').join(', ')}',
    );
  } finally {
    temp.deleteSync(recursive: true);
  }
}
