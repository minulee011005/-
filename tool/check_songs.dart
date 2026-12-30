// ignore_for_file: avoid_print
// 실제 곡(Supabase에 등록된 악보)으로 연습 기능을 점검해요.
//
//   dart run tool/check_songs.dart            Supabase에서 곡을 읽어 와요 (읽기만 해요)
//   dart run tool/check_songs.dart 파일.json   미리 받아 둔 파일로 점검해요
//   dart run tool/check_songs.dart --sound    소리 판정도 점검해요 (아래 설명)
//
// 곡마다 악보를 연습 칸으로 바꾸고, 코드마다 확인해요:
//   - 코드 이름을 읽을 수 있는지 (못 읽으면 소리 판정을 못 해요)
//   - 코드 종류(7, sus4 등)를 아는지 (모르면 3화음으로만 판정해요)
//   - 운지 사전에 운지가 있는지 (없으면 "몇 번 줄이 안 울려요" 진단을 못 해요)
//
// --sound 를 붙이면, 곡에 나오는 코드를 운지 사전대로 친 소리를 합성해서 (곡의 카포 위치로)
//   - 맞게 친 코드가 "맞음"으로 나오는지
//   - 같은 곡의 다른 코드를 쳤을 때 "맞음"으로 잘못 나오지 않는지
// 를 규칙 방식과 학습 모델 방식 둘 다로 확인해요. 합성한 소리라서 실제 기타와는 달라요.
//
// 아무것도 저장하거나 고치지 않아요. 가사는 화면에 찍지 않아요.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:korean_chord_app/chord/chord_shapes.dart';
import 'package:korean_chord_app/chord/chord_sheet_parser.dart';
import 'package:korean_chord_app/config/supabase_config.dart';
import 'package:korean_chord_app/models/song.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/chord_tones.dart';
import 'package:korean_chord_app/practice/dsp/note_spectrum.dart';
import 'package:korean_chord_app/practice/model/note_model.dart';
import 'package:korean_chord_app/practice/practice_timeline.dart';
import 'package:korean_chord_app/practice/string_check.dart';

Future<List<Song>> load(List<String> args) async {
  final String body;
  if (args.isNotEmpty) {
    body = File(args.first).readAsStringSync();
  } else {
    if (!SupabaseConfig.enabled) {
      stderr.writeln('Supabase 연결 정보가 없어요.');
      exit(1);
    }
    final client = HttpClient();
    final request = await client.getUrl(
      Uri.parse('${SupabaseConfig.url}/rest/v1/songs?select=id,data'),
    );
    request.headers.set('apikey', SupabaseConfig.publishableKey);
    final response = await request.close();
    body = await response.transform(utf8.decoder).join();
    client.close();
    if (response.statusCode != 200) {
      stderr.writeln('곡을 읽지 못했어요 (${response.statusCode}).');
      exit(1);
    }
  }
  return [
    for (final row in (jsonDecode(body) as List).cast<Map<String, Object?>>())
      Song.fromJson({
        ...(row['data'] as Map).cast<String, Object?>(),
        'id': row['id'],
      }),
  ];
}

Future<void> main(List<String> args) async {
  final sound = args.contains('--sound');
  final songs = await load([
    for (final a in args)
      if (a != '--sound') a,
  ]);
  var steps = 0, rests = 0, empty = 0;
  final count = <String, int>{}; // 코드 → 나온 횟수
  final where = <String, Set<String>>{}; // 코드 → 나온 곡
  final lengths = <int>[];

  for (final song in songs) {
    final list = buildPracticeSteps(ChordSheetParser.parse(song.sheet));
    if (list.isEmpty) empty++;
    lengths.add(list.length);
    for (final step in list) {
      steps++;
      if (step.isRest) {
        rests++;
        continue;
      }
      count[step.chord] = (count[step.chord] ?? 0) + 1;
      where.putIfAbsent(step.chord, () => {}).add(song.title);
    }
  }

  final unreadable = [
    for (final c in count.keys)
      if (ChordTones.parse(c) == null) c,
  ];
  final unknown = [
    for (final c in count.keys)
      if (ChordTones.parse(c) != null && !ChordTones.knows(c)) c,
  ];
  final noShape = [
    for (final c in count.keys)
      if (ChordTones.parse(c) != null && StringCheck.expectedNotes(c) == null)
        c,
  ];
  int uses(List<String> chords) => chords.fold(0, (sum, c) => sum + count[c]!);
  String percent(int part) => steps == rests
      ? '-'
      : '${(100 * part / (steps - rests)).toStringAsFixed(1)}%';
  void show(String title, List<String> chords) {
    print(
      '\n$title: ${chords.length}종류, ${uses(chords)}번 (${percent(uses(chords))})',
    );
    chords.sort((a, b) => count[b]!.compareTo(count[a]!));
    for (final c in chords) {
      final titles = where[c]!.toList()..sort();
      final shown = titles.take(3).join(', ');
      print(
        '  $c × ${count[c]}  ← $shown${titles.length > 3 ? ' 외 ${titles.length - 3}곡' : ''}',
      );
    }
  }

  lengths.sort();
  print(
    '곡 ${songs.length}개, 연습 칸 $steps개 (쉬는 칸 $rests개), 코드 ${count.length}종류',
  );
  if (lengths.isNotEmpty) {
    print(
      '곡마다 칸 수: 가장 적은 곡 ${lengths.first}, 가운데 ${lengths[lengths.length ~/ 2]}, 가장 많은 곡 ${lengths.last}',
    );
  }
  if (empty > 0) print('코드가 하나도 없는 곡: $empty개 (연습 모드에서 따라갈 칸이 없어요)');
  show('이름을 못 읽는 코드 (소리 판정 못 함)', unreadable);
  show('종류를 모르는 코드 (3화음으로만 판정)', unknown);
  show('운지 사전에 없는 코드 (줄 진단 못 함)', noShape);
  final ok = steps - rests - uses(unreadable) - uses(unknown);
  print('\n코드 종류까지 알고 판정하는 칸: $ok / ${steps - rests} (${percent(ok)})');
  if (sound) checkSound(songs);
}

const _rate = 44100.0;

/// 운지 사전의 운지대로 친 기타 비슷한 소리 (줄마다 배음 6개, 서서히 작아져요).
/// test/practice_test.dart 의 addStrum 과 같은 소리예요.
Float32List? strum(String chord, int shift) {
  final shape = ChordShapes.lookup(chord);
  if (shape == null) return null;
  final out = Float32List(NoteSpectrum.windowSize);
  for (var s = 0; s < 6; s++) {
    if (shape.frets[s] < 0) continue;
    final midi = StringCheck.openMidi[s] + shape.frets[s] + shift;
    final hz = 440 * math.pow(2, (midi - 69) / 12).toDouble();
    for (var h = 1; h <= 6; h++) {
      final w = 2 * math.pi * hz * h / _rate;
      for (var i = 0; i < out.length; i++) {
        final t = i / _rate;
        final env = math.exp(-2.2 * t) * (1 - math.exp(-t * 900));
        out[i] += 0.08 / h * env * math.sin(w * i + s);
      }
    }
  }
  return out;
}

/// (규칙 방식의 판정, 모델 방식의 판정)
typedef Verdicts = (ChordVerdict, ChordVerdict);

/// [played]를 친 소리를 [expected] 자리에서 판정해요.
Verdicts? hear(String played, String expected, int shift) {
  final samples = strum(played, shift);
  final tones = ChordTones.expected(expected, soundShift: shift);
  if (samples == null || tones == null) return null;
  final heard = NoteSpectrum.analyze(samples, _rate);
  if (heard == null) return null;
  final notes = NoteAccumulator()..add(NoteModel.instance.predict(heard.notes));
  return (
    ChordJudge.judge(heard.chroma, tones).verdict,
    StringCheck.judge(
      notes.heard,
      tones,
      StringCheck.expectedNotes(expected, soundShift: shift),
    ).verdict,
  );
}

void checkSound(List<Song> songs) {
  // (코드, 카포+튜닝) → 그 조합이 나온 칸 수. 같은 곡에 나오는 다른 코드도 모아요.
  final right = <(String, int), int>{};
  final wrong = <(String, String, int)>{};
  for (final song in songs) {
    final shift = song.capo + song.tuning;
    final chords = [
      for (final step in buildPracticeSteps(ChordSheetParser.parse(song.sheet)))
        if (!step.isRest) step.chord,
    ];
    for (final c in chords) {
      right[(c, shift)] = (right[(c, shift)] ?? 0) + 1;
    }
    final kinds = chords.toSet();
    for (final a in kinds) {
      for (final b in kinds) {
        if (a != b) wrong.add((a, b, shift));
      }
    }
  }

  print('\n── 소리 판정 (합성한 소리, 곡의 카포 위치) ──');
  for (final (name, pick) in <(String, ChordVerdict Function(Verdicts))>[
    ('규칙 방식', (v) => v.$1),
    ('학습 모델', (v) => v.$2),
  ]) {
    var total = 0, good = 0, close = 0;
    final missed = <String, int>{};
    right.forEach((key, uses) {
      final v = hear(key.$1, key.$1, key.$2);
      if (v == null) return;
      total += uses;
      if (pick(v) == ChordVerdict.good) {
        good += uses;
      } else {
        if (pick(v) == ChordVerdict.close) close += uses;
        final label = '${key.$1}(카포 ${key.$2}) ${pick(v).name}';
        missed[label] = uses;
      }
    });
    var pairs = 0, accepted = 0;
    final confused = <String>[];
    for (final (played, expected, shift) in wrong) {
      final v = hear(played, expected, shift);
      if (v == null) continue;
      pairs++;
      if (pick(v) == ChordVerdict.good) {
        accepted++;
        confused.add('$played→$expected');
      }
    }
    String pct(int a, int b) =>
        b == 0 ? '-' : '${(100 * a / b).toStringAsFixed(1)}%';
    print('\n[$name]');
    print(
      '맞게 친 칸이 "맞음": $good / $total (${pct(good, total)}), "비슷"까지 치면 ${pct(good + close, total)}',
    );
    final worst = missed.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final e in worst.take(12)) {
      print('  "맞음"이 안 나온 코드: ${e.key} × ${e.value}칸');
    }
    if (worst.length > 12) print('  … 외 ${worst.length - 12}가지');
    print(
      '같은 곡의 다른 코드를 쳤는데 "맞음": $accepted / $pairs (${pct(accepted, pairs)})',
    );
    final kinds = confused.toSet().toList()..sort();
    if (kinds.isNotEmpty) {
      final more = kinds.length > 24 ? ' … 외 ${kinds.length - 24}가지' : '';
      print('  ${kinds.take(24).join(', ')}$more');
    }
  }
}
