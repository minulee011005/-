// ignore_for_file: avoid_print
// 실제로 녹음한 기타 소리로 코드 판정을 재요.
//
//   dart run tool/eval_recordings.dart 녹음폴더
//
// 앱이 마이크 소리를 판정할 때 쓰는 것과 같은 코드(소리 분석 → 모델 → 판정)에
// 녹음 파일을 흘려 넣어요. 합성한 소리나 공개 데이터가 아니라, 우리 휴대폰과
// 우리 기타로 친 소리에서 얼마나 맞는지 보려는 도구예요.
//
// 녹음하는 법
//   - 휴대폰 녹음 앱으로, 코드 하나를 한 번 치고 2초쯤 울리게 둔 뒤 다시 치기를
//     5~10번 되풀이해요. 한 파일에는 한 가지만 담아요.
//   - 파일 이름으로 무엇을 쳤는지 알려 줘요 (밑줄로 나눠요):
//       C_ok.m4a            화면의 코드 C 를 맞게 쳤어요
//       C_mute3.m4a         C 를 쳤는데 3번 줄이 안 울리게 했어요 (손가락을 살짝 대서)
//       C_playAm.m4a        화면에는 C 인데 실제로는 Am 을 쳤어요 (틀린 코드)
//       C_noise.m4a         기타는 안 치고 말하거나 책상을 두드렸어요
//       G_ok_capo2.m4a      카포 2프렛에 G 모양
//       D-F#_ok.m4a         D/F# 처럼 '/' 가 든 코드는 '-' 로 적어요
//     그 뒤에 더 붙인 말은 무시해요 (C_ok_2.m4a, C_ok_세게.m4a).
//   - 폴더를 나누면 폴더별로도 따로 보여 줘요 (예: 아이폰_방/, 갤럭시_카페/).
//
// wav 가 아닌 파일은 ffmpeg(없으면 맥의 afconvert)로 바꿔서 읽어요.
// 아무것도 저장하거나 어디로 보내지 않아요.
import 'dart:io';
import 'dart:typed_data';

import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/chord_tones.dart';
import 'package:korean_chord_app/practice/dsp/note_spectrum.dart';
import 'package:korean_chord_app/practice/dsp/onset_detector.dart';
import 'package:korean_chord_app/practice/model/note_model.dart';
import 'package:korean_chord_app/practice/string_check.dart';

/// 파일 이름에서 읽은 것.
class Label {
  const Label({
    required this.shown,
    required this.kind,
    this.muted,
    this.played,
    this.capo = 0,
  });

  /// 화면에 나온 (쳐야 하는) 코드.
  final String shown;

  /// ok / mute / play / noise
  final String kind;

  /// kind 가 mute 일 때: 안 울리게 한 줄 번호 (6 = 가장 굵은 줄).
  final int? muted;

  /// kind 가 play 일 때: 실제로 친 코드.
  final String? played;
  final int capo;

  /// 알아볼 수 없는 이름이면 null.
  static Label? parse(String fileName) {
    final dot = fileName.lastIndexOf('.');
    final parts = (dot < 0 ? fileName : fileName.substring(0, dot)).split('_');
    if (parts.length < 2) return null;
    final shown = parts[0].replaceAll('-', '/');
    if (ChordTones.expected(shown) == null) return null;
    String? kind, played;
    int? muted;
    var capo = 0;
    for (final p in parts.skip(1)) {
      final mute = RegExp(r'^mute([1-6])$').firstMatch(p);
      final cap = RegExp(r'^capo(\d+)$').firstMatch(p);
      if (cap != null) {
        capo = int.parse(cap.group(1)!);
      } else if (kind != null) {
        continue;
      } else if (p == 'ok' || p == 'noise') {
        kind = p;
      } else if (mute != null) {
        kind = 'mute';
        muted = int.parse(mute.group(1)!);
      } else if (p.startsWith('play') && p.length > 4) {
        kind = 'play';
        played = p.substring(4).replaceAll('-', '/');
      }
    }
    if (kind == null) return null;
    return Label(
      shown: shown,
      kind: kind,
      muted: muted,
      played: played,
      capo: capo,
    );
  }
}

/// 한 번 친 소리에 대한 판정.
class Strum {
  Strum(this.at, this.model, this.rules);

  /// 친 시각(초).
  final double at;
  final ChordJudgement model, rules;
}

/// 앱의 판정 기준 (lib/practice/practice_controller.dart 와 같은 값).
const settle = 0.3; // 친 직후 이만큼은 판정에 넣지 않아요
const every = 0.09; // 판정용 소리 조각 간격
const tick = 0.015; // 마이크를 읽는 간격
const minFrames = 2; // 이보다 적게 들었으면 "판정 못 함"
const strumGap = 0.6; // 이보다 가까운 "친 순간"은 같은 한 번으로 봐요
const maxRing = 2.5; // 한 번 친 뒤 이만큼까지만 들어요

/// 녹음 하나를 처음부터 끝까지 흘려 넣고, 친 것마다 판정해요.
List<Strum> judgeRecording(
  Float32List samples,
  double rate,
  String shownChord, {
  int capo = 0,
  Tuning? tuning,
}) {
  // 기타 조율이 틀어진 정도. 앱은 연습 화면을 여는 동안 계속 어림해 두니까,
  // 여기서는 녹음을 먼저 한 번 훑어서 어림한 다음에 판정해요.
  tuning ??= Tuning();
  final tones = ChordTones.expected(shownChord, soundShift: capo);
  if (tones == null) return const [];
  final expected = StringCheck.expectedNotes(shownChord, soundShift: capo);
  const n = NoteSpectrum.windowSize;

  Float32List windowAt(double t) {
    final end = (t * rate).round();
    final w = Float32List(n);
    for (var i = 0; i < n; i++) {
      final src = end - n + i;
      if (src >= 0 && src < samples.length) w[i] = samples[src];
    }
    return w;
  }

  // 1. 친 순간 찾기 (앱과 같은 간격으로 마이크 창을 넘겨요)
  final detector = OnsetDetector(rate);
  final length = samples.length / rate;
  final hits = <double>[];
  for (var t = 0.0; t <= length; t += tick) {
    hits.addAll(detector.process(windowAt(t), t));
  }
  // 한 번 쓸어내릴 때 여러 번 잡히는 것은 하나로
  final starts = <double>[];
  for (final h in hits) {
    if (starts.isEmpty || h - starts.last >= strumGap) starts.add(h);
  }

  for (var t = n / rate; t <= length; t += every) {
    NoteSpectrum.analyze(windowAt(t), rate, tuning: tuning);
  }

  // 2. 친 것마다: 조금 기다렸다가 다음 타격 전까지 들은 소리로 판정
  final out = <Strum>[];
  for (var k = 0; k < starts.length; k++) {
    final from = starts[k] + settle;
    final next = k + 1 < starts.length ? starts[k + 1] : length;
    final to = next < starts[k] + maxRing ? next : starts[k] + maxRing;
    final notes = NoteAccumulator();
    final listener = NoteListener();
    final chroma = Float64List(12);
    var chromaFrames = 0;
    for (var t = from; t <= to; t += every) {
      final heard = NoteSpectrum.analyze(windowAt(t), rate, tuning: tuning);
      if (heard == null) continue;
      notes.add(listener.hear(heard.notes, t));
      final c = heard.chroma;
      for (var i = 0; i < 12; i++) {
        chroma[i] += c[i] * heard.strength;
      }
      chromaFrames++;
    }
    const unsure = ChordJudgement(ChordVerdict.unsure);
    out.add(
      Strum(
        starts[k],
        notes.frames > 0 && notes.frames < minFrames
            ? unsure
            : StringCheck.judge(
                notes.frames == 0 ? null : notes.heard,
                tones,
                expected,
                held: notes.held,
                frames: notes.frames,
              ),
        chromaFrames > 0 && chromaFrames < minFrames
            ? unsure
            : ChordJudge.judge(chromaFrames == 0 ? null : chroma, tones),
      ),
    );
  }
  return out;
}

/// 16비트 WAV 를 읽어요 (여러 채널이면 섞어서 하나로).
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
      final available = bytes.length - offset - 8;
      final frames = (size < available ? size : available) ~/ (2 * channels);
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

/// wav 가 아니면 임시 wav 로 바꿔서 읽어요. 못 바꾸면 null.
(Float32List, double)? readAudio(File file, Directory temp) {
  if (file.path.toLowerCase().endsWith('.wav')) {
    try {
      return readWav(file.path);
    } on StateError {
      // 16비트가 아닌 wav 는 아래에서 바꿔서 읽어요.
    }
  }
  final out = '${temp.path}/${file.uri.pathSegments.last}.wav';
  for (final command in [
    [
      'ffmpeg',
      '-v',
      'error',
      '-y',
      '-i',
      file.path,
      '-ac',
      '1',
      '-c:a',
      'pcm_s16le',
      out,
    ],
    ['afconvert', '-f', 'WAVE', '-d', 'LEI16', '-c', '1', file.path, out],
  ]) {
    try {
      final r = Process.runSync(command.first, command.sublist(1));
      if (r.exitCode == 0 && File(out).existsSync()) return readWav(out);
    } on ProcessException {
      // 이 프로그램이 없으면 다음 것으로.
    }
  }
  return null;
}

/// 판정들을 세어 두는 칸.
class Tally {
  int strums = 0, files = 0;
  final model = <ChordVerdict, int>{}, rules = <ChordVerdict, int>{};

  /// mute: 안 울리게 한 줄을 "안 울림"·"약함"·"다른 음"으로 짚은 횟수.
  /// ok: 멀쩡한 줄을 "안 울림"이나 "다른 음"이라고 한 횟수 (틀린 경고).
  int flagged = 0;

  void add(Strum s, Label label) {
    strums++;
    model[s.model.verdict] = (model[s.model.verdict] ?? 0) + 1;
    rules[s.rules.verdict] = (rules[s.rules.verdict] ?? 0) + 1;
    final bad = s.model.badStrings.map((r) => r.string).toSet();
    final weak = s.model.weakStrings.map((r) => r.string).toSet();
    if (label.kind == 'mute') {
      if (bad.contains(label.muted) || weak.contains(label.muted)) flagged++;
    } else if (label.kind == 'ok') {
      if (bad.isNotEmpty) flagged++;
    }
  }

  String rate(Map<ChordVerdict, int> of, List<ChordVerdict> which) {
    if (strums == 0) return '-';
    final hit = which.fold<int>(0, (n, v) => n + (of[v] ?? 0));
    return '${(hit / strums * 100).round()}%';
  }

  String get flaggedRate =>
      strums == 0 ? '-' : '${(flagged / strums * 100).round()}%';
}

const kinds = {
  'ok': '맞게 침',
  'mute': '한 줄이 안 울림',
  'play': '다른 코드를 침',
  'noise': '기타가 아닌 소리',
};

void report(String title, Map<String, Tally> tallies) {
  print('\n## $title\n');
  print(
    '| 친 것 | 파일 | 친 횟수 | 모델: 맞음 | 비슷 | 다름 | 판정 못 함·소리 없음 | 규칙: 맞음 | 다름 | 줄 |',
  );
  print('| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |');
  for (final e in kinds.entries) {
    final t = tallies[e.key];
    if (t == null) continue;
    final none = [ChordVerdict.unsure, ChordVerdict.silent];
    final strings = switch (e.key) {
      'mute' => '그 줄을 짚음 ${t.flaggedRate}',
      'ok' => '틀린 경고 ${t.flaggedRate}',
      _ => '',
    };
    print(
      '| ${e.value} | ${t.files} | ${t.strums} '
      '| ${t.rate(t.model, [ChordVerdict.good])} '
      '| ${t.rate(t.model, [ChordVerdict.close])} '
      '| ${t.rate(t.model, [ChordVerdict.wrong])} '
      '| ${t.rate(t.model, none)} '
      '| ${t.rate(t.rules, [ChordVerdict.good])} '
      '| ${t.rate(t.rules, [ChordVerdict.wrong])} '
      '| $strings |',
    );
  }
}

void main(List<String> args) {
  if (args.isEmpty) {
    print('쓰는 법: dart run tool/eval_recordings.dart 녹음폴더');
    print('파일 이름 규칙은 이 파일 맨 위의 설명을 봐 주세요.');
    exit(64);
  }
  final root = Directory(args.first);
  if (!root.existsSync()) {
    print('폴더가 없어요: ${root.path}');
    exit(66);
  }
  final temp = Directory.systemTemp.createTempSync('yj_eval_');
  final all = <String, Tally>{};
  final byFolder = <String, Map<String, Tally>>{};
  final skipped = <String>[];
  final files =
      root
          .listSync(recursive: true)
          .whereType<File>()
          .where(
            (f) => RegExp(
              r'\.(wav|m4a|mp3|aac|mp4|ogg|flac|caf|3gp|amr|webm)$',
              caseSensitive: false,
            ).hasMatch(f.path),
          )
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  try {
    print('| 파일 | 친 횟수 | 조율 | 모델 | 규칙 | 줄 진단 (모델) |');
    print('| --- | --- | --- | --- | --- | --- |');
    for (final file in files) {
      final name = file.uri.pathSegments.last;
      final label = Label.parse(name);
      final audio = label == null ? null : readAudio(file, temp);
      if (label == null || audio == null) {
        skipped.add('$name (${label == null ? '이름을 못 읽음' : '소리를 못 읽음'})');
        continue;
      }
      final tuning = Tuning();
      final strums = judgeRecording(
        audio.$1,
        audio.$2,
        label.shown,
        capo: label.capo,
        tuning: tuning,
      );
      final cents = tuning.cents;
      final folder = file.parent.path == root.path
          ? ''
          : file.parent.path.substring(root.path.length + 1);
      for (final map in [all, byFolder.putIfAbsent(folder, () => {})]) {
        final t = map.putIfAbsent(label.kind, Tally.new);
        t.files++;
        for (final s in strums) {
          t.add(s, label);
        }
      }
      String names(Iterable<ChordVerdict> v) => v.map(verdictName).join(' ');
      final strings = <String>{
        for (final s in strums)
          for (final r in [...s.model.badStrings, ...s.model.weakStrings])
            '${r.string}번 줄 ${stateName(r)}',
      };
      print(
        '| ${folder.isEmpty ? '' : '$folder/'}$name | ${strums.length} '
        '| ${cents == 0 ? '0' : '${cents > 0 ? '+' : ''}$cents센트'} '
        '| ${names(strums.map((s) => s.model.verdict))} '
        '| ${names(strums.map((s) => s.rules.verdict))} '
        '| ${strings.join(', ')} |',
      );
    }
  } finally {
    temp.deleteSync(recursive: true);
  }

  if (all.isEmpty) {
    print('\n판정할 녹음이 없어요. 파일 이름 규칙은 이 파일 맨 위의 설명을 봐 주세요.');
  } else {
    report('전체', all);
    if (byFolder.length > 1) {
      for (final e in byFolder.entries) {
        report(e.key.isEmpty ? '(폴더 밖)' : e.key, e.value);
      }
    }
    print('\n읽는 법');
    print('- "맞게 침"은 맞음이 높을수록, "다른 코드를 침"·"기타가 아닌 소리"는 맞음과 다름이 낮을수록 좋아요.');
    print('  ("기타가 아닌 소리"가 "다름"으로 나오면 안 친 것을 틀렸다고 하는 거예요.)');
    print('- "한 줄이 안 울림"은 맞음이 나와도 괜찮지만 (한 줄은 봐줘요), 그 줄을 짚는 비율이 높아야 해요.');
    print('- 한 번 칠 때마다 따로 판정했어요. 앱에서는 한 칸 동안 여러 번 친 소리를 모아서 판정하니 조금 더 너그러워요.');
  }
  if (skipped.isNotEmpty) {
    print('\n건너뛴 파일: ${skipped.join(', ')}');
  }
}

String verdictName(ChordVerdict v) => switch (v) {
  ChordVerdict.good => '맞음',
  ChordVerdict.close => '비슷',
  ChordVerdict.wrong => '다름',
  ChordVerdict.unsure => '못함',
  ChordVerdict.silent => '없음',
};

String stateName(StringReading r) => switch (r.state) {
  StringState.ok => '울림',
  StringState.weak => '약함',
  StringState.silent => '안 울림',
  StringState.wrongPitch => '다른 음 (${r.offset > 0 ? '+' : ''}${r.offset}프렛)',
};
