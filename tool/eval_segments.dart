// 코드 이름이 구간마다 적혀 있는 녹음으로, 앱의 판정 코드를 그대로 써서 재요.
//
//     dart run tool/eval_segments.dart 목록.csv
//     dart run tool/eval_segments.dart 목록.csv --no-tuning   (조율 보정을 끄고)
//     dart run tool/eval_segments.dart 목록.csv --dump=구간.csv   (구간마다 들은 음을 적어 두기)
//
// 목록.csv 의 한 줄:  묶음,소리 파일 경로,시작(초),끝(초),코드 이름
//     예)  통기타,/어딘가/pop_6.wav,7.97,9.27,G
// 공개 자료 IDMT-SMT-Guitar 로 목록을 만드는 것은 ml/idmt_manifest.py 가 해요.
//
// 재는 것 (구간마다, 그 구간에 적힌 코드로 판정):
//   - 맞게 친 것을 "맞음"이라고 하는 비율
//       음이름으로만 (운지를 모를 때 앱이 쓰는 판정)
//       앱 운지 사전의 운지로 (연주자가 다른 자리에서 잡았으면 낮게 나와요)
//       규칙 (모델 없이)
//   - 같은 소리를 "다른 코드를 쳐야 하는 자리"에 놓았을 때 "맞음"이라고 하는 비율 (낮을수록 좋아요)
//       같은 으뜸음의 장조↔단조 (C ↔ Cm), 나란한조 (C ↔ Am), 5도 위 (C → G), 7을 붙인 것 (C → C7)
//
// 어떤 운지로 쳤는지는 적혀 있지 않은 자료라서, 줄 진단은 여기서 못 재요.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:typed_data';

import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/chord_tones.dart';
import 'package:korean_chord_app/practice/dsp/note_spectrum.dart';
import 'package:korean_chord_app/practice/model/note_model.dart';
import 'package:korean_chord_app/practice/string_check.dart';

import 'eval_recordings.dart' show every, maxRing, minFrames, readAudio, settle;

const _names = [
  'C',
  'C#',
  'D',
  'Eb',
  'E',
  'F',
  'F#',
  'G',
  'Ab',
  'A',
  'Bb',
  'B',
];

/// "Am7/G" → (으뜸음 9, 'm7'). 못 읽으면 null.
(int, String)? splitChord(String chord) {
  final body = chord.split('/').first;
  final m = RegExp(r'^([A-G])([#b]?)(.*)$').firstMatch(body);
  if (m == null) return null;
  const base = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11};
  final root =
      (base[m[1]]! +
          (m[2] == '#'
              ? 1
              : m[2] == 'b'
              ? 11
              : 0)) %
      12;
  return (root, m[3]!);
}

/// 헷갈리기 쉬운 "다른 코드"들. 종류 이름 → 코드 이름.
Map<String, String> confusions(String chord) {
  final parts = splitChord(chord);
  if (parts == null) return const {};
  final (root, quality) = parts;
  String name(int pc, String q) => '${_names[pc % 12]}$q';
  return switch (quality) {
    '' => {
      '장조↔단조': name(root, 'm'),
      '나란한조': name(root + 9, 'm'),
      '5도 위': name(root + 7, ''),
      '7을 붙임': name(root, '7'),
    },
    'm' => {
      '장조↔단조': name(root, ''),
      '나란한조': name(root + 3, ''),
      '5도 위': name(root + 7, 'm'),
      '7을 붙임': name(root, 'm7'),
    },
    _ => const {},
  };
}

class Span {
  Span(this.group, this.path, this.start, this.end, this.chord);
  final String group, path, chord;
  final double start, end;
}

/// 한 구간에서 들은 것.
class Heard {
  Heard(
    this.notes,
    this.frames,
    this.chroma,
    this.chromaFrames, {
    this.held,
    this.carried = const {},
  });
  final Float64List? notes;
  final int frames;

  /// 음마다 또렷하게 들린 조각 수, 바로 앞 구간 코드의 음이름들 (앱의 연습 화면과 같게).
  final Int32List? held;
  final Set<int> carried;
  final Float64List chroma;
  final int chromaFrames;

  ChordVerdict model(String chord, {required bool fingering}) {
    final tones = ChordTones.expected(chord)!;
    if (frames > 0 && frames < minFrames) return ChordVerdict.unsure;
    return StringCheck.judge(
      notes,
      tones,
      fingering ? StringCheck.expectedNotes(chord) : null,
      held: held,
      frames: frames,
      carried: carried,
    ).verdict;
  }

  /// (꼭 들려야 하는 음이름이 빠졌는지, 코드에 없는 음이름이 또렷이 들렸는지)
  (bool, bool) problems(String chord) {
    final tones = ChordTones.expected(chord)!;
    final heard = notes;
    if (heard == null) return (false, false);
    final present = <int>{}, foreign = <int>{};
    for (var i = 0; i < heard.length; i++) {
      final pc = (NoteModel.lowMidi + i) % 12;
      if (tones.allowed.contains(pc)) {
        if (heard[i] >= StringCheck.expectedThreshold) present.add(pc);
      } else if (heard[i] >= StringCheck.foreignThreshold) {
        foreign.add(pc);
      }
    }
    return (!present.containsAll(tones.required), foreign.isNotEmpty);
  }

  ChordVerdict rules(String chord) {
    if (chromaFrames > 0 && chromaFrames < minFrames) {
      return ChordVerdict.unsure;
    }
    return ChordJudge.judge(
      chromaFrames == 0 ? null : chroma,
      ChordTones.expected(chord)!,
    ).verdict;
  }
}

class Tally {
  var spans = 0, fingered = 0;
  var tones = 0, fingering = 0, rules = 0, none = 0;

  /// "맞음"이 아니었던 까닭: 꼭 들려야 하는 음이 빠짐 / 코드에 없는 음이 들림 / 둘 다.
  var missingOnly = 0, foreignOnly = 0, both = 0;
  final wrongCount = <String, int>{};
  final wrongModel = <String, int>{};
  final wrongRules = <String, int>{};

  void add(Heard h, String chord) {
    spans++;
    final byTones = h.model(chord, fingering: false);
    if (byTones == ChordVerdict.good) tones++;
    if (byTones == ChordVerdict.unsure || byTones == ChordVerdict.silent) {
      none++;
    } else if (byTones != ChordVerdict.good) {
      final (missing, foreign) = h.problems(chord);
      if (missing && foreign) {
        both++;
      } else if (missing) {
        missingOnly++;
      } else if (foreign) {
        foreignOnly++;
      }
    }
    if (StringCheck.expectedNotes(chord) != null) {
      fingered++;
      if (h.model(chord, fingering: true) == ChordVerdict.good) fingering++;
    }
    if (h.rules(chord) == ChordVerdict.good) rules++;
    confusions(chord).forEach((kind, other) {
      if (ChordTones.expected(other) == null) return;
      wrongCount[kind] = (wrongCount[kind] ?? 0) + 1;
      if (h.model(other, fingering: false) == ChordVerdict.good) {
        wrongModel[kind] = (wrongModel[kind] ?? 0) + 1;
      }
      if (h.rules(other) == ChordVerdict.good) {
        wrongRules[kind] = (wrongRules[kind] ?? 0) + 1;
      }
    });
  }
}

String rate(int? n, int? of) =>
    of == null || of == 0 ? '-' : ((n ?? 0) / of).toStringAsFixed(3);

void main(List<String> args) {
  final paths = args.where((a) => !a.startsWith('--')).toList();
  if (paths.isEmpty) {
    print('쓰는 법: dart run tool/eval_segments.dart 목록.csv [--no-tuning]');
    exit(64);
  }
  final useTuning = !args.contains('--no-tuning');
  // --dump=파일.csv : 구간마다 들은 것을 그대로 적어 둬요 (나중에 따로 나눠 보려고).
  final dumpPath = args
      .where((a) => a.startsWith('--dump='))
      .map((a) => a.substring(7))
      .firstOrNull;
  final dump = dumpPath == null ? null : StringBuffer();
  final spans = <Span>[];
  for (final line in File(paths.first).readAsLinesSync()) {
    final p = line.split(',');
    if (p.length < 5) continue;
    final start = double.tryParse(p[2]), end = double.tryParse(p[3]);
    if (start == null || end == null) continue;
    spans.add(Span(p[0], p[1], start, end, p[4].trim()));
  }
  final byFile = <String, List<Span>>{};
  for (final s in spans) {
    byFile.putIfAbsent(s.path, () => []).add(s);
  }

  final tallies = <String, Tally>{};
  final unknown = <String, int>{};
  final cents = <String, List<int>>{};
  final temp = Directory.systemTemp.createTempSync('eval_segments');
  const n = NoteSpectrum.windowSize;
  try {
    for (final entry in byFile.entries) {
      final audio = readAudio(File(entry.key), temp);
      if (audio == null) {
        stderr.writeln('소리를 못 읽음: ${entry.key}');
        continue;
      }
      final (samples, sampleRate) = audio;
      Float32List windowAt(double t) {
        final end = (t * sampleRate).round();
        final w = Float32List(n);
        for (var i = 0; i < n; i++) {
          final src = end - n + i;
          if (src >= 0 && src < samples.length) w[i] = samples[src];
        }
        return w;
      }

      // 앱은 연습 화면을 여는 동안 조율을 계속 어림해 두니까, 녹음을 먼저 한 번 훑어요.
      final tuning = useTuning ? Tuning() : null;
      if (tuning != null) {
        final length = samples.length / sampleRate;
        for (var t = n / sampleRate; t <= length; t += every) {
          NoteSpectrum.analyze(windowAt(t), sampleRate, tuning: tuning);
        }
        cents.putIfAbsent(entry.value.first.group, () => []).add(tuning.cents);
      }

      for (final span in entry.value) {
        if (ChordTones.expected(span.chord) == null) {
          unknown[span.chord] = (unknown[span.chord] ?? 0) + 1;
          continue;
        }
        final from = span.start + settle;
        final to = span.end < span.start + maxRing
            ? span.end
            : span.start + maxRing;
        if (to - from < every) continue; // 너무 짧은 구간
        final notes = NoteAccumulator();
        final listener = NoteListener();
        final chroma = Float64List(12);
        var chromaFrames = 0;
        for (var t = from; t <= to; t += every) {
          final heard = NoteSpectrum.analyze(
            windowAt(t),
            sampleRate,
            tuning: tuning,
          );
          if (heard == null) continue;
          notes.add(listener.hear(heard.notes, t));
          final c = heard.chroma;
          for (var i = 0; i < 12; i++) {
            chroma[i] += c[i] * heard.strength;
          }
          chromaFrames++;
        }
        // 바로 앞 구간이 이어져 있었으면 그 코드의 음은 엄격하게 봐요 (늦게 바꾼 것일 수 있어서).
        final at = entry.value.indexOf(span);
        final before = at > 0 ? entry.value[at - 1] : null;
        final heard = Heard(
          notes.frames == 0 ? null : notes.heard,
          notes.frames,
          chroma,
          chromaFrames,
          held: notes.held,
          carried: before != null && (span.start - before.end).abs() < 0.05
              ? (ChordTones.expected(before.chord)?.allowed ?? const {})
              : const {},
        );
        for (final key in ['전체', span.group]) {
          tallies.putIfAbsent(key, Tally.new).add(heard, span.chord);
        }
        dump?.writeln(
          [
            span.group,
            span.path,
            span.start,
            span.end,
            span.chord,
            heard.model(span.chord, fingering: false).name,
            StringCheck.expectedNotes(span.chord) == null
                ? '-'
                : heard.model(span.chord, fingering: true).name,
            heard.rules(span.chord).name,
            heard.frames,
            tuning?.cents ?? 0,
            if (heard.notes != null)
              for (final v in heard.notes!) v.toStringAsFixed(3),
          ].join(','),
        );
      }
    }
  } finally {
    temp.deleteSync(recursive: true);
  }

  if (dump != null) File(dumpPath!).writeAsStringSync(dump.toString());
  print('조율 보정: ${useTuning ? '켬' : '끔'}\n');
  print('| 묶음 | 구간 | 맞음: 음이름으로 | 맞음: 앱 운지로 | 맞음: 규칙 | 판정 못 함·소리 없음 |');
  print('| --- | --- | --- | --- | --- | --- |');
  for (final e in tallies.entries) {
    final t = e.value;
    print(
      '| ${e.key} | ${t.spans} | ${rate(t.tones, t.spans)} '
      '| ${rate(t.fingering, t.fingered)} | ${rate(t.rules, t.spans)} '
      '| ${rate(t.none, t.spans)} |',
    );
  }
  print('\n"맞음"이 아니었던 까닭 (음이름으로 판정, 전체 구간 가운데 비율)\n');
  print('| 묶음 | 들려야 하는 음이 빠짐 | 코드에 없는 음이 들림 | 둘 다 |');
  print('| --- | --- | --- | --- |');
  for (final e in tallies.entries) {
    final t = e.value;
    print(
      '| ${e.key} | ${rate(t.missingOnly, t.spans)} '
      '| ${rate(t.foreignOnly, t.spans)} | ${rate(t.both, t.spans)} |',
    );
  }
  const kinds = ['장조↔단조', '나란한조', '5도 위', '7을 붙임'];
  print('\n다른 코드 자리에 놓았을 때 "맞음"이라고 한 비율 (낮을수록 좋음, 모델 / 규칙)\n');
  print('| 묶음 | ${kinds.join(' | ')} |');
  print('| --- |${' --- |' * kinds.length}');
  for (final e in tallies.entries) {
    final t = e.value;
    print(
      '| ${e.key} | ${[for (final k in kinds) '${rate(t.wrongModel[k], t.wrongCount[k])} / ${rate(t.wrongRules[k], t.wrongCount[k])}'].join(' | ')} |',
    );
  }
  if (cents.isNotEmpty) {
    print('\n어림한 조율 (센트, 녹음마다): 가운데값 / 가장 낮은 것 ~ 가장 높은 것\n');
    for (final e in cents.entries) {
      final v = [...e.value]..sort();
      print('- ${e.key}: ${v[v.length ~/ 2]} / ${v.first} ~ ${v.last}');
    }
  }
  if (unknown.isNotEmpty) {
    final total = unknown.values.fold(0, (a, b) => a + b);
    print(
      '\n앱이 모르는 코드 이름이라 건너뛴 구간: $total개 (${unknown.keys.take(12).join(', ')}…)',
    );
  }
}
