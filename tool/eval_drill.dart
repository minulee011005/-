// 코드 전환 훈련(lib/practice/change_drill.dart)이 바꾼 횟수를 맞게 세는지 실제 녹음으로 재요.
//
//     DRILL_LIST=ml/data/practice.csv flutter test tool/eval_drill.dart
//     DRILL_ONLY=guitarset      자료 하나만 (guitarset, idmt)
//     DRILL_LIMIT=40            녹음 몇 개만
//     DRILL_OUT=파일.md          표를 파일로도 저장
//     DRILL_LEVEL=-30           전체가 30dB 작게 들어와요.
//     DRILL_BY=player           연주자(악기)마다 따로 (player, genre)
//
// 재는 것 넷:
//   1. 이어진 연주: 녹음에서 두 코드가 번갈아 나오는 대목(A B A ...)을 그대로 들려줘요.
//      바뀐 횟수만큼 세야 해요.
//   2. 한 코드만: 코드 하나를 길게 치는 대목만 들려줘요. 0번이어야 해요.
//   3. 다른 코드: 1번과 같은 소리인데, 훈련할 짝을 (A, B의 장조↔단조를 바꾼 것)으로 줘요.
//      B를 틀리게 치고 있는 셈이라 세면 안 돼요.
//   4. 빠르게: 두 코드 대목의 앞 0.6~1.5초씩만 잘라 열 번 이어 붙여요 (빨리 바꾸는 훈련 흉내).
//      이어 붙인 것이라 실제로 빨리 치는 소리와는 달라요.
//
// 녹음한 사람이 어떤 운지로 쳤는지 적혀 있지 않아서 구성음으로만 판정해요.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/change_drill.dart';
import 'package:korean_chord_app/practice/dsp/input_level.dart';

import 'eval_practice.dart' show FileAudio, swapped;
import 'eval_recordings.dart' show readAudio;

class Segment {
  Segment(this.chord, this.start, this.end);
  final String chord;
  final double start, end;
  bool get isRest => chord == 'N.C.';
}

class Score {
  /// 이 묶음이 들어 있는 자료 전체의 점수 (나눠서 잴 때만).
  Score? total;

  var runs = 0, exact = 0, over = 0, under = 0;
  var expected = 0, counted = 0, clean = 0, unclear = 0, notStarted = 0;

  /// [second]: 둘째 코드로 바꾼 것만 봐요 (둘째 코드를 일부러 틀리게 적었을 때).
  void add(int want, ChangeCounter c, {bool second = false}) {
    total?.add(want, c, second: second);
    final got = second ? c.counted[1] : c.changes;
    runs++;
    expected += want;
    counted += got;
    clean += c.clean;
    unclear += c.unclear;
    if (c.at == null) notStarted++;
    if (got == want) {
      exact++;
    } else if (got > want) {
      over++;
    } else {
      under++;
    }
  }

  String row(String name) {
    String pct(int a, int b) => b == 0 ? '-' : '${(a / b * 100).round()}%';
    return '| $name | $runs | ${pct(exact, runs)} | ${pct(under, runs)} | '
        '${pct(over, runs)} | $expected | $counted | $clean | $unclear | '
        '$notStarted |';
  }
}

/// 방금 돌린 훈련에서 코드가 바뀐 것으로 본 때들 (틀린 대목을 찍어 볼 때 써요).
final trace = <String>[];

/// [signal]을 처음부터 끝까지 훈련에 들려주고 센 것을 돌려줘요.
ChangeCounter run(
  Float32List signal,
  double rate,
  String a,
  String b, {
  bool fingering = false,
  Float32List? warm,
}) {
  final device = FileAudio(signal, rate, -0.5);
  // 실제 훈련은 1분 동안 이어져서 마이크 크기를 한 번 맞추면 계속 써요. 짧은 대목마다
  // 처음부터 맞추면 그 시간만큼을 매번 못 듣게 되니, 녹음의 앞부분으로 미리 맞춰 둬요.
  InputLevel? level;
  if (warm != null) {
    level = InputLevel();
    const n = 16384;
    for (var t = n / rate; t * rate < warm.length; t += 0.05) {
      final end = (t * rate).round();
      level.add(Float32List.sublistView(warm, end - n, end), t, rate);
    }
  }
  final drill = ChangeDrill(
    audio: device,
    first: a,
    second: b,
    seconds: 100000,
    micAlreadyOn: true,
    inputLevel: level,
  )..useFingering = fingering;
  drill.begin();
  final length = signal.length / rate + 0.5 + 0.4;
  trace.clear();
  int? was;
  var shown = 0;
  for (var t = 0.0; t < length; t += 0.03) {
    device.now = t;
    drill.listenNow();
    final c = drill.counter;
    if (c.at != was) {
      was = c.at;
      // 녹음의 시각으로 (장치는 0.5초 늦게 시작해요).
      trace.add('${(t - 0.5).toStringAsFixed(2)}→${was == 0 ? a : b}');
    }
    if (c.shown != shown) {
      shown = c.shown;
      trace.add('${(t - 0.5).toStringAsFixed(2)}✓');
    }
  }
  drill.counter.finish();
  drill.dispose();
  return drill.counter;
}

Float32List slice(Float32List signal, double rate, double from, double to) {
  final a = math.max(0, (from * rate).round());
  final b = math.min(signal.length, (to * rate).round());
  return Float32List.sublistView(signal, a, math.max(a, b));
}

void main() {
  test('코드 전환 훈련: 실제 녹음으로 횟수 재기', () {
    final env = Platform.environment;
    final list = env['DRILL_LIST'];
    if (list == null) {
      print('DRILL_LIST=목록.csv 를 정해 주세요 (맨 위 설명).');
      return;
    }
    final only = env['DRILL_ONLY'];
    final limit = int.tryParse(env['DRILL_LIMIT'] ?? '') ?? 0;
    final level = double.tryParse(env['DRILL_LEVEL'] ?? '');
    final fingering = env['DRILL_FINGERING'] == '1';
    final debug = env['DRILL_DEBUG'] == '1';
    final by = env['DRILL_BY'];
    var shownDebug = 0;
    final temp = Directory.systemTemp.createTempSync('eval_drill');
    final scores = <String, Map<String, Score>>{};
    Score score(String source, String kind) {
      final made = (scores[source] ??= {})[kind] ??= Score();
      // 나눠서 잴 때도 자료 전체의 줄을 같이 남겨요.
      final whole = source.split(' {').first;
      if (whole != source) {
        made.total ??= (scores['$whole 전체'] ??= {})[kind] ??= Score();
      }
      return made;
    }

    var done = 0;
    try {
      for (final line in File(list).readAsLinesSync()) {
        final p = line.split(';');
        if (p.length < 7 || (only != null && p[0] != only)) continue;
        if (limit > 0 && done >= limit) break;
        final audio = readAudio(File(p[3]), temp);
        if (audio == null) continue;
        done++;
        final (signal, rate) = audio;
        if (level != null) {
          final gain = math.pow(10, level / 20).toDouble();
          final random = math.Random(done);
          for (var i = 0; i < signal.length; i++) {
            // 마이크 자체의 잡음 (-75dB)은 같이 작아지지 않아요.
            signal[i] = signal[i] * gain + (random.nextDouble() - 0.5) * 0.0006;
          }
        }
        final warm = level == null ? null : slice(signal, rate, 0, 10);
        final interval = 60 / double.parse(p[4]);
        final beats = [for (final v in p[5].split(' ')) double.parse(v)];
        double beatTime(int k) => k < beats.length
            ? beats[k]
            : beats.last + (k - beats.length + 1) * interval;
        final segments = <Segment>[];
        var at = 0;
        for (final s in p[6].split(' ')) {
          if (s.isEmpty) continue;
          final colon = s.lastIndexOf(':');
          final chord = s.substring(0, colon);
          final length = int.parse(s.substring(colon + 1));
          final start = beatTime(at), end = beatTime(at + length);
          at += length;
          // 같은 코드가 이어지면 하나로.
          if (segments.isNotEmpty && segments.last.chord == chord) {
            segments[segments.length - 1] = Segment(
              chord,
              segments.last.start,
              end,
            );
          } else {
            segments.add(Segment(chord, start, end));
          }
        }
        // DRILL_BY 로 연주자(악기)나 갈래마다 따로 모아요.
        final source = switch (by) {
          'player' => '${p[0]} {${p[1]}}',
          'genre' => '${p[0]} {${p[2]}}',
          _ => p[0],
        };

        // 1, 3, 4. 두 코드가 번갈아 나오는 대목.
        for (var i = 0; i + 1 < segments.length;) {
          final a = segments[i], b = segments[i + 1];
          if (a.isRest ||
              b.isRest ||
              ChangeDrill.problem(a.chord, b.chord) != null) {
            i++;
            continue;
          }
          var j = i + 1;
          while (j + 1 < segments.length &&
              segments[j + 1].chord == segments[j - 1].chord) {
            j++;
          }
          final want = j - i;
          final part = slice(signal, rate, a.start - 0.1, segments[j].end);
          final natural = run(
            part,
            rate,
            a.chord,
            b.chord,
            fingering: fingering,
            warm: warm,
          );
          score(source, '1 이어진 연주').add(want, natural);
          if (debug && natural.changes != want && shownDebug++ < 40) {
            print(
              '${p[3].split('/').last} ${a.chord}/${b.chord} 바뀐 곳 '
              '${[for (var k = i + 1; k <= j; k++) (segments[k].start - a.start + 0.1).toStringAsFixed(2)].join(' ')} '
              '끝 ${(segments[j].end - a.start + 0.1).toStringAsFixed(2)} → '
              '${natural.changes}번: ${trace.join(' ')}',
            );
          }

          final wrong = swapped(b.chord, 'minor');
          if (wrong != 'N.C.' && ChangeDrill.problem(a.chord, wrong) == null) {
            score(source, '3 다른 코드 (장조↔단조)').add(
              0,
              run(part, rate, a.chord, wrong, fingering: fingering, warm: warm),
              second: true,
            );
          }
          final fifth = swapped(b.chord, 'fifth');
          if (fifth != 'N.C.' &&
              fifth != a.chord &&
              ChangeDrill.problem(a.chord, fifth) == null) {
            score(source, '3 다른 코드 (5도 위)').add(
              0,
              run(part, rate, a.chord, fifth, fingering: fingering, warm: warm),
              second: true,
            );
          }

          for (final seconds in const [0.6, 1.0, 1.5]) {
            if (a.end - a.start < seconds || b.end - b.start < seconds) {
              continue;
            }
            final n = (seconds * rate).round();
            final fade = (0.01 * rate).round();
            final joined = Float32List(n * 10);
            for (var k = 0; k < 10; k++) {
              final from = k.isEven ? a : b;
              final piece = slice(
                signal,
                rate,
                from.start - 0.03,
                from.start - 0.03 + seconds,
              );
              for (var x = 0; x < n && x < piece.length; x++) {
                final edge = math.min(x, n - 1 - x);
                joined[k * n + x] =
                    piece[x] * (edge < fade ? edge / fade : 1.0);
              }
            }
            score(source, '4 빠르게 ($seconds초마다)').add(
              9,
              run(
                joined,
                rate,
                a.chord,
                b.chord,
                fingering: fingering,
                warm: warm,
              ),
            );
          }
          i = j;
        }

        // 2. 코드 하나만 길게.
        for (var i = 0; i < segments.length; i++) {
          final a = segments[i];
          if (a.isRest || a.end - a.start < 3) continue;
          final partner = i + 1 < segments.length
              ? segments[i + 1]
              : (i > 0 ? segments[i - 1] : null);
          if (partner == null ||
              partner.isRest ||
              ChangeDrill.problem(a.chord, partner.chord) != null) {
            continue;
          }
          // 다음 코드를 미리 잡는 소리가 안 들어가게 끝을 조금 잘라요.
          final part = slice(signal, rate, a.start - 0.1, a.end - 0.25);
          score(source, '2 한 코드만').add(
            0,
            run(
              part,
              rate,
              a.chord,
              partner.chord,
              fingering: fingering,
              warm: warm,
            ),
          );
        }
      }
    } finally {
      temp.deleteSync(recursive: true);
    }

    final out = StringBuffer()
      ..writeln('녹음 $done개')
      ..writeln()
      ..writeln(
        '| 자료 / 경우 | 대목 | 딱 맞음 | 덜 셈 | 더 셈 | 바뀐 횟수 | 센 횟수 | '
        '그중 맞음 | 덜 울림 | 시작 못 함 |',
      )
      ..writeln(
        '| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |',
      );
    for (final source in scores.keys) {
      final kinds = scores[source]!.keys.toList()..sort();
      for (final kind in kinds) {
        out.writeln(scores[source]![kind]!.row('$source / $kind'));
      }
    }
    print(out);
    final file = env['DRILL_OUT'];
    if (file != null) File(file).writeAsStringSync(out.toString());
  }, timeout: Timeout.none);
}
