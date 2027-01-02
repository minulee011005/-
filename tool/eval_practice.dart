// 실제 녹음을 연습 화면의 코드(PracticeController)에 처음부터 끝까지 흘려 넣어서,
// 제대로 친 연주를 앱이 어떻게 평가하는지 봐요. 모델만 따로 재는 것이 아니라
// 박마다 칸이 넘어가는 것, 칸마다 소리를 모으는 것, 박자·코드 바꾸기·코치의 말까지 한꺼번에.
//
//     cd ml && python practice_manifest.py > data/practice.csv
//     PRACTICE_LIST=ml/data/practice.csv flutter test tool/eval_practice.dart
//     PRACTICE_ONLY=idmt        자료 하나만 (guitarset, idmt)
//     PRACTICE_FINGERING=1      앱의 운지 사전대로 판정 (기본은 구성음으로만. 녹음한 사람이
//                               어떤 운지로 쳤는지 적혀 있지 않아서요)
//     PRACTICE_OUT=파일.md       표를 파일로도 저장
//     PRACTICE_FOLLOW=1         "소리로 따라가기"를 켜고, 앱이 있는 칸이 실제 칸과 얼마나 맞는지 재요.
//     PRACTICE_GAP=0.5          코드가 바뀔 때마다 그 뒤 0.5박의 소리를 지워요 (손을 옮기느라 첫 박을
//                               못 치고 늦게 친 연주를 흉내). "늦게 바꿈"이 높게 나와야 해요.
//     PRACTICE_GAP_RING=1       지우는 대신 바뀌기 직전의 소리를 거꾸로 돌려 절반 크기로 채워요
//                               (손은 늦게 옮겼는데 앞 코드가 계속 울리고 있는 연주를 흉내).
//                               이어 붙인 자리에서 소리가 갑자기 절반이 되고, 거꾸로 돌린 스트로크는
//                               점점 커지다 뚝 끊겨서, 진짜 울림에는 없는 "친 것 같은 소리"가 섞여요.
//     PRACTICE_GAP_RING=2       바뀌기 직전 0.12초의 소리를 잘게 잘라 겹쳐 이어서, 새로 친 것 없이
//                               앞 코드가 잦아들며 울리는 소리로 채워요 (이어 붙인 자리도 부드럽게).
//     PRACTICE_GAP_BEFORE=0.5   바뀌기 전 0.5박의 소리도 지워요. 녹음한 사람이 새 코드를 미리
//                               잡고 친 곳은 "늦게 친 연주"가 아니라서, 그런 곳을 빼고 재려고요.
//     PRACTICE_DELAY=0.15       소리가 전부 0.15초 늦게 들어와요 (기기가 알려 주지 않는 지연.
//                               블루투스 이어폰 같은 것). 앱이 이만큼을 스스로 찾아서 빼야 해요.
//     PRACTICE_REPORTED=1       그 지연을 기기가 알려 줘요 (또는 사용자가 박자 보정을 해 둔 것).
//     PRACTICE_CLICK=-10        메트로놈 소리가 스피커에서 마이크로 되돌아와요 (녹음의 평균 크기보다
//                               10dB 작게, 지연만큼 늦게). 앱이 이 소리로 지연을 스스로 재야 해요.
//                               깨끗한 합성음이라 실제 스피커·마이크에서 되는지는 알 수 없어요.
//     PRACTICE_SWAP=minor       악보에 일부러 다른 코드를 적어요 (minor, relative, fifth).
//                               친 소리는 그대로니까 "맞음"이 나오면 안 돼요.
//     PRACTICE_STRUMS=ml/data/onsets.csv
//                               실제로 친 시각이 적혀 있는 녹음(GuitarSet)에서는, 코드가 바뀐 곳마다
//                               "실제로 제때 쳤는지"로 갈라서 앱의 "늦게 바꿈"을 따로 세요
//                               (목록은 ml/onset_manifest.py 가 만들어요). 전문 연주자도 일부러
//                               늦게 들어가는 곳이 있어서, 이걸로 갈라야 진짜 오경보를 알 수 있어요.
//
// 나쁜 마이크·방 흉내 (녹음 전체를 망가뜨린 다음 흘려 넣어요. 여러 개를 같이 써도 돼요):
//     PRACTICE_ROOM=0.5         방이 울려요 (0.5초에 걸쳐 잦아드는 울림).
//     PRACTICE_ROOM_DIRECT=0    바로 온 소리가 울림 전체보다 몇 dB 큰지 (기본 0).
//     PRACTICE_HP=300           300Hz 아래가 약한 마이크 (휴대폰 마이크는 낮은 소리를 잘 못 받아요).
//     PRACTICE_LP=3400          3400Hz 위가 없는 마이크 (블루투스 이어폰 마이크).
//     PRACTICE_NOISE=20         흰 잡음. 녹음의 평균 크기보다 20dB 작게.
//     PRACTICE_NOISE_PINK=1     잡음을 낮은 쪽이 센 잡음으로 (방 안의 웅웅거림에 더 가까워요).
//     PRACTICE_AGC=1            기기가 소리 크기를 스스로 맞춰요 (조용해지면 키우고, 커지면 줄여요.
//                               앱은 꺼 달라고 하지만 안 꺼 주는 기기가 있어요).
//     PRACTICE_CLIP=12          너무 크게 들어와서 찢어져요 (가장 큰 값보다 12dB 아래에서 잘라요).
//     PRACTICE_LEVEL=-30        전체가 30dB 작게 들어와요.
//     PRACTICE_FLOOR=-70        마이크 자체의 잡음: 크기가 정해져 있는 흰 잡음 (-70dB, 1이 가장 큰 소리)이
//                               녹음이 시작하기 전부터 끝까지 계속 들려요. PRACTICE_LEVEL 과 달리
//                               같이 작아지지 않아요 (소리를 작게 받는 마이크일수록 잡음이 도드라져요).
//     PRACTICE_RATE=48000       녹음을 이 샘플레이트로 바꿔서 넣어요 (휴대폰은 보통 48000Hz,
//                               블루투스 이어폰 마이크를 쓰면 16000Hz나 24000Hz가 되기도 해요).
// 전부 계산으로 만든 흉내예요. 여기서 버틴다고 실제 휴대폰에서 괜찮다는 뜻은 아니에요.
//
// 화면 코드를 쓰기 때문에 dart run 이 아니라 flutter test 로 돌려요.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/audio/practice_audio_base.dart';
import 'package:korean_chord_app/practice/chord_judge.dart';
import 'package:korean_chord_app/practice/chord_tones.dart';
import 'package:korean_chord_app/practice/practice_coach.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/practice/practice_timeline.dart';

import 'eval_recordings.dart' show readAudio, tick;

/// 녹음을 마이크 소리처럼 내주는 가짜 소리 장치.
class FileAudio implements PracticeAudio {
  FileAudio(this.signal, this.rate, this.offset);

  /// 녹음과 그 샘플레이트. [offset]: 앱의 시각 0초가 녹음의 몇 초인지 (예비박 때문에 음수).
  final Float32List signal;
  final double rate, offset;
  void Function(int beat, double time)? onBeat;
  double now = 0;

  @override
  bool get canPlaySound => true;
  @override
  bool get canListen => true;

  /// 기기가 알려 주는 스피커 지연 (초).
  double reported = 0;
  @override
  double get outputLatency => reported;
  @override
  void start({
    required double bpm,
    required int beatsPerBar,
    required bool sound,
    required void Function(int beat, double time) onBeat,
  }) => this.onBeat = onBeat;
  @override
  void setBpm(double bpm) {}
  @override
  void setBeatsPerBar(int beatsPerBar) {}
  @override
  void setSound(bool on) {}
  @override
  void stop() => onBeat = null;
  @override
  Future<MicStatus> startMic() async => MicStatus.ok;
  @override
  void stopMic() {}

  /// 마이크 자체의 잡음 (되풀이해서 써요). 없으면 null.
  Float32List? floorNoise;

  /// 마이크로 되돌아온 메트로놈 소리: 크기(진폭, 0이면 안 들려요)와 늦게 들어오는 정도(초).
  double clickGain = 0, clickDelay = 0;

  /// 메트로놈이 울린 박들 (앱의 시각, 첫 박인지).
  final clicks = <(double, bool)>[];

  void click(double time, bool accent) {
    clicks.add((time, accent));
    if (clicks.length > 8) clicks.removeAt(0);
  }

  @override
  AudioFrame? read() {
    const n = 16384;
    final end = ((now + offset) * rate).round();
    final window = Float32List(n);
    for (var i = 0; i < n; i++) {
      final src = end - n + i;
      if (src >= 0 && src < signal.length) window[i] = signal[src];
    }
    final hiss = floorNoise;
    if (hiss != null) {
      for (var i = 0; i < n; i++) {
        window[i] += hiss[(end - n + i) % hiss.length];
      }
    }
    if (clickGain > 0) {
      // web/practice.js 의 click()과 같은 소리.
      final length = (0.06 * rate).round();
      for (final (time, accent) in clicks) {
        final start = ((time + clickDelay + offset) * rate).round() - (end - n);
        final w = 2 * math.pi * (accent ? 3520 : 2637) / rate;
        for (var i = math.max(0, start); i < start + length && i < n; i++) {
          final t = (i - start) / rate;
          final env = t < 0.002 ? t / 0.002 : math.exp(-(t - 0.002) * 170);
          window[i] +=
              clickGain *
              (accent ? 5 / 3 : 1) *
              env *
              math.sin(w * (i - start));
        }
      }
    }
    return AudioFrame(window, now, rate);
  }
}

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

/// 악보에 일부러 다른 코드를 적어요 (친 소리는 그대로). 그러면 "맞음"이 나오면 안 돼요.
/// [kind]: minor (C ↔ Cm), relative (C ↔ Am), fifth (C → G).
/// 장조·단조 코드만 바꾸고, 나머지 칸은 쉬는 칸으로 둬서 세지 않아요.
String swapped(String chord, String kind) {
  final m = RegExp(r'^([A-G])([#b]?)(m?)$').firstMatch(chord);
  if (m == null) return 'N.C.';
  const base = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11};
  final root =
      base[m[1]]! +
      (m[2] == '#'
          ? 1
          : m[2] == 'b'
          ? 11
          : 0);
  final minor = m[3] == 'm';
  String name(int pc, bool min) => '${_names[pc % 12]}${min ? 'm' : ''}';
  return switch (kind) {
    'minor' => name(root, !minor),
    'relative' => minor ? name(root + 3, false) : name(root + 9, true),
    'fifth' => name(root + 7, minor),
    _ => throw ArgumentError('PRACTICE_SWAP 은 minor, relative, fifth 가운데 하나'),
  };
}

class Tally {
  var recordings = 0;

  /// "맞음"이 아니었던 칸에서: 빠진 음만 / 없는 음만 / 둘 다.
  var missingOnly = 0, foreignOnly = 0, both = 0;

  /// 코드에 없는 음이 어디서 왔는지: 앞 칸 코드의 음 / 다음 칸 코드의 음 / 둘 다 아님.
  var fromBefore = 0, fromNext = 0, fromElsewhere = 0;
  var steps = 0, good = 0, close = 0, wrong = 0, unheard = 0;
  var strums = 0, onTime = 0, between = 0;
  var starts = 0, lateStarts = 0;

  /// 실제로 친 시각으로 가른 것: [제때 친 곳, 16분음표 앞에서만 친 곳, 늦게 친 곳] 의 수와,
  /// 그 가운데 앱이 "늦게 바꿈"이라고 한 수.
  final truth = [0, 0, 0], truthFlagged = [0, 0, 0];
  var lower = 0, raise = 0, hold = 0, none = 0;

  /// "낮추세요"의 까닭: 코드 맞은 비율이 낮아서 / 정박 비율이 낮아서.
  var lowerForChords = 0, lowerForTiming = 0;
  final rates = <double>[];

  // 소리로 따라가기: 앱이 실제 칸에 있던 시간 / 잰 시간, 끝까지 따라간 녹음 수.
  var onStep = 0.0, followed = 0.0;
  var kept = 0;

  /// 메트로놈 되울림으로 기기 지연을 (5ms 안쪽으로) 찾은 녹음 수.
  var echoFound = 0;

  /// 코드가 바뀌는 곳마다, 앱이 넘어간 때 - 실제로 바뀐 때 (초). 끝내 안 넘어갔으면 무한대.
  final moves = <double>[];
}

/// [samples]의 [from]~[to]를, [from] 바로 앞 0.12초의 소리가 잦아들며 계속 울리는 것으로
/// 바꿔요. 그 0.12초에서 0.08초짜리 조각을 아무 데서나 떼어 절반씩 겹쳐 이어 붙여요.
void sustained(
  Float32List samples,
  int from,
  int to,
  double rate,
  math.Random random,
) {
  final grain = (0.08 * rate).round(), source = (0.12 * rate).round();
  final fade = (0.01 * rate).round();
  if (to > samples.length) to = samples.length;
  if (from - source - fade < 0 || to <= from) return;
  // 이어 붙일 자리보다 조금 앞에서부터 만들어서, 원래 소리에서 부드럽게 넘어가요.
  final begin = from - fade;
  final made = Float64List(to - begin);
  for (var start = -grain ~/ 2; start < made.length; start += grain ~/ 2) {
    final take = from - source + random.nextInt(source - grain);
    for (var k = 0; k < grain; k++) {
      final at = start + k;
      if (at < 0 || at >= made.length) continue;
      final window = 0.5 - 0.5 * math.cos(2 * math.pi * (k + 0.5) / grain);
      made[at] += samples[take + k] * window;
    }
  }
  for (var k = 0; k < made.length; k++) {
    // 기타 코드는 0.5초쯤에 절반 크기로 잦아들어요.
    final decay = math.pow(0.5, (k - fade) / (0.5 * rate));
    final mix = k < fade ? k / fade : 1.0;
    samples[begin + k] =
        samples[begin + k] * (1 - mix) +
        made[k] * mix * (k < fade ? 1.0 : decay);
  }
}

/// 나쁜 마이크·방을 흉내 내서 [samples]를 망가뜨려요 (맨 위 설명의 PRACTICE_ROOM … PRACTICE_LEVEL).
void degrade(
  Float32List samples,
  double rate,
  Map<String, String> env,
  math.Random random,
) {
  double? number(String key) => double.tryParse(env[key] ?? '');
  double rms() {
    var sum = 0.0;
    for (final v in samples) {
      sum += v * v;
    }
    return math.sqrt(sum / math.max(1, samples.length));
  }

  final room = number('PRACTICE_ROOM');
  if (room != null && room > 0) {
    // 드문드문 놓은 ±1 (1초에 1000개)이 잦아드는 울림. 다 채운 잡음보다 훨씬 빨리 계산돼요.
    final direct = number('PRACTICE_ROOM_DIRECT') ?? 0;
    final length = (room * rate).round();
    final taps = <(int, double)>[];
    var energy = 0.0;
    for (var k = 0; k < (room * 1000).round(); k++) {
      final at = (0.003 * rate).round() + random.nextInt(length);
      final g =
          (random.nextBool() ? 1.0 : -1.0) * math.exp(-6.91 * at / length);
      taps.add((at, g));
      energy += g * g;
    }
    final scale = math.sqrt(math.pow(10, -direct / 10) / energy);
    final dry = Float32List.fromList(samples);
    for (final (at, g) in taps) {
      final gain = g * scale;
      for (var i = at; i < samples.length; i++) {
        samples[i] += gain * dry[i - at];
      }
    }
  }
  // 2차 거름 (버터워스).
  void biquad(double cutoff, {required bool high}) {
    final w = 2 * math.pi * cutoff / rate;
    final alpha = math.sin(w) / math.sqrt2, c = math.cos(w);
    final a0 = 1 + alpha;
    final b1 = (high ? -(1 + c) : 1 - c) / a0;
    final b0 = (high ? 1 + c : 1 - c) / 2 / a0;
    final a1 = -2 * c / a0, a2 = (1 - alpha) / a0;
    var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
    for (var i = 0; i < samples.length; i++) {
      final x = samples[i];
      final y = b0 * x + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2;
      x2 = x1;
      x1 = x;
      y2 = y1;
      y1 = y;
      samples[i] = y;
    }
  }

  final hp = number('PRACTICE_HP'), lp = number('PRACTICE_LP');
  if (hp != null) biquad(hp, high: true);
  if (lp != null) biquad(lp, high: false);
  final noise = number('PRACTICE_NOISE');
  if (noise != null) {
    final made = Float64List(samples.length);
    final pink = env['PRACTICE_NOISE_PINK'] == '1';
    var b0 = 0.0, b1 = 0.0, b2 = 0.0, sum = 0.0;
    for (var i = 0; i < made.length; i++) {
      // 균등한 난수 12개의 합 = 거의 정규분포.
      var white = -6.0;
      for (var k = 0; k < 12; k++) {
        white += random.nextDouble();
      }
      if (pink) {
        // 폴 켈렛의 간단한 거름: 높이가 두 배가 될 때마다 3dB씩 약해져요.
        b0 = 0.99765 * b0 + white * 0.0990460;
        b1 = 0.96300 * b1 + white * 0.2965164;
        b2 = 0.57000 * b2 + white * 1.0526913;
        white = b0 + b1 + b2 + white * 0.1848;
      }
      made[i] = white;
      sum += white * white;
    }
    final gain =
        rms() * math.pow(10, -noise / 20) / math.sqrt(sum / made.length);
    for (var i = 0; i < made.length; i++) {
      samples[i] += gain * made[i];
    }
  }
  if (env['PRACTICE_AGC'] == '1') {
    // 크기를 따라가는 값: 커질 때는 0.01초, 작아질 때는 0.5초에 걸쳐. 그 값이 목표(전체 평균)가
    // 되게 키우거나 줄여요. 많이 키워도 30dB까지.
    final target = rms();
    final up = 1 - math.exp(-1 / (0.01 * rate));
    final down = 1 - math.exp(-1 / (0.5 * rate));
    var level = target;
    for (var i = 0; i < samples.length; i++) {
      final v = samples[i].abs() * 1.4;
      level += (v - level) * (v > level ? up : down);
      samples[i] *= math.min(target / math.max(level, 1e-9), 31.6);
    }
  }
  final clip = number('PRACTICE_CLIP');
  if (clip != null) {
    var peak = 0.0;
    for (final v in samples) {
      peak = math.max(peak, v.abs());
    }
    final top = peak * math.pow(10, -clip / 20);
    for (var i = 0; i < samples.length; i++) {
      samples[i] = samples[i].clamp(-top, top).toDouble();
    }
  }
  final level = number('PRACTICE_LEVEL');
  if (level != null) {
    final gain = math.pow(10, level / 20);
    for (var i = 0; i < samples.length; i++) {
      samples[i] *= gain;
    }
  }
}

/// [samples]([from]Hz)를 [to]Hz로 바꿔요 (창을 씌운 sinc 보간. 낮출 때는 새 절반 높이 위를 걸러요).
Float32List resampled(Float32List samples, double from, double to) {
  if (from == to) return samples;
  final step = from / to;
  final scale = math.min(1.0, to / from);
  final half = 16 / scale;
  final out = Float32List((samples.length / step).floor());
  for (var i = 0; i < out.length; i++) {
    final t = i * step;
    final a = math.max(0, (t - half).ceil());
    final b = math.min(samples.length - 1, (t + half).floor());
    var sum = 0.0;
    for (var n = a; n <= b; n++) {
      final x = (t - n) * scale;
      final sinc = x.abs() < 1e-9 ? 1.0 : math.sin(math.pi * x) / (math.pi * x);
      final window = 0.5 + 0.5 * math.cos(math.pi * (t - n) / half);
      sum += samples[n] * sinc * window;
    }
    out[i] = sum * scale;
  }
  return out;
}

String pct(num a, num b) => b == 0 ? '-' : (a / b).toStringAsFixed(3);

void main() {
  test('실제 녹음을 연습 화면에 흘려 넣기', () async {
    final env = Platform.environment;
    final list = env['PRACTICE_LIST'];
    if (list == null) {
      print('PRACTICE_LIST=목록.csv 를 정해 주세요 (맨 위 설명).');
      return;
    }
    final only = env['PRACTICE_ONLY'];
    final fingering = env['PRACTICE_FINGERING'] == '1';
    final limit = int.tryParse(env['PRACTICE_LIMIT'] ?? '') ?? 0;
    final swap = env['PRACTICE_SWAP'];
    final follow = env['PRACTICE_FOLLOW'] == '1';
    final gap = double.tryParse(env['PRACTICE_GAP'] ?? '') ?? 0;
    final gapBefore = double.tryParse(env['PRACTICE_GAP_BEFORE'] ?? '') ?? 0;
    final ring = env['PRACTICE_GAP_RING'] == '1';
    final sustain = env['PRACTICE_GAP_RING'] == '2';
    final delay = double.tryParse(env['PRACTICE_DELAY'] ?? '') ?? 0;
    final reported = env['PRACTICE_REPORTED'] == '1';
    final click = double.tryParse(env['PRACTICE_CLICK'] ?? '');
    final rateTo = double.tryParse(env['PRACTICE_RATE'] ?? '');
    final floorDb = double.tryParse(env['PRACTICE_FLOOR'] ?? '');
    Float32List? hiss;
    if (floorDb != null) {
      final random = math.Random(7);
      final gain = math.pow(10, floorDb / 20);
      hiss = Float32List(1 << 18);
      for (var i = 0; i < hiss.length; i++) {
        var white = -6.0;
        for (var k = 0; k < 12; k++) {
          white += random.nextDouble();
        }
        hiss[i] = gain * white;
      }
    }
    // 녹음 파일마다 실제로 친 시각 (적혀 있는 것만).
    final strums = <String, List<double>>{};
    final strumList = env['PRACTICE_STRUMS'];
    if (strumList != null) {
      for (final line in File(strumList).readAsLinesSync()) {
        final f = line.split(';');
        if (f.length < 5) continue;
        strums[f[1]] = [
          for (final v in f[4].split(' '))
            if (v.isNotEmpty) double.parse(v),
        ];
      }
    }
    final temp = Directory.systemTemp.createTempSync('eval_practice');
    final tallies = <String, Tally>{};
    var done = 0;
    try {
      for (final line in File(list).readAsLinesSync()) {
        final p = line.split(';');
        if (p.length < 7 || (only != null && p[0] != only)) continue;
        if (limit > 0 && done >= limit) break;
        var audio = readAudio(File(p[3]), temp);
        if (audio == null) continue;
        if (rateTo != null) {
          audio = (resampled(audio.$1, audio.$2, rateTo), rateTo);
        }
        done++;
        final bpm = double.parse(p[4]);
        final interval = 60 / bpm;
        final beats = [for (final v in p[5].split(' ')) double.parse(v)];
        final steps = <PracticeStep>[];
        for (final s in p[6].split(' ')) {
          final at = s.lastIndexOf(':');
          steps.add(
            PracticeStep(
              steps.length,
              swap == null
                  ? s.substring(0, at)
                  : swapped(s.substring(0, at), swap),
              beats: int.parse(s.substring(at + 1)),
            ),
          );
        }
        if (gap > 0) {
          // 코드가 바뀌는 박부터 [gap]박 동안의 소리를 지워요.
          final samples = audio.$1;
          var at = 0;
          for (var i = 0; i < steps.length; i++) {
            if (i > 0 &&
                at < beats.length &&
                !steps[i].isRest &&
                !steps[i - 1].isRest &&
                steps[i].chord != steps[i - 1].chord) {
              final from =
                  ((beats[at] - 0.03 - gapBefore * interval) * audio.$2)
                      .round();
              final to = ((beats[at] - 0.03 + gap * interval) * audio.$2)
                  .round();
              if (sustain) {
                sustained(
                  samples,
                  from,
                  to,
                  audio.$2,
                  math.Random(done * 1000 + i),
                );
                at += steps[i].beats ?? 4;
                continue;
              }
              for (
                var k = from < 0 ? 0 : from;
                k < to && k < samples.length;
                k++
              ) {
                // 지우거나, 바뀌기 직전의 소리를 거꾸로 돌려 채워요 (새로 친 것 없이
                // 앞 코드가 계속 울리는 것처럼).
                final mirror = 2 * from - 1 - k;
                samples[k] = ring && mirror >= 0 ? samples[mirror] * 0.5 : 0;
              }
            }
            at += steps[i].beats ?? 4;
          }
        }
        degrade(audio.$1, audio.$2, env, math.Random(done));
        // 앱은 한 마디(4박) 예비박을 세고 시작해요. 녹음의 첫 박이 앱의 4번째 박이 되게 맞춰요.
        const countIn = 4;
        final lead = countIn * interval + 0.2;
        final device = FileAudio(
          audio.$1,
          audio.$2,
          beats.first - lead - delay,
        );
        if (reported) device.reported = delay;
        device.floorNoise = hiss;
        if (click != null) {
          var sum = 0.0;
          for (final v in audio.$1) {
            sum += v * v;
          }
          device
            ..clickGain =
                math.sqrt(sum / audio.$1.length) * math.pow(10, click / 20)
            ..clickDelay = delay;
        }
        double beatTime(int k) {
          final i = k - countIn;
          if (i < 0) return lead + i * interval;
          if (i < beats.length) return beats[i] - beats.first + lead;
          return beats.last -
              beats.first +
              lead +
              (i - beats.length + 1) * interval;
        }

        final c = PracticeController(audio: device, steps: steps, bpm: bpm)
          ..useFingering = fingering
          ..setFollowBySound(follow);
        await c.setMic(true);
        c.start();
        var beat = 0;
        final end = beatTime(countIn + beats.length + 2);

        // 칸마다 실제로 시작하는 때 (앱의 시각).
        final starts = <double>[];
        var at = countIn;
        for (final s in steps) {
          starts.add(beatTime(at));
          at += s.beats ?? 4;
        }
        final last = beatTime(at);
        int trueStep(double t) {
          var i = 0;
          while (i + 1 < starts.length && starts[i + 1] <= t) {
            i++;
          }
          return i;
        }

        // 앱이 그 칸에 처음 들어간 때.
        final reached = <int, double>{};
        var onStep = 0.0, followed = 0.0;
        for (var t = 0.0; t <= end && c.running; t += tick) {
          while (beatTime(beat) <= t) {
            device.click(beatTime(beat), beat % 4 == 0);
            device.onBeat?.call(beat, beatTime(beat));
            beat++;
          }
          device.now = t;
          c.listenNow();
          if (follow && c.running && t >= starts.first && t < last) {
            reached.putIfAbsent(c.step, () => t);
            followed += tick;
            if (c.step == trueStep(t)) onStep += tick;
          }
        }
        final finished = !c.running;
        if (c.running) c.stop();
        final echoFound = click != null && (c.latency - delay).abs() <= 0.005;
        if (click == null && !reported && c.latency != 0) {
          print(
            '  없는 되울림을 잡음: ${p[3].split('/').last} '
            '(보정 ${(c.latency * 1000).round()}ms)',
          );
        }
        if (click != null && !echoFound) {
          print(
            '  지연을 못 찾음: ${p[3].split('/').last} (${bpm.round()} BPM, '
            '메트로놈 크기 ${device.clickGain.toStringAsFixed(4)}, '
            '보정 ${(c.latency * 1000).round()}ms)',
          );
        }

        final record = PracticeHistory().addRun('녹음', c);
        final advice = record == null ? null : CoachAdvice.forSession(record);
        for (final key in [
          '${p[0]} 전체',
          '${p[0]} · ${p[1]}',
          '${p[0]} · ${p[2]}',
        ]) {
          final t = tallies.putIfAbsent(key, Tally.new);
          t.recordings++;
          if (echoFound) t.echoFound++;
          if (follow) {
            t.onStep += onStep;
            t.followed += followed;
            if (finished) t.kept++;
            for (var i = 1; i < steps.length; i++) {
              if (steps[i].isRest ||
                  steps[i - 1].isRest ||
                  steps[i].chord == steps[i - 1].chord) {
                continue;
              }
              final when = reached[i];
              t.moves.add(when == null ? double.infinity : when - starts[i]);
            }
          }
          for (final e in c.results.entries) {
            final verdict = e.value.chord?.verdict;
            if (steps[e.key].isRest || verdict == null) continue;
            t.steps++;
            final j = e.value.chord!;
            if (verdict == ChordVerdict.close ||
                verdict == ChordVerdict.wrong) {
              if (j.missing.isNotEmpty && j.foreign.isNotEmpty) {
                t.both++;
              } else if (j.missing.isNotEmpty) {
                t.missingOnly++;
              } else if (j.foreign.isNotEmpty) {
                t.foreignOnly++;
              }
              Set<int> tonesAt(int i) => i < 0 || i >= steps.length
                  ? const {}
                  : (ChordTones.expected(steps[i].chord)?.allowed ?? const {});
              for (final pc in j.foreign) {
                if (tonesAt(e.key - 1).contains(pc)) {
                  t.fromBefore++;
                } else if (tonesAt(e.key + 1).contains(pc)) {
                  t.fromNext++;
                } else {
                  t.fromElsewhere++;
                }
              }
            }
            switch (verdict) {
              case ChordVerdict.good:
                t.good++;
              case ChordVerdict.close:
                t.close++;
              case ChordVerdict.wrong:
                t.wrong++;
              case ChordVerdict.silent || ChordVerdict.unsure:
                t.unheard++;
            }
          }
          // 실제로 친 시각이 적혀 있으면, 코드가 바뀐 곳을 셋으로 갈라요.
          final real = gap > 0 ? null : strums[p[3]];
          if (real != null) {
            final window = PracticeController.lateStartWindow(interval);
            var at = 0;
            for (var i = 0; i < steps.length; i++) {
              if (i > 0 &&
                  at < beats.length &&
                  !steps[i].isRest &&
                  !steps[i - 1].isRest &&
                  steps[i].chord != steps[i - 1].chord) {
                final change = beats[at];
                bool any(double from, double to) =>
                    real.any((h) => h >= change + from && h <= change + to);
                final kind = any(-interval * 0.125, window)
                    ? 0
                    : any(-interval * 0.25, -interval * 0.125)
                    ? 1
                    : 2;
                t.truth[kind]++;
                if (c.results[i]?.lateStart == true) t.truthFlagged[kind]++;
              }
              at += steps[i].beats ?? 4;
            }
          }
          final s = PracticeSummary.of(c.results.values);
          t.strums += s.strums;
          t.onTime += s.onTimeStrums;
          t.between += s.betweenStrums;
          t.starts += s.starts;
          t.lateStarts += s.lateStarts;
          if (s.strums >= 8) t.rates.add(s.onTimeStrums / s.strums);
          final suggested = advice?.suggestedBpm;
          if (advice == null) {
            t.none++;
          } else if (suggested != null && suggested < bpm) {
            t.lower++;
            final rate = record!.chordRate;
            if (rate != null && rate < CoachAdvice.lowerChordRate) {
              t.lowerForChords++;
            } else {
              t.lowerForTiming++;
            }
          } else if (suggested != null && suggested > bpm) {
            t.raise++;
          } else {
            t.hold++;
          }
        }
        if (done % 50 == 0) print('  $done개 녹음');
      }
    } finally {
      temp.deleteSync(recursive: true);
    }

    final out = StringBuffer()
      ..writeln('운지 판정: ${fingering ? '앱의 운지 사전대로' : '구성음으로만'}')
      ..writeln(
        swap == null ? '' : '악보에 일부러 다른 코드를 적음 ($swap): "맞음"이 낮을수록 좋아요\n',
      )
      ..writeln(
        '| 묶음 | 녹음 | 판정한 칸 | 맞음 | 비슷 | 다름 | 못 들음 '
        '| 정박 (눈금 가까이 친 것 중) | 박 사이 | 늦게 바꿈 '
        '| 코치: 낮추세요 | (코드 때문 | 박자 때문) | 그대로 | 올려요 |',
      )
      ..writeln(
        '| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |',
      );
    final keys = tallies.keys.toList()..sort();
    for (final k in keys) {
      final t = tallies[k]!;
      out.writeln(
        '| $k | ${t.recordings} | ${t.steps} | ${pct(t.good, t.steps)} '
        '| ${pct(t.close, t.steps)} | ${pct(t.wrong, t.steps)} '
        '| ${pct(t.unheard, t.steps)} | ${pct(t.onTime, t.strums)} '
        '| ${pct(t.between, t.strums + t.between)} '
        '| ${pct(t.lateStarts, t.starts)} | ${pct(t.lower, t.recordings)} '
        '| ${pct(t.lowerForChords, t.recordings)} '
        '| ${pct(t.lowerForTiming, t.recordings)} '
        '| ${pct(t.hold + t.none, t.recordings)} | ${pct(t.raise, t.recordings)} |',
      );
    }
    out
      ..writeln('\n"맞음"이 아니었던 칸의 까닭 (판정한 칸 가운데 비율)\n')
      ..writeln(
        '| 묶음 | 들려야 하는 음이 빠짐 | 코드에 없는 음이 들림 | 둘 다 '
        '| 없는 음: 앞 칸 코드의 음 | 다음 칸 코드의 음 | 어느 쪽도 아님 |',
      )
      ..writeln('| --- | --- | --- | --- | --- | --- | --- |');
    for (final k in keys) {
      final t = tallies[k]!;
      final foreign = t.fromBefore + t.fromNext + t.fromElsewhere;
      out.writeln(
        '| $k | ${pct(t.missingOnly, t.steps)} | ${pct(t.foreignOnly, t.steps)} '
        '| ${pct(t.both, t.steps)} | ${pct(t.fromBefore, foreign)} '
        '| ${pct(t.fromNext, foreign)} | ${pct(t.fromElsewhere, foreign)} |',
      );
    }
    if (strums.isNotEmpty && gap == 0) {
      out
        ..writeln(
          '\n"늦게 바꿈"을 실제로 친 시각으로 갈라 본 것 (코드가 바뀐 곳마다. '
          '제때: 첫 박의 8분의 1박 앞 ~ "제때"의 끝 사이에 친 것이 있음)\n',
        )
        ..writeln(
          '| 묶음 | 실제로 제때 친 곳 | 그 가운데 앱이 "늦게 바꿈" '
          '| 16분음표 앞에서만 친 곳 | 그 가운데 "늦게 바꿈" '
          '| 실제로 늦게 친 곳 | 그 가운데 "늦게 바꿈" |',
        )
        ..writeln('| --- | --- | --- | --- | --- | --- | --- |');
      for (final k in keys) {
        final t = tallies[k]!;
        if (t.truth.every((n) => n == 0)) continue;
        out.writeln(
          '| $k | ${t.truth[0]} | ${pct(t.truthFlagged[0], t.truth[0])} '
          '| ${t.truth[1]} | ${pct(t.truthFlagged[1], t.truth[1])} '
          '| ${t.truth[2]} | ${pct(t.truthFlagged[2], t.truth[2])} |',
        );
      }
    }
    if (click != null) {
      out
        ..writeln(
          '\n메트로놈 되울림으로 기기 지연 찾기 (녹음 평균 크기 ${click}dB의 합성음, '
          '${(delay * 1000).round()}ms 늦게)\n',
        )
        ..writeln('| 묶음 | 녹음 | 5ms 안쪽으로 찾음 |')
        ..writeln('| --- | --- | --- |');
      for (final k in keys) {
        final t = tallies[k]!;
        out.writeln('| $k | ${t.recordings} | ${t.echoFound} |');
      }
    }
    if (follow) {
      out
        ..writeln('\n소리로 따라가기 (박은 실제 박대로 넣었고, 코드가 바뀌는 칸은 소리로만 넘어가요)\n')
        ..writeln(
          '| 묶음 | 앱이 실제 칸에 있던 시간 | 끝까지 간 녹음 | 코드 바뀜 '
          '| 제때 넘어감 (-0.25~+0.5초) | 일찍 | 늦게 (0.5~1.5초) | 한참 늦거나 안 넘어감 | 늦은 정도 가운데값 |',
        )
        ..writeln('| --- | --- | --- | --- | --- | --- | --- | --- | --- |');
      for (final k in keys) {
        final t = tallies[k]!;
        final n = t.moves.length;
        final sorted = [...t.moves]..sort();
        out.writeln(
          '| $k | ${pct(t.onStep, t.followed)} | ${pct(t.kept, t.recordings)} | $n '
          '| ${pct(t.moves.where((d) => d >= -0.25 && d <= 0.5).length, n)} '
          '| ${pct(t.moves.where((d) => d < -0.25).length, n)} '
          '| ${pct(t.moves.where((d) => d > 0.5 && d <= 1.5).length, n)} '
          '| ${pct(t.moves.where((d) => d > 1.5).length, n)} '
          '| ${n == 0 || sorted[n ~/ 2].isInfinite ? '-' : '${(sorted[n ~/ 2] * 1000).round()}ms'} |',
        );
      }
    }
    print(out);
    final path = env['PRACTICE_OUT'];
    if (path != null) File(path).writeAsStringSync(out.toString());
  }, timeout: Timeout.none);
}
