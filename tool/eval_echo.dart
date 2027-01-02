// 메트로놈 소리의 되울림으로 기기 지연을 재는 부분(lib/practice/dsp/click_echo.dart)을
// 실제 기타 녹음 위에서 재요.
//
//     cd ml && python practice_manifest.py > data/practice.csv
//     ECHO_LIST=ml/data/practice.csv dart run tool/eval_echo.dart
//         메트로놈 소리를 섞지 않아요 (이어폰을 쓴 것). 값을 찾으면 잘못 찾은 거예요.
//     ECHO_CLICK=-10    녹음의 평균 크기보다 10dB 작은 메트로놈 소리를 박마다 섞어요
//                       (스피커에서 나온 소리가 마이크로 들어간 것을 흉내).
//     ECHO_DELAY=0.18   그 소리가 0.18초 늦게 들어와요 (기본 0.18).
//     ECHO_ROOM=0.4     방 울림을 더해요: 메트로놈 소리 뒤에 0.4초에 걸쳐 잦아드는 울림이 붙어요
//                       (울림이 60dB 줄어드는 데 걸리는 시간. 작은 방 0.3~0.5초).
//     ECHO_DIRECT=6     바로 들어온 소리가 울림 전체보다 몇 dB 큰지 (기본 6. 스피커와 마이크가
//                       가까우면 크고, 멀면 0이나 그 아래).
//     ECHO_ONLY=idmt    자료 하나만 (guitarset, idmt)
//     ECHO_LIMIT=20     앞에서부터 20개만
//
// 섞은 소리는 합성음이에요 (방 울림도 잡음으로 만든 흉내예요). 실제 스피커·마이크를 거친
// 소리가 아니라서, 여기서 잘 나온다고 실제 기기에서 된다는 뜻은 아니에요.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:korean_chord_app/practice/dsp/click_echo.dart';

import 'eval_recordings.dart' show readAudio, tick;

/// web/practice.js 의 click()과 같은 소리를 [out]에 더해요.
void addClick(
  Float32List out,
  double rate, {
  required double at,
  required bool accent,
  required double gain,
}) {
  final start = (at * rate).round();
  final w = 2 * math.pi * (accent ? ClickEcho.accentHz : ClickEcho.normalHz);
  final length = (0.06 * rate).round();
  for (var i = math.max(0, start); i < start + length && i < out.length; i++) {
    final t = (i - start) / rate;
    final env = t < 0.002 ? t / 0.002 : math.exp(-(t - 0.002) * 170);
    out[i] += gain * (accent ? 5 / 3 : 1) * env * math.sin(w * t);
  }
}

/// 메트로놈 소리 한 번과 그 방 울림 (크기 1 기준). [rt60]초에 걸쳐 잦아드는 잡음을
/// 울림으로 쓰고, 바로 들어온 소리가 울림 전체보다 [direct]dB 커요.
Float32List roomClick(double rate, bool accent, double rt60, double direct) {
  final dry = Float32List((0.06 * rate).round());
  addClick(dry, rate, at: 0, accent: accent, gain: 1);
  final length = (math.min(rt60, 0.8) * rate).round();
  final before = (0.002 * rate).round(); // 첫 반사가 오기까지
  final tail = Float32List(before + length);
  final random = math.Random(3);
  var energy = 0.0;
  for (var k = 0; k < length; k++) {
    final v =
        (random.nextDouble() * 2 - 1) * math.exp(-6.91 * (k / rate) / rt60);
    tail[before + k] = v;
    energy += v * v;
  }
  final scale = math.sqrt(math.pow(10, -direct / 10) / energy);
  final out = Float32List(dry.length + tail.length);
  for (var i = 0; i < dry.length; i++) {
    final d = dry[i];
    if (d == 0) continue;
    out[i] += d;
    for (var k = before; k < tail.length; k++) {
      out[i + k] += d * tail[k] * scale;
    }
  }
  return out;
}

class Tally {
  var recordings = 0, found = 0, wrong = 0;
  var beats = 0, heard = 0;
  final firstAt = <int>[]; // 값을 처음 찾은 박
  final errors = <double>[]; // 찾은 값 - 실제 값 (초)
}

void main() {
  final env = Platform.environment;
  final list = env['ECHO_LIST'];
  if (list == null) {
    print('ECHO_LIST=목록.csv 를 정해 주세요 (맨 위 설명).');
    return;
  }
  final only = env['ECHO_ONLY'];
  final limit = int.tryParse(env['ECHO_LIMIT'] ?? '') ?? 0;
  final click = double.tryParse(env['ECHO_CLICK'] ?? '');
  final delay = double.tryParse(env['ECHO_DELAY'] ?? '') ?? 0.18;
  final room = double.tryParse(env['ECHO_ROOM'] ?? '');
  final direct = double.tryParse(env['ECHO_DIRECT'] ?? '') ?? 6;
  // 방 울림을 붙인 메트로놈 소리 (샘플 속도와 첫 박인지에 따라 한 번만 만들어요).
  final rooms = <(double, bool), Float32List>{};
  final temp = Directory.systemTemp.createTempSync('eval_echo');
  final tallies = <String, Tally>{};
  var done = 0;
  try {
    for (final line in File(list).readAsLinesSync()) {
      final p = line.split(';');
      if (p.length < 7 || (only != null && p[0] != only)) continue;
      if (limit > 0 && done >= limit) break;
      final audio = readAudio(File(p[3]), temp);
      if (audio == null) continue;
      done++;
      final signal = audio.$1, rate = audio.$2;
      final interval = 60 / double.parse(p[4]);
      final beats = [for (final v in p[5].split(' ')) double.parse(v)];
      if (click != null) {
        var sum = 0.0;
        for (final v in signal) {
          sum += v * v;
        }
        final rms = math.sqrt(sum / signal.length);
        final gain = rms * math.pow(10, click / 20);
        for (var b = 0; b < beats.length; b++) {
          final accent = b % 4 == 0;
          if (room == null) {
            addClick(
              signal,
              rate,
              at: beats[b] + delay,
              accent: accent,
              gain: gain,
            );
            continue;
          }
          final wave = rooms.putIfAbsent((
            rate,
            accent,
          ), () => roomClick(rate, accent, room, direct));
          final start = ((beats[b] + delay) * rate).round();
          for (var i = 0; i < wave.length && start + i < signal.length; i++) {
            if (start + i >= 0) signal[start + i] += gain * wave[i];
          }
        }
      }

      final echo = ClickEcho();
      var beat = 0, locks = 0;
      int? firstAt;
      var worst = 0.0;
      const n = 16384;
      final frame = Float32List(n);
      final end = signal.length / rate;
      for (var t = 0.0; t < end; t += tick) {
        while (beat < beats.length && beats[beat] <= t) {
          echo.beat(beats[beat], accent: beat % 4 == 0, interval: interval);
          beat++;
        }
        final last = (t * rate).round();
        for (var i = 0; i < n; i++) {
          final src = last - n + i;
          frame[i] = src >= 0 && src < signal.length ? signal[src] : 0;
        }
        echo.add(frame, t, rate);
        if (echo.locks > locks) {
          locks = echo.locks;
          firstAt ??= beat;
          final error = echo.delay! - delay;
          if (error.abs() > worst.abs()) worst = error;
        }
      }
      final (heard, of) = echo.heardOf;
      for (final key in ['${p[0]} 전체', '${p[0]} · ${p[2]}']) {
        final t = tallies.putIfAbsent(key, Tally.new);
        t.recordings++;
        t.beats += of;
        t.heard += heard;
        if (firstAt != null) {
          t.found++;
          t.firstAt.add(firstAt);
          t.errors.add(worst);
          if (click == null || worst.abs() > 0.005) t.wrong++;
        }
      }
      if (firstAt != null && (click == null || worst.abs() > 0.005)) {
        print(
          '잘못 찾음: ${p[3].split('/').last} '
          '${(echo.delay! * 1000).round()}ms ($firstAt번째 박에서)',
        );
      }
    }
  } finally {
    temp.deleteSync(recursive: true);
  }

  print(
    click == null
        ? '\n메트로놈 소리 없음 (값을 찾으면 안 돼요)'
        : '\n메트로놈 소리: 녹음 평균 크기 ${click >= 0 ? '+' : ''}${click}dB, '
              '${(delay * 1000).round()}ms 늦게',
  );
  print('\n| 묶음 | 녹음 | 값을 찾음 | 틀린 값 | 처음 찾은 박 (가운데값) | 가장 크게 틀린 것 (ms) |');
  print('| --- | --- | --- | --- | --- | --- |');
  for (final key in tallies.keys.toList()..sort()) {
    final t = tallies[key]!;
    t.firstAt.sort();
    final worst = t.errors.isEmpty
        ? '-'
        : (t.errors.map((e) => e.abs()).reduce(math.max) * 1000)
              .toStringAsFixed(1);
    print(
      '| $key | ${t.recordings} | ${t.found} | ${t.wrong} '
      '| ${t.firstAt.isEmpty ? '-' : t.firstAt[t.firstAt.length ~/ 2]} '
      '| $worst |',
    );
  }
}
