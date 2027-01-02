import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio/practice_audio_base.dart';
import 'chord_judge.dart';
import 'chord_tones.dart';
import 'dsp/input_level.dart';
import 'dsp/note_spectrum.dart';
import 'model/note_model.dart';
import 'practice_day.dart';
import 'string_check.dart';

/// 두 코드를 번갈아 치는 소리를 듣고, 몇 번 바꿨는지 세요.
///
/// 메트로놈 없이 자기 빠르기로 치는 훈련이라 박은 보지 않아요. 소리 조각(약 0.09초마다
/// 하나)에서 모델이 들은 음을 받아서:
/// 1. 지금 코드에는 없고 다른 코드에만 있는 음이 또렷해지면 "바꿨다"고 보고,
/// 2. 바꾼 뒤에 그 코드가 제대로 울렸는지를 따로 판정해요.
///
/// 제대로 울리지 않은 채 넘어간 것은 횟수에 넣지 않아요 (빨리 바꾸기만 하고 소리가
/// 안 나는 연습이 되지 않게).
class ChangeCounter {
  ChangeCounter({required this.tones, required this.notes})
    : assert(tones.length == 2 && notes.length == 2);

  /// 두 코드의 구성음.
  final List<ChordToneSet> tones;

  /// 두 코드의 줄마다 나야 하는 음 (운지를 모르면 null: 구성음으로만 봐요).
  final List<List<int?>?> notes;

  // 아래 값들은 실제 녹음으로 견줘서 고른 값이에요 (tool/eval_drill.dart).

  /// 이만큼 연달아 들려야 "바꿨다"고 봐요 (한 조각이 약 0.09초).
  static const framesNeeded = 2;

  /// 바꾼 것을 알아챈 뒤 이만큼(초)은 다시 바꿨다고 하지 않아요
  /// (앞 코드의 남은 울림 때문에 왔다 갔다 하는 것을 막아요).
  static const refractory = 0.25;

  /// 바꾼 것을 알아챈 뒤 이만큼(초) 지난 소리부터 그 코드의 판정에 써요
  /// (그 앞은 아직 앞 코드의 소리가 섞여 있어요).
  static const settle = 0.1;

  /// 판정하려면 적어도 이만큼의 조각은 들어야 해요.
  static const minJudgeFrames = 2;

  /// 다른 코드에만 있는 음들이 평균 이만큼은 들려야 "바꿨다"고 봐요.
  static const movedMin = StringCheck.movedThreshold;

  /// 제대로 안 울린 코드라도 이만큼(초)은 잡고 있었어야, 거기서 다음 코드로 간 것을 세요.
  /// 잠깐 스친 것(앞 코드의 꾸밈음이나 남은 울림을 다른 코드로 잘못 들은 것)에서
  /// 돌아온 것까지 세면, 코드 하나만 쳐도 횟수가 올라가요.
  static const minStay = 0.5;

  /// 두 코드를 소리로 가를 수 있는지: 서로에게 없는 음이 하나씩은 있어야 해요.
  /// (C와 Cmaj7처럼 한쪽 음이 다른 쪽에 다 들어 있으면 어느 쪽인지 알 수 없어요.)
  static bool distinct(ChordToneSet a, ChordToneSet b) =>
      a.allowed.difference(b.allowed).isNotEmpty &&
      b.allowed.difference(a.allowed).isNotEmpty;

  /// 지금 울리는 코드 (0 또는 1). 아직 어느 쪽도 못 들었으면 null.
  int? at;

  /// 첫 코드가 들린 때 (여기서부터 시간을 재요).
  double? startedAt;

  /// 제대로 울린 채 바꾼 횟수. 이 가운데 [clean]번은 줄이 다 울린 "맞음"이었어요.
  int changes = 0, clean = 0;

  /// 바꾸긴 했는데 코드가 제대로 울리지 않았던 횟수.
  int unclear = 0;

  /// 두 코드 각각: 그 코드로 제대로 바꾼 횟수와 제대로 안 울린 횟수.
  final counted = [0, 0], missed = [0, 0];

  int? _candidate;
  int _run = 0;
  double _runStart = 0;
  double _switchedAt = double.negativeInfinity;

  final _hold = NoteAccumulator();

  /// 바꾼 것을 알아챈 때부터의 소리 전부 ([settle]을 기다리지 않고).
  final _early = NoteAccumulator();

  /// 지금 잡고 있는 코드가 바꿔서 온 것인지 (맨 처음 잡은 코드는 횟수가 아니에요).
  bool _arrived = false;

  /// 지금 잡고 있는 코드의 지금까지 가장 좋은 판정 (0 아직, 1 비슷, 2 맞음).
  int _best = 0;

  /// 화면에 보여 줄 횟수: 지금 잡은 코드가 이미 제대로 울렸으면 그것까지.
  int get shown => changes + (_arrived && _best > 0 ? 1 : 0);

  static double _fit(ChordJudgement j) => switch (j.verdict) {
    ChordVerdict.good => 2 + j.inTone,
    ChordVerdict.close => 1 + j.inTone,
    _ => 0,
  };

  /// 소리 한 조각이 [chord]에 얼마나 맞는지. 운지대로 봐서 덜 맞아도, 코드의 음이
  /// 빠짐없이 들리고 다른 음이 없으면 맞은 것으로 봐요 (사전과 다른 운지로 잡아도
  /// 알아듣게).
  double _frameFit(int chord, Float64List probs) {
    final byShape = _fit(StringCheck.judge(probs, tones[chord], notes[chord]));
    if (byShape >= 2 || notes[chord] == null) return byShape;
    final byTones = StringCheck.judge(probs, tones[chord], null);
    return byTones.verdict == ChordVerdict.good ? 2 : byShape;
  }

  /// 소리 조각 하나를 들어요. [probs]: 음마다 울릴 확률 (조용했으면 null).
  /// 횟수나 지금 코드가 달라졌으면 true.
  bool add(double time, Float64List? probs) {
    if (probs == null) {
      _run = 0;
      _candidate = null;
      return false;
    }
    final now = at;
    if (now == null) {
      // 맨 처음: 두 코드 가운데 어느 쪽이 들리는지 (어느 쪽도 아니면 둘 다 0이에요).
      final a = _frameFit(0, probs), b = _frameFit(1, probs);
      final heard = a > b ? 0 : (b > a ? 1 : null);
      if (heard == null || heard != _candidate) {
        _candidate = heard;
        _run = heard == null ? 0 : 1;
        _runStart = time;
        return false;
      }
      if (++_run < framesNeeded) return false;
      at = heard;
      startedAt = _runStart;
      _begin(time, arrived: false);
      return true;
    }

    var changed = false;
    final other = 1 - now;
    final moving = _moved(probs, tones[now].allowed, tones[other].allowed);
    if (time - _switchedAt >= refractory) {
      _run = moving ? _run + 1 : 0;
      if (_run >= framesNeeded) {
        // 잠깐 스친 코드에서 돌아온 것은 바꾼 횟수가 아니에요.
        final real = _end(time);
        at = other;
        _begin(time, arrived: real);
        return true;
      }
    }
    // 다른 코드의 음이 더 크게 들리는 조각은 지금 코드의 판정에 넣지 않아요. 넣으면 지금
    // 코드에서 안 울린 음을 다음 코드의 음이 채워서 "제대로 울렸다"가 돼요.
    if (moving) return false;

    if (_best < 2) _early.add(probs);
    if (time - _switchedAt >= settle && _best < 2) {
      _hold.add(probs);
      if (_hold.frames >= minJudgeFrames) {
        final level = _level(_hold, now);
        if (level > _best) {
          // 횟수가 화면에 바로 오르게 알려요.
          changed = _arrived && _best == 0;
          _best = level;
        }
      }
    }
    return changed;
  }

  /// 모은 소리로 [chord]를 판정해요 (0 안 됨, 1 비슷, 2 맞음).
  ///
  /// "비슷"은 음 하나가 빠졌거나 없는 음 하나가 섞인 것까지만 쳐 줘요. 빠진 음이
  /// 있으면서 코드에 없는 음도 들렸거나, 빠진 음의 바로 옆 음(반음 위아래)이 또렷하면
  /// 안 세요: 장조 자리에 단조를 친 것처럼 음 하나를 다른 음으로 친 거예요.
  ///
  /// 운지 사전의 운지대로 봐서 "맞음"이 아니어도, 코드의 음이 빠짐없이 들리고 다른
  /// 음이 없으면 "맞음"으로 봐요. 같은 코드를 사전과 다른 운지로 잡는 사람이 많아서,
  /// 운지대로만 보면 제대로 친 것의 절반 가까이를 안 세요 (tool/eval_drill.dart).
  int _level(NoteAccumulator heard, int chord) {
    final byShape = _levelWith(heard, chord, notes[chord]);
    if (byShape == 2 || notes[chord] == null) return byShape;
    return _levelWith(heard, chord, null) == 2 ? 2 : byShape;
  }

  int _levelWith(NoteAccumulator heard, int chord, List<int?>? shape) {
    final j = StringCheck.judge(
      heard.heard,
      tones[chord],
      shape,
      held: heard.held,
      frames: heard.frames,
    );
    final level = switch (j.verdict) {
      ChordVerdict.good => 2,
      ChordVerdict.close =>
        j.missing.isEmpty ||
                j.foreign.isEmpty &&
                    !_replaced(heard.heard, j.missing, tones[chord].allowed)
            ? 1
            : 0,
      _ => 0,
    };
    if (level > 0 && _outplayed(heard.heard, tones[chord].allowed)) return 0;
    return level;
  }

  /// 코드 음 바로 옆 음(반음 위아래, 코드에 없는 음)이 이만큼은 들려야 "그 음 대신
  /// 쳤다"고 봐요.
  static const outplayedMin = 0.25;

  /// 옆 음이 코드 음보다 이만큼 넘게 커야 해요.
  static const outplayedBy = 0.1;

  /// 코드 음 하나보다 그 바로 옆 음이 더 크게 들렸는지.
  ///
  /// 장조 자리에 단조를 치면 근음의 배음 때문에 장3도도 약하게 잡혀서, "빠진 음이
  /// 없다"고 보고 세는 일이 있었어요. 녹음으로 재면 장조↔단조를 세 버리는 대목이
  /// 10% → 4%(IDMT), 22% → 14%(GuitarSet)로 줄고, 맞게 친 것을 덜 세는 것은
  /// 1%p쯤 늘어요 (tool/eval_drill.dart).
  static bool _outplayed(Float64List heard, Set<int> allowed) {
    final loud = Float64List(12);
    for (var i = 0; i < heard.length; i++) {
      final pc = (NoteModel.lowMidi + i) % 12;
      if (heard[i] > loud[pc]) loud[pc] = heard[i];
    }
    for (final tone in allowed) {
      for (final near in [(tone + 1) % 12, (tone + 11) % 12]) {
        if (allowed.contains(near)) continue;
        if (loud[near] >= outplayedMin &&
            loud[near] >= loud[tone] + outplayedBy) {
          return true;
        }
      }
    }
    return false;
  }

  /// 빠진 음([missing]) 대신 그 바로 옆 음(코드에 없는 음)이 또렷하게 들렸는지.
  static bool _replaced(Float64List heard, Set<int> missing, Set<int> allowed) {
    for (var i = 0; i < heard.length; i++) {
      if (heard[i] < StringCheck.threshold) continue;
      final pc = (NoteModel.lowMidi + i) % 12;
      if (allowed.contains(pc)) continue;
      if (missing.contains((pc + 1) % 12) || missing.contains((pc + 11) % 12)) {
        return true;
      }
    }
    return false;
  }

  /// 소리 한 조각에서 [current]를 떠나 [next]를 치기 시작했는지.
  static bool _moved(Float64List probs, Set<int> current, Set<int> next) {
    final loudest = Float64List(12);
    for (var i = 0; i < probs.length; i++) {
      final pc = (NoteModel.lowMidi + i) % 12;
      if (probs[i] > loudest[pc]) loudest[pc] = probs[i];
    }
    var arriving = 0.0, leaving = 0.0;
    var arrivingCount = 0, leavingCount = 0;
    for (var pc = 0; pc < 12; pc++) {
      final inNext = next.contains(pc), inCurrent = current.contains(pc);
      if (inNext && !inCurrent) {
        arriving += loudest[pc];
        arrivingCount++;
      } else if (inCurrent && !inNext) {
        leaving += loudest[pc];
        leavingCount++;
      }
    }
    if (arrivingCount == 0) return false;
    arriving /= arrivingCount;
    if (arriving < movedMin) return false;
    return leavingCount == 0 || leaving / leavingCount <= arriving;
  }

  void _begin(double time, {required bool arrived}) {
    _switchedAt = time;
    _arrived = arrived;
    _best = 0;
    _run = 0;
    _candidate = null;
    _hold.reset();
    _early.reset();
  }

  /// 지금 잡고 있던 코드를 마무리해요. 이 코드가 "제대로 잡았던 코드"였는지를 돌려줘요
  /// (다음 코드로 바꾼 것을 셀지 정할 때 써요).
  bool _end(double time) {
    // 너무 빨리 떠나서 판정하지 못했으면, 바꾼 직후의 소리까지 넣어서 판정해요.
    if (_best == 0 && _hold.frames < minJudgeFrames) {
      if (_early.frames >= minJudgeFrames) _best = _level(_early, at!);
    }
    // 제대로 울렸거나, 제대로는 안 울렸어도 한동안 잡고 있었으면 "잡았던 코드"예요.
    // 잠깐 스친 것(앞 코드의 꾸밈음이나 남은 울림을 다른 코드로 잘못 들은 것)은 아니에요.
    final stayed = _best > 0 || time - _switchedAt >= minStay;
    if (_arrived) {
      if (_best > 0) {
        changes++;
        counted[at!]++;
        if (_best == 2) clean++;
      } else {
        unclear++;
        missed[at!]++;
      }
      _arrived = false;
    }
    return stayed;
  }

  /// 훈련을 마쳐요: 지금 잡고 있던 코드까지 세요.
  void finish() {
    if (at != null) _end(double.infinity);
  }
}

/// 코드 전환 훈련 한 번의 결과.
class DrillResult {
  const DrillResult({
    required this.changes,
    required this.clean,
    required this.unclear,
    required this.seconds,
    this.day = 0,
  });

  /// 제대로 울린 채 바꾼 횟수와, 그 가운데 줄이 다 울린 횟수.
  final int changes, clean;

  /// 바꾸긴 했는데 제대로 울리지 않은 횟수.
  final int unclear;

  /// 훈련한 길이(초).
  final int seconds;

  /// 훈련한 날 ([PracticeDay]). 모르면 0.
  final int day;

  /// 1분에 몇 번꼴인지.
  double get perMinute => seconds <= 0 ? 0 : changes * 60 / seconds;

  Map<String, Object?> toJson() => {
    'n': changes,
    'clean': clean,
    if (unclear > 0) 'bad': unclear,
    's': seconds,
    'day': day,
  };

  factory DrillResult.fromJson(Map<String, Object?> j) => DrillResult(
    changes: (j['n'] as num?)?.toInt() ?? 0,
    clean: (j['clean'] as num?)?.toInt() ?? 0,
    unclear: (j['bad'] as num?)?.toInt() ?? 0,
    seconds: (j['s'] as num?)?.toInt() ?? 60,
    day: (j['day'] as num?)?.toInt() ?? 0,
  );
}

/// 코드 전환 훈련의 진행: 마이크 소리를 읽어서 [ChangeCounter]에 넣고 시간을 재요.
class ChangeDrill extends ChangeNotifier {
  ChangeDrill({
    required this.audio,
    required this.first,
    required this.second,
    this.soundShift = 0,
    this.seconds = 60,
    this.micAlreadyOn = false,
    InputLevel? inputLevel,
    Float64List Function(Float64List notes)? predict,
  }) : _listener = NoteListener(predict),
       _inputLevel = inputLevel ?? InputLevel();

  final PracticeAudio audio;

  /// 화면에 보이는 두 코드의 이름 (운지 모양 기준).
  final String first, second;

  /// 운지 모양에서 실제 소리까지의 반음 수 (카포 + 튜닝).
  final int soundShift;

  /// 훈련 길이(초). 첫 코드가 들린 때부터 재요.
  final int seconds;

  /// 마이크가 이미 켜져 있는지 (그러면 끝나도 끄지 않아요).
  final bool micAlreadyOn;

  final NoteListener _listener;

  /// 작게 들어오는 마이크 소리를 키우는 것. 연습 화면에서 이미 듣고 있었으면 그것을
  /// 이어받아서, 첫 코드부터 알맞은 크기로 들어요.
  final InputLevel _inputLevel;
  final _tuning = Tuning();

  /// 이 두 코드로 훈련할 수 있는지. 안 되면 까닭을 돌려줘요 (되면 null).
  static String? problem(String first, String second, {int soundShift = 0}) {
    final a = ChordTones.expected(first, soundShift: soundShift);
    final b = ChordTones.expected(second, soundShift: soundShift);
    if (a == null || b == null) return '코드 이름을 알아볼 수 없어요.';
    if (!ChangeCounter.distinct(a, b)) {
      return '두 코드의 소리가 너무 비슷해서 바꾼 것을 셀 수 없어요.';
    }
    return null;
  }

  /// 끄면 운지 사전의 운지와 견주지 않고, 코드의 구성음이 들렸는지만 봐요.
  /// 운지가 적혀 있지 않은 녹음으로 잴 때 써요 (tool/eval_drill.dart).
  bool useFingering = true;

  late final ChangeCounter counter = ChangeCounter(
    tones: [
      ChordTones.expected(first, soundShift: soundShift)!,
      ChordTones.expected(second, soundShift: soundShift)!,
    ],
    notes: [
      for (final chord in [first, second])
        useFingering
            ? StringCheck.expectedNotes(chord, soundShift: soundShift)
            : null,
    ],
  );

  Timer? _timer;
  bool _running = false, _done = false, _disposed = false;
  double _lastAnalysis = double.negativeInfinity;
  double _now = 0;

  bool get running => _running;

  /// 시간을 다 채워서 끝났는지.
  bool get done => _done;

  /// 첫 코드를 기다리는 중인지 (아직 시간을 재지 않아요).
  bool get waiting => _running && counter.startedAt == null;

  /// 지금 들리는 코드의 이름. 아직 못 들었으면 null.
  String? get sounding =>
      counter.at == null ? null : (counter.at == 0 ? first : second);

  /// 다음에 칠 코드의 이름.
  String get next => counter.at == 0 ? second : first;

  /// 남은 시간(초). 시작 전이면 전체 길이.
  double get remaining {
    final start = counter.startedAt;
    if (start == null) return seconds.toDouble();
    return (seconds - (_now - start)).clamp(0.0, seconds.toDouble());
  }

  /// 끝난 훈련의 결과. 아직 안 끝났으면 null.
  DrillResult? result;

  /// 분석하는 간격(초).
  static const every = 0.09;

  Future<MicStatus> start() async {
    if (_running) return MicStatus.ok;
    if (!micAlreadyOn) {
      final status = await audio.startMic();
      if (_disposed) {
        audio.stopMic();
        return status;
      }
      if (status != MicStatus.ok) return status;
    }
    begin();
    return MicStatus.ok;
  }

  /// 마이크가 켜진 상태에서 듣기 시작해요.
  @visibleForTesting
  void begin() {
    _running = true;
    _done = false;
    result = null;
    _listener.reset();
    _inputLevel.resume();
    _timer = Timer.periodic(const Duration(milliseconds: 15), (_) => _listen());
    notifyListeners();
  }

  /// 도중에 그만둬요 (결과를 남기지 않아요).
  void cancel() {
    if (!_running) return;
    _halt();
    notifyListeners();
  }

  void _halt() {
    _running = false;
    _timer?.cancel();
    _timer = null;
    if (!micAlreadyOn) {
      audio.stopMic();
      _inputLevel.reset();
    }
  }

  @visibleForTesting
  void listenNow() => _listen();

  void _listen() {
    if (!_running) return;
    final raw = audio.read();
    if (raw == null) return;
    _inputLevel.add(raw.samples, raw.endTime, raw.sampleRate);
    final before = remaining.ceil();
    _now = raw.endTime;
    var changed = false;
    if (raw.endTime - _lastAnalysis >= every) {
      _lastAnalysis = raw.endTime;
      final samples = _inputLevel.gain == 1
          ? raw.samples
          : _inputLevel.apply(raw.samples);
      final heard = NoteSpectrum.analyze(
        samples,
        raw.sampleRate,
        tuning: _tuning,
      );
      final probs = heard == null
          ? null
          : _listener.hear(heard.notes, raw.endTime);
      changed = counter.add(raw.endTime, probs);
    }
    final start = counter.startedAt;
    if (start != null && raw.endTime - start >= seconds) {
      counter.finish();
      result = DrillResult(
        changes: counter.changes,
        clean: counter.clean,
        unclear: counter.unclear,
        seconds: seconds,
        day: PracticeDay.today(),
      );
      _done = true;
      _halt();
      changed = true;
    }
    if (changed || remaining.ceil() != before) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_running) _halt();
    super.dispose();
  }
}

/// 코드 전환 훈련 기록. 이 기기에만 저장해요.
class DrillHistory {
  DrillHistory([Map<String, List<DrillResult>>? results, Map<int, int>? days])
    : results = results ?? {},
      days = days ?? {};

  /// 전환 이름([keyOf]) → 지금까지의 결과 (오래된 것부터, [kept]개까지).
  final Map<String, List<DrillResult>> results;

  /// 훈련한 날([PracticeDay]) → 그날 한 훈련 수. [results]는 전환마다 [kept]개만 남아서
  /// 따로 세요. 최근 [maxDays]일만 남겨요.
  final Map<int, int> days;

  static const kept = 30;
  static const maxPairs = 60;
  static const maxDays = 120;
  static const _key = 'practice.drills';

  /// 저장할 때 [days]를 넣는 자리 (전환 이름에는 #이 없어요).
  static const _daysKey = '#days';

  /// 두 코드의 순서와 상관없이 같은 이름이 되게 해요.
  static String keyOf(String a, String b) =>
      a.compareTo(b) <= 0 ? '$a|$b' : '$b|$a';

  List<DrillResult> of(String a, String b) => results[keyOf(a, b)] ?? const [];

  /// 같은 길이로 한 훈련 가운데 가장 많이 바꾼 기록. 없으면 null.
  DrillResult? best(String a, String b, {required int seconds}) {
    DrillResult? best;
    for (final r in of(a, b)) {
      if (r.seconds != seconds) continue;
      if (best == null || r.changes > best.changes) best = r;
    }
    return best;
  }

  void add(String a, String b, DrillResult result) {
    final key = keyOf(a, b);
    // 최근에 훈련한 전환이 맨 뒤에 오게 다시 넣어요.
    final list = results.remove(key) ?? [];
    results[key] = list..add(result);
    if (list.length > kept) list.removeRange(0, list.length - kept);
    while (results.length > maxPairs) {
      results.remove(results.keys.first);
    }
    if (result.day > 0) {
      days[result.day] = (days[result.day] ?? 0) + 1;
      while (days.length > maxDays) {
        days.remove(days.keys.reduce((a, b) => a < b ? a : b));
      }
    }
  }

  static Future<DrillHistory> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return DrillHistory();
      final j = jsonDecode(raw) as Map<String, Object?>;
      final results = <String, List<DrillResult>>{};
      final days = <int, int>{};
      for (final e in j.entries) {
        // 한 항목이 망가져 있어도 나머지 기록은 살려요.
        try {
          if (e.key == _daysKey) {
            for (final d in (e.value as Map).entries) {
              days[int.parse(d.key as String)] = (d.value as num).toInt();
            }
          } else {
            results[e.key] = [
              for (final r in (e.value as List))
                DrillResult.fromJson((r as Map).cast<String, Object?>()),
            ];
          }
        } catch (_) {}
      }
      return DrillHistory(results, days);
    } catch (_) {
      return DrillHistory();
    }
  }

  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          for (final e in results.entries)
            e.key: [for (final r in e.value) r.toJson()],
          if (days.isNotEmpty)
            _daysKey: {for (final e in days.entries) '${e.key}': e.value},
        }),
      );
    } catch (_) {
      // 저장이 안 돼도 훈련은 계속할 수 있어요.
    }
  }
}
