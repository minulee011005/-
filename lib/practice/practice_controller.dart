import 'dart:async';

import 'package:flutter/foundation.dart';

import '../chord/chord_transposer.dart';
import 'audio/practice_audio_base.dart';
import 'chord_judge.dart';
import 'chord_tones.dart';
import 'dsp/note_spectrum.dart';
import 'dsp/onset_detector.dart';
import 'latency_calibrator.dart';
import 'model/note_model.dart';
import 'practice_timeline.dart';
import 'string_check.dart';
import 'string_probe.dart';
import 'timing_judge.dart';

/// 코드 한 칸을 연습한 결과.
class StepResult {
  ChordJudgement? chord;
  final List<TimingJudgement> timings = [];

  /// 코드가 바뀐 뒤 첫 박에서 얼마나 지나서 처음 쳤는지 (박 단위, 일찍 쳤으면 음수).
  /// 앞 칸과 같은 코드이거나, 예비박 바로 뒤이거나, 친 소리를 못 들었으면 null.
  double? startBeats;

  /// 코드를 늦게 바꿨는지 (첫 박을 놓쳤는지). 재지 못했으면 null.
  bool? lateStart;

  /// 이 칸에서 친 타격들의 평균 박자 오차(ms). 친 적이 없으면 null.
  int? get meanOffsetMs => timings.isEmpty
      ? null
      : (timings.fold<double>(0, (s, t) => s + t.offset) /
                timings.length *
                1000)
            .round();
}

/// 연습이 끝났을 때 보여 주는 요약.
class PracticeSummary {
  const PracticeSummary({
    required this.judgedChords,
    required this.goodChords,
    required this.closeChords,
    required this.strums,
    required this.onTimeStrums,
    required this.meanOffsetMs,
    this.unheardChords = 0,
    this.starts = 0,
    this.lateStarts = 0,
    this.playable = 0,
  });

  /// 소리로 판정한 코드 수와 그 가운데 맞은/비슷한 수.
  /// 소리가 안 들렸거나 너무 짧아서 판정하지 못한 칸은 넣지 않아요.
  final int judgedChords, goodChords, closeChords;

  /// 마이크는 켜져 있었는데 판정하지 못한 칸의 수 (소리 없음, 너무 짧음).
  final int unheardChords;

  /// 박자를 판정한 타격 수와 그 가운데 정박 수.
  final int strums, onTimeStrums;

  /// 코드를 바꾼 횟수(첫 박을 잰 것)와 그 가운데 늦게 바꾼 횟수.
  final int starts, lateStarts;

  /// 평균 박자 오차(ms). 음수면 빠른 편, 양수면 느린 편.
  final int? meanOffsetMs;

  /// 이 범위에서 쳐야 했던 코드 수 (쉼은 빼요. 결과가 하나도 없는 칸도 들어가요).
  /// 모르면 0.
  final int playable;

  /// 쳐야 했던 코드 가운데 판정한 것이 이 비율은 돼야 "잘 쳤다"·"빠르기를 올려요"라고 해요.
  /// 일부만 들린 것을 전부 잘 친 것으로 착각하지 않으려는 거예요.
  static const enoughShare = 0.75;

  /// 쳐야 했던 코드를 충분히 판정했는지. 쳐야 했던 수를 모르면 true.
  bool get observedEnough => enough(judgedChords, playable);

  static bool enough(int judged, int playable) =>
      playable <= 0 || judged >= playable * enoughShare;

  /// 칸마다의 판정을 모아 요약해요. [playable]: 그 범위에서 쳐야 했던 코드 수.
  factory PracticeSummary.of(Iterable<StepResult> results, {int playable = 0}) {
    var judged = 0, good = 0, close = 0, strums = 0, onTime = 0, unheard = 0;
    var starts = 0, lateStarts = 0;
    var offsetSum = 0.0;
    for (final r in results) {
      final c = r.chord;
      if (c != null && !c.verdict.judged) unheard++;
      if (c != null && c.verdict.judged) {
        judged++;
        if (c.verdict == ChordVerdict.good) good++;
        if (c.verdict == ChordVerdict.close) close++;
      }
      for (final t in r.timings) {
        strums++;
        offsetSum += t.offset;
        if (t.verdict == TimingVerdict.onTime) onTime++;
      }
      if (r.lateStart != null) {
        starts++;
        if (r.lateStart!) lateStarts++;
      }
    }
    return PracticeSummary(
      judgedChords: judged,
      goodChords: good,
      closeChords: close,
      strums: strums,
      onTimeStrums: onTime,
      meanOffsetMs: strums == 0 ? null : (offsetSum / strums * 1000).round(),
      unheardChords: unheard,
      starts: starts,
      lateStarts: lateStarts,
      playable: playable,
    );
  }
}

/// 구간을 한 번 친 기록 (구간 반복에서 한 바퀴, 또는 멈출 때까지).
class PassRecord {
  const PassRecord({
    required this.from,
    required this.to,
    required this.bpm,
    required this.results,
    required this.summary,
    this.complete = true,
    this.steady = true,
  });

  /// 친 칸의 범위 (둘 다 포함).
  final int from, to;

  /// 구간(또는 곡)을 끝까지 쳤는지. 중간에 멈췄으면 false.
  final bool complete;

  /// 이 바퀴를 마칠 때의 빠르기.
  final double bpm;

  /// 처음부터 끝까지 같은 빠르기로 쳤는지. 치는 도중에 빠르기를 바꿨으면 false
  /// (바꿨다가 되돌려도 false). 예비박에서 바꾼 것은 괜찮아요.
  /// false인 바퀴는 "[bpm]으로 친 기록"으로 세거나 견주지 않아요.
  final bool steady;

  /// 칸마다의 판정.
  final Map<int, StepResult> results;
  final PracticeSummary summary;
}

/// 코드 소리를 무엇으로 판정할지.
enum JudgeMode {
  /// 학습한 모델로: 어떤 음이 울리는지 맞혀서 줄마다 진단해요.
  model,

  /// 규칙으로: 음이름별 세기를 코드 구성음과 비교해요 (모델과 견줘 보는 기준).
  rules,
}

/// 연습 모드 한 판의 진행을 맡아요: 메트로놈 박을 세고, 지금 칠 코드를
/// 정하고, 마이크 소리로 코드와 박자를 판정해요.
class PracticeController extends ChangeNotifier {
  PracticeController({
    required this.audio,
    required this.steps,
    double bpm = 90,
    double? homeBpm,
    int beatsPerBar = 4,
    int? beatsPerChord,
    bool? sound,
    this._judgeMode = JudgeMode.model,
    Float64List Function(Float64List notes)? predict,
  }) : _listener = NoteListener(predict),
       _bpm = bpm.clamp(minBpm, maxBpm),
       _homeBpm = (homeBpm ?? bpm).clamp(minBpm, maxBpm),
       _beatsPerBar = beatsPerBar,
       _beatsPerChord = beatsPerChord ?? beatsPerBar,
       _sound = sound ?? audio.canPlaySound;

  static const minBpm = 40.0;
  static const maxBpm = 240.0;

  final PracticeAudio audio;
  final List<PracticeStep> steps;

  /// 음별 세기를 받아 음마다 울릴 확률을 내는 함수 (기본은 앱에 든 학습 모델).
  /// 소리 조각을 모델에 넣어 줘요 (바로 앞 조각과 함께).
  final NoteListener _listener;

  JudgeMode _judgeMode;
  JudgeMode get judgeMode => _judgeMode;

  void setJudgeMode(JudgeMode mode) {
    if (mode == _judgeMode) return;
    _judgeMode = mode;
    _resetStepListening();
    notifyListeners();
  }

  // ── 화면에서 알려 주는 값 (키·카포를 바꾸면 달라져요) ──

  /// 악보에 적힌 코드를 화면에 보이는 운지 모양으로 옮기는 반음 수.
  int shapeShift = 0;
  bool useFlats = false;

  /// 운지 모양에서 실제 소리까지의 반음 수 (카포 + 튜닝).
  int soundShift = 0;

  // ── 설정 ──

  double _bpm;
  double get bpm => _bpm;

  double _homeBpm;

  /// 원래 빠르기: 느리게 연습하다가 돌아갈 빠르기예요.
  /// 곡에 빠르기가 적혀 있으면 그 값, 아니면 직접 정한 값.
  double get homeBpm => _homeBpm;

  void setHomeBpm(double value) {
    final next = value.clamp(minBpm, maxBpm).roundToDouble();
    if (next == _homeBpm) return;
    _homeBpm = next;
    notifyListeners();
  }

  /// 지금 빠르기가 원래 빠르기의 몇 %인지.
  int get speedPercent => (_bpm / _homeBpm * 100).round();

  /// 원래 빠르기의 [percent]%로 맞춰요. 100이면 원래 빠르기로 돌아가요.
  void setSpeed(int percent) => setBpm(_homeBpm * percent / 100);

  int _beatsPerBar;
  int get beatsPerBar => _beatsPerBar;

  int _beatsPerChord;

  /// 길이가 적히지 않은 코드 하나를 몇 박 동안 치는지.
  int get beatsPerChord => _beatsPerChord;

  /// [index]번 칸을 몇 박 동안 치는지: 곡에 적힌 길이가 있으면 그 길이.
  int lengthOf(int index) => steps[index].beats ?? _beatsPerChord;

  /// 곡에 길이가 적힌 코드가 있는지 / 모든 코드에 적혀 있는지.
  bool get hasWrittenBeats => steps.any((s) => s.beats != null);
  bool get allBeatsWritten =>
      steps.isNotEmpty && steps.every((s) => s.beats != null);

  // ── 구간 반복 ──

  int? _loopStart, _loopEnd;

  /// 반복할 구간 (첫 칸, 마지막 칸). 없으면 null.
  (int, int)? get loop => _loopStart == null ? null : (_loopStart!, _loopEnd!);

  /// 이 구간만 되풀이해요. 끝 칸을 치고 나면 짧은 예비박 뒤에 첫 칸으로 돌아가요.
  void setLoop(int a, int b) {
    if (steps.isEmpty) return;
    final from = (a < b ? a : b).clamp(0, steps.length - 1);
    final to = (a < b ? b : a).clamp(0, steps.length - 1);
    if (_running) stop();
    _loopStart = from;
    _loopEnd = to;
    _step = from;
    _passes.clear();
    results.clear();
    _summary = null;
    _resetStepListening();
    notifyListeners();
  }

  void clearLoop() {
    if (_loopStart == null) return;
    _loopStart = null;
    _loopEnd = null;
    _passes.clear();
    notifyListeners();
  }

  bool _selectingLoop = false;
  int? _loopAnchor;

  /// 악보에서 반복할 구간을 고르는 중인지.
  bool get selectingLoop => _selectingLoop;

  /// 고르는 중에 먼저 누른 칸 (아직 안 눌렀으면 null).
  int? get loopAnchor => _loopAnchor;

  /// 구간 고르기를 시작해요: 악보에서 처음과 끝 코드를 차례로 누르면 돼요.
  void beginLoopSelection() {
    if (steps.isEmpty) return;
    if (_running) stop();
    _selectingLoop = true;
    _loopAnchor = null;
    notifyListeners();
  }

  void cancelLoopSelection() {
    if (!_selectingLoop) return;
    _selectingLoop = false;
    _loopAnchor = null;
    notifyListeners();
  }

  /// 구간을 고르는 중에 악보의 칸을 눌렀을 때.
  /// 첫 번째로 누른 칸과 두 번째로 누른 칸 사이가 구간이 돼요 (같은 칸을 두 번 누르면 그 칸만).
  void pickLoopStep(int index) {
    if (!_selectingLoop || index < 0 || index >= steps.length) return;
    final anchor = _loopAnchor;
    if (anchor == null) {
      _loopAnchor = index;
      notifyListeners();
      return;
    }
    _selectingLoop = false;
    _loopAnchor = null;
    setLoop(anchor, index);
  }

  final List<PassRecord> _passes = [];

  /// 지금 구간(또는 곡)을 끝까지 친 기록들, 오래된 것부터.
  /// 구간을 새로 정하면 비워져요.
  List<PassRecord> get passes => List.unmodifiable(_passes);

  /// 아직 기록으로 넘기지 않은, 방금 끝난 바퀴들 (화면이 연습 기록에 더한 뒤 비워요).
  final List<PassRecord> newPasses = [];

  bool _sound;
  bool get sound => _sound;

  bool _followBySound = false;

  /// 켜면 박자 수가 아니라 **다음 코드가 실제로 들릴 때** 다음 칸으로 넘어가요.
  /// 코드마다 길이가 다른 곡도 따라갈 수 있고, 천천히 바꿔도 기다려 줘요.
  /// 마이크가 켜져 있을 때만 동작하고, 앞뒤가 같은 코드이거나 쉬는 칸이면
  /// 소리로 구분할 수 없어서 그 칸만 박자 수로 넘어가요.
  bool get followBySound => _followBySound;

  void setFollowBySound(bool on) {
    if (on == _followBySound) return;
    _followBySound = on;
    _nextHeard = 0;
    notifyListeners();
  }

  double _latency = 0;

  /// 박자 판정 보정(초): 마이크와 스피커의 지연만큼 빼 줘요.
  double get latency => _latency;

  /// 보정값을 직접 정했는지. 정한 적이 없으면 시작할 때 기기가 알려 주는
  /// 스피커 지연 값을 써요.
  bool latencyCustom = false;

  void setLatency(double seconds) {
    final next = seconds.clamp(-0.3, 0.5);
    latencyCustom = true;
    if (next == _latency) return;
    _latency = next;
    notifyListeners();
  }

  // ── 박자 보정 자동 맞추기 ──

  /// 보정을 잴 때 쓰는 메트로놈 빠르기.
  static const calibrationBpm = 80.0;

  LatencyCalibrator? _calibrator;
  bool _calibrationOwnsMic = false;

  /// 지금 보정을 재고 있는지.
  bool get calibrating => _calibrator != null;

  /// 지금까지 들은 타격 수.
  int get calibrationHits => _calibrator?.offsets.length ?? 0;

  /// 마지막으로 잰 결과: 성공이면 true, 박자가 고르지 않아 못 쟀으면 false,
  /// 잰 적이 없거나 재는 중이면 null.
  bool? calibrationOk;

  /// 메트로놈을 틀고, 박마다 한 번씩 치는 소리를 들어 보정값을 재기 시작해요.
  /// 다 재면 [latency]가 바뀌고 저절로 멈춰요.
  Future<MicStatus> startCalibration() async {
    if (_running) stop();
    if (_calibrator != null) _endCalibration();
    if (!_micOn) {
      final status = await setMic(true);
      if (status != MicStatus.ok || _disposed) return status;
      _calibrationOwnsMic = true;
    }
    calibrationOk = null;
    _calibrator = LatencyCalibrator();
    _beat = -1;
    audio.start(
      bpm: calibrationBpm,
      beatsPerBar: _beatsPerBar,
      sound: true,
      onBeat: (beat, time) {
        if (_calibrator == null) return;
        _beat = beat;
        _lastBeatTime = time;
        notifyListeners();
      },
    );
    _startMicLoop();
    notifyListeners();
    return MicStatus.ok;
  }

  /// 재는 것을 그만둬요 (보정값은 그대로).
  void cancelCalibration() {
    if (_calibrator == null) return;
    _endCalibration();
    notifyListeners();
  }

  void _endCalibration() {
    _calibrator = null;
    _beat = -1;
    audio.stop();
    _stopMicLoop();
    if (_calibrationOwnsMic) {
      // 재려고 켠 마이크는 다시 꺼요.
      _calibrationOwnsMic = false;
      audio.stopMic();
      _micOn = false;
    }
  }

  // ── 한 줄씩 튕겨서 확인하기 ──

  StringProbe? _probe;
  bool _probeOwnsMic = false;

  /// 지금 하고 있는 "한 줄씩 확인". 안 하고 있으면 null.
  StringProbe? get probe => _probe;

  /// [index]번 칸(안 주면 지금 칸)의 코드를 한 줄씩 튕겨서 확인하기 시작해요.
  /// 운지를 모르는 코드나 쉬는 칸이면 [MicStatus.unsupported].
  Future<MicStatus> startProbe([int? index]) async {
    final at = index ?? _step;
    if (steps.isEmpty) return MicStatus.unsupported;
    final expected = _expectedNotes(at);
    if (expected == null) return MicStatus.unsupported;
    if (_running) stop();
    if (_calibrator != null) _endCalibration();
    if (!_micOn) {
      final status = await setMic(true);
      if (status != MicStatus.ok || _disposed) return status;
      _probeOwnsMic = true;
    }
    _probe = StringProbe(chord: shownChord(at), expected: expected);
    _listener.reset();
    _startMicLoop();
    notifyListeners();
    return MicStatus.ok;
  }

  /// 화면을 다시 그리라고 알려요 (확인 창에서 "다시"를 눌렀을 때).
  void refresh() => notifyListeners();

  void endProbe() {
    if (_probe == null) return;
    _probe = null;
    _stopMicLoop();
    if (_probeOwnsMic) {
      // 확인하려고 켠 마이크는 다시 꺼요.
      _probeOwnsMic = false;
      audio.stopMic();
      _micOn = false;
    }
    notifyListeners();
  }

  // ── 진행 상태 ──

  bool _running = false;
  bool get running => _running;

  bool _micOn = false;
  bool get micOn => _micOn;

  int _step = 0;

  /// 지금 치는(또는 시작할) 코드 칸.
  int get step => _step;

  int _beat = -1;

  /// 지금 마디의 몇 번째 박인지 (0부터). 시작 전이면 -1.
  int get beatInBar => _beat < 0 ? -1 : _beat % _beatsPerBar;

  /// 예비박이 몇 박 남았는지 (시작 전, 그리고 구간을 되풀이하기 전). 예비박이 아니면 0.
  int get countIn =>
      _running && _countingIn ? _countInEnd - (_beat < 0 ? 0 : _beat) : 0;

  final Map<int, StepResult> results = {};

  /// 가장 최근에 친 타격의 박자 판정.
  TimingJudgement? lastTiming;

  /// 지금 들리는 소리가 지금 코드와 얼마나 맞는지 (실시간).
  ChordJudgement? liveChord;

  PracticeSummary? _summary;

  /// 연습을 마쳤을 때(끝까지 쳤거나, 판정받다가 멈췄을 때)의 요약. 다시 시작하면 지워져요.
  PracticeSummary? get summary => _summary;

  int _stepStartBeat = 0;
  double _stepStartTime = 0;
  double _lastBeatTime = 0;
  bool _countingIn = false;

  /// 예비박이 끝나는 박 번호 (이 박부터 코드를 쳐요).
  int _countInEnd = 0;

  /// 지금 바퀴가 시작한 칸.
  int _passStart = 0;

  /// 이번 바퀴를 치는 도중에 빠르기를 바꿨는지.
  bool _passMixed = false;

  /// 이번 바퀴를 치는 도중에 칸을 건너뛰었는지.
  bool _passJumped = false;

  /// 이번에 시작한 뒤로 구간을 끝까지 친 바퀴 수.
  int _lapsThisRun = 0;

  /// 다음 칸의 첫 박 바로 앞에서 친 시각 (다음 칸으로 넘어갈 때 그 칸의 첫 타격으로 쳐요).
  double? _earlyHit;

  Timer? _micTimer;
  OnsetDetector? _onsets;
  double _lastChromaTime = 0;
  final Float64List _chromaSum = Float64List(12);
  int _chromaFrames = 0;
  final _noteAccumulator = NoteAccumulator();

  /// 다음 칸의 코드가 연달아 몇 번 들렸는지 (소리로 따라가기).
  int _nextHeard = 0;

  /// 다음 코드가 이만큼 연달아 들리면 넘어가요 (한 번이 약 0.09초).
  static const _nextHeardNeeded = 2;

  /// 지금 칸에서 다음 칸으로 넘어가는 것을 소리로 알아챌 수 있는지.
  bool _canHearNext(int index) {
    if (!_followBySound || !_micOn || index + 1 >= steps.length) return false;
    // 구간의 마지막 칸 다음에는 구간 밖의 코드가 아니라 구간의 처음으로 돌아가요.
    // 구간 밖 코드가 들리기를 기다리면 영영 안 넘어가니까, 여기서는 박으로 넘어가요.
    final loop = this.loop;
    if (loop != null && index >= loop.$2) return false;
    final next = _expected(index + 1);
    if (next == null) return false;
    final current = _expected(index);
    return current == null ||
        !setEquals(current.allowed, next.allowed) ||
        shownChord(index) != shownChord(index + 1) &&
            _judgeMode == JudgeMode.model;
  }

  /// 소리 한 조각이 [index]번 칸의 코드와 얼마나 맞는지.
  ChordJudgement? _judgeFrame(
    int index,
    NoteSpectrum heard,
    Float64List? probs,
  ) {
    final expected = _expected(index);
    if (expected == null) return null;
    return probs != null
        ? StringCheck.judge(probs, expected, _expectedNotes(index))
        : ChordJudge.judge(heard.chroma, expected);
  }

  static double _fit(ChordJudgement? j) => switch (j?.verdict) {
    ChordVerdict.good => 2 + j!.inTone,
    ChordVerdict.close => 1 + j!.inTone,
    _ => 0,
  };

  List<int?>? _expectedNotes(int index) => steps[index].isRest
      ? null
      : StringCheck.expectedNotes(shownChord(index), soundShift: soundShift);

  /// 지금 칸의 화면에 보이는 코드 이름.
  String shownChord(int index) => ChordTransposer.transposeChord(
    steps[index].chord,
    shapeShift,
    useFlats: useFlats,
  );

  ChordToneSet? _expected(int index) => steps[index].isRest
      ? null
      : ChordTones.expected(shownChord(index), soundShift: soundShift);

  // ── 조작 ──

  void setBpm(double value) {
    final next = value.clamp(minBpm, maxBpm).roundToDouble();
    if (next == _bpm) return;
    _bpm = next;
    // 치는 도중에 바꾸면 이번 바퀴는 한 가지 빠르기로 친 것이 아니에요.
    if (_running && !_countingIn) _passMixed = true;
    if (_running) audio.setBpm(next);
    notifyListeners();
  }

  void setBeatsPerBar(int value) {
    if (value == _beatsPerBar) return;
    // 코드 길이가 한 마디였으면 새 박자에서도 한 마디로 맞춰요.
    if (_beatsPerChord == _beatsPerBar) _beatsPerChord = value;
    _beatsPerBar = value;
    if (_running) audio.setBeatsPerBar(value);
    notifyListeners();
  }

  void setBeatsPerChord(int value) {
    if (value == _beatsPerChord || value < 1) return;
    _beatsPerChord = value;
    notifyListeners();
  }

  void setSound(bool on) {
    if (on == _sound) return;
    _sound = on;
    if (_running) audio.setSound(on);
    notifyListeners();
  }

  /// 마이크 판정을 켜거나 꺼요. 켤 때 브라우저가 마이크 허락을 물어봐요.
  Future<MicStatus> setMic(bool on) async {
    if (!on) {
      _stopMicLoop();
      audio.stopMic();
      _micOn = false;
      liveChord = null;
      lastTiming = null;
      notifyListeners();
      return MicStatus.ok;
    }
    final status = await audio.startMic();
    if (_disposed) {
      // 마이크를 허용할지 묻는 동안 화면을 나갔어요: 마이크를 켠 채로 두지 않아요.
      audio.stopMic();
      return status;
    }
    if (status != MicStatus.ok) return status;
    _micOn = true;
    if (_running) _startMicLoop();
    notifyListeners();
    return status;
  }

  /// 시작할 칸(또는 연주 중 지금 칸)을 앞뒤로 옮겨요.
  void nudge(int delta) {
    if (steps.isEmpty) return;
    final next = (_step + delta).clamp(0, steps.length - 1);
    if (next == _step) return;
    _step = next;
    _ended = false;
    if (_running && !_countingIn) {
      // 치는 도중에 옮겼으면 옮긴 칸을 지금 박부터 새로 세요 (앞 칸이 쓰던 박을 물려받지 않게).
      // 건너뛴 바퀴는 "끝까지 친 바퀴"로 치지 않아요.
      _stepStartBeat = _beat;
      _stepStartTime = _lastBeatTime;
      _passJumped = true;
      _earlyHit = null;
    }
    _resetStepListening();
    _summary = null;
    notifyListeners();
  }

  void start() {
    if (_running || steps.isEmpty) return;
    if (_calibrator != null) _endCalibration();
    if (_probe != null) endProbe();
    final loop = this.loop;
    if (loop != null) {
      // 구간 밖에 있으면 구간의 처음부터.
      if (_step < loop.$1 || _step > loop.$2) _step = loop.$1;
    } else if (_step >= steps.length - 1 && (results.isNotEmpty || _ended)) {
      // 곡을 끝까지 친 뒤에 다시 시작하면 처음부터 (마이크를 안 써서 기록이 없어도).
      _step = 0;
    }
    _ended = false;
    results.removeWhere((index, _) => index >= _step);
    _listener.reset();
    _passStart = _step;
    _passMixed = false;
    _passJumped = false;
    _lapsThisRun = 0;
    _earlyHit = null;
    _countInEnd = _beatsPerBar;
    _summary = null;
    lastTiming = null;
    liveChord = null;
    _running = true;
    _countingIn = true;
    _beat = -1;
    audio.start(
      bpm: _bpm,
      beatsPerBar: _beatsPerBar,
      sound: _sound,
      onBeat: _onBeat,
    );
    if (!latencyCustom) _latency = audio.outputLatency;
    if (_micOn) _startMicLoop();
    notifyListeners();
  }

  void stop() {
    if (!_running) return;
    // 치다 만 칸은 코드를 판정하지 못했으니, 그 칸에서 잡힌 "친 순간"도 기록하지 않아요
    // (멈춤 버튼을 누르는 소리가 "어긋난 박"으로 남지 않게).
    if (_micOn && !_countingIn) {
      final unfinished = results[_step];
      if (unfinished != null && unfinished.chord == null) results.remove(_step);
    }
    // 중간에 멈춰도, 그때까지 판정한 것이 있으면 결과를 남겨요.
    if (results.isNotEmpty) {
      _summary = PracticeSummary.of(results.values);
      _recordPass(_step, complete: false);
    } else {
      // 구간을 다 치고 다음 바퀴를 기다리던 중이면, 방금 친 바퀴가 결과예요.
      _summary = _loopStart != null && _lapsThisRun > 0
          ? _passes.last.summary
          : null;
    }
    _running = false;
    _beat = -1;
    audio.stop();
    _stopMicLoop();
    liveChord = null;
    notifyListeners();
  }

  void toggle() => _running ? stop() : start();

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    audio.stop();
    _stopMicLoop();
    audio.stopMic();
    super.dispose();
  }

  // ── 박 세기 ──

  void _onBeat(int beat, double time) {
    if (!_running) return;
    _beat = beat;
    _lastBeatTime = time;

    if (_countingIn && beat < _countInEnd) {
      // 예비박
      notifyListeners();
      return;
    }
    if (_countingIn) {
      _countingIn = false;
      _stepStartBeat = beat;
      _stepStartTime = time;
      _resetStepListening();
    } else if (beat - _stepStartBeat >= lengthOf(_step) &&
        !_canHearNext(_step)) {
      if (!_advance(beat, time)) return;
    }
    notifyListeners();
  }

  /// 지금 칸을 마치고 다음 칸으로 넘어가요. 마지막 칸이었으면 연습을 끝내고 false.
  bool _advance(int beat, double time) {
    _finishStep();
    final loop = this.loop;
    if (loop != null && _step >= loop.$2) {
      // 구간의 끝: 이번 바퀴를 기록하고, 예비박 뒤에 구간의 처음으로 돌아가요.
      if (_recordPass(_step)) _lapsThisRun++;
      _earlyHit = null;
      results.removeWhere((index, _) => index >= loop.$1 && index <= loop.$2);
      _step = loop.$1;
      _passStart = _step;
      _passMixed = false;
      _passJumped = false;
      _countingIn = true;
      // 예비박은 적어도 두 박, 그리고 마디의 첫 박(센 박)에서 다시 시작하게 맞춰요.
      final bar = _beatsPerBar;
      _countInEnd = ((beat + 2 + bar - 1) ~/ bar) * bar;
      _resetStepListening();
      lastTiming = null;
      return true;
    }
    if (_step >= steps.length - 1) {
      _finish();
      return false;
    }
    _step++;
    _stepStartBeat = beat;
    _stepStartTime = time;
    _resetStepListening();
    // 첫 박 바로 앞에서 친 소리는 이 칸을 조금 일찍 친 거예요.
    final early = _earlyHit;
    _earlyHit = null;
    if (early != null) _noteStart(early);
    return true;
  }

  /// 코드를 바꾼 뒤 첫 박에서 이만큼(초) 넘게 지나서 치면 "늦게 바꿨다"고 봐요:
  /// 4분의 1박, 빠른 곡에서도 적어도 0.12초.
  static double lateStartWindow(double interval) =>
      interval * 0.25 > 0.12 ? interval * 0.25 : 0.12;

  /// [index]번 칸에서 "코드를 제때 바꿨는지"를 잴 수 있는지:
  /// 앞 칸과 코드가 다르고, 이번 바퀴에서 앞 칸부터 이어서 쳤을 때만.
  bool _measuresStart(int index) =>
      index > _passStart &&
      !_followBySound &&
      !steps[index].isRest &&
      !steps[index - 1].isRest &&
      steps[index].chord != steps[index - 1].chord;

  /// 친 순간([at], 보정한 시각)이 지금 칸의 첫 타격이면 얼마나 늦었는지 적어요.
  void _noteStart(double at) {
    final interval = 60 / _bpm;
    // 칸의 마지막 박 끝자락에서 친 것은 다음 칸의 첫 박을 조금 일찍 친 거예요.
    if (_beat - _stepStartBeat >= lengthOf(_step) - 1 &&
        at >= _lastBeatTime + interval * 0.75) {
      _earlyHit = at;
      return;
    }
    if (!_measuresStart(_step)) return;
    final result = results[_step] ??= StepResult();
    if (result.startBeats != null) return;
    final delay = at - _stepStartTime;
    result.startBeats = delay / interval;
    result.lateStart = delay > lateStartWindow(interval);
  }

  /// 방금 친 바퀴([_passStart]부터 [to]까지)를 기록에 남겨요. 판정한 것이 없으면 안 남겨요.
  bool _recordPass(int to, {bool complete = true}) {
    final kept = {
      for (final e in results.entries)
        if (e.key >= _passStart && e.key <= to) e.key: e.value,
    };
    if (kept.isEmpty) return false;
    final record = PassRecord(
      from: _passStart,
      to: to,
      bpm: _bpm,
      results: kept,
      summary: PracticeSummary.of(
        kept.values,
        playable: _playableIn(_passStart, to),
      ),
      complete: complete && !_passJumped,
      steady: !_passMixed,
    );
    _passes.add(record);
    newPasses.add(record);
    return true;
  }

  /// [from]번부터 [to]번 칸까지에서 쳐야 하는 코드 수 (쉼은 빼요).
  int _playableIn(int from, int to) {
    var n = 0;
    for (var i = from; i <= to && i < steps.length; i++) {
      if (!steps[i].isRest) n++;
    }
    return n;
  }

  /// 곡의 끝까지 쳐서 저절로 끝났는지 (다시 시작하면 처음부터 치게).
  bool _ended = false;

  void _finish() {
    _ended = true;
    _summary = PracticeSummary.of(results.values);
    _recordPass(_step);
    _running = false;
    _beat = -1;
    audio.stop();
    _stopMicLoop();
    liveChord = null;
    notifyListeners();
  }

  // ── 마이크 판정 ──

  /// 코드가 바뀐 직후에는 앞 코드 소리가 남아 있어서, 이만큼 지난 뒤부터 들어요.
  static const _settle = 0.3;

  /// 코드 판정용 분석을 하는 간격(초).
  static const _chromaEvery = 0.09;

  void _startMicLoop() {
    _micTimer?.cancel();
    _onsets = null;
    _micTimer = Timer.periodic(
      const Duration(milliseconds: 15),
      (_) => _listen(),
    );
  }

  void _stopMicLoop() {
    _micTimer?.cancel();
    _micTimer = null;
  }

  void _resetStepListening() {
    _chromaSum.fillRange(0, 12, 0);
    _chromaFrames = 0;
    _noteAccumulator.reset();
    _nextHeard = 0;
    liveChord = null;
  }

  /// 마이크 소리를 지금 한 번 읽고 판정해요 (테스트에서 직접 불러요).
  @visibleForTesting
  void listenNow() => _listen();

  void _listen() {
    final frame = audio.read();
    if (frame == null) return;
    final detector = _onsets ??= OnsetDetector(frame.sampleRate);
    final hits = detector.process(frame.samples, frame.endTime);

    final calibrator = _calibrator;
    if (calibrator != null) {
      // 첫 박 소리가 난 뒤부터 들어요.
      if (_beat < 0 || hits.isEmpty) return;
      for (final hit in hits) {
        calibrator.addHit(
          onset: hit,
          lastBeat: _lastBeatTime,
          interval: 60 / calibrationBpm,
        );
      }
      if (calibrator.done) {
        final measured = calibrator.result;
        calibrationOk = measured != null;
        _endCalibration();
        if (measured != null) setLatency(measured);
      }
      notifyListeners();
      return;
    }

    final probe = _probe;
    if (probe != null) {
      // 조용한 조각도 분석해요: 앞에 튕긴 줄이 작게 남아 울리는 크기를 알아야
      // 그 소리를 "옆줄을 쳤다"로 잘못 보지 않아요.
      final faint = NoteSpectrum.analyze(
        frame.samples,
        frame.sampleRate,
        silenceRms: 0,
      );
      final heard = faint != null && faint.strength >= NoteSpectrum.silence
          ? faint
          : null;
      final probs = heard == null
          ? null
          : _listener.hear(heard.notes, frame.endTime);
      if (probe.add(frame.endTime, hits, probs, levels: faint?.levels)) {
        notifyListeners();
      }
      return;
    }

    if (_countingIn || !_running) return;
    var changed = false;

    for (final hit in hits) {
      final t = TimingJudge.judge(
        onset: hit - latency,
        lastBeat: _lastBeatTime,
        interval: 60 / _bpm,
      );
      (results[_step] ??= StepResult()).timings.add(t);
      lastTiming = t;
      changed = true;
      _noteStart(hit - latency);
    }

    if (frame.endTime - _lastChromaTime >= _chromaEvery) {
      _lastChromaTime = frame.endTime;
      final heard = NoteSpectrum.analyze(frame.samples, frame.sampleRate);
      final probs = heard != null && _judgeMode == JudgeMode.model
          ? _listener.hear(heard.notes, frame.endTime)
          : null;
      final live = heard == null ? null : _judgeFrame(_step, heard, probs);

      // 판정용으로 모으기 (코드가 바뀐 직후의 소리는 빼요)
      if (heard != null &&
          live != null &&
          frame.endTime - _stepStartTime >= _settle) {
        if (probs != null) {
          _noteAccumulator.add(probs);
        } else {
          // 크게 들린 순간일수록 더 믿어요 (잦아든 끝소리나 주변 소리에 덜 흔들리게).
          final chroma = heard.chroma;
          for (var i = 0; i < 12; i++) {
            _chromaSum[i] += chroma[i] * heard.strength;
          }
          _chromaFrames++;
        }
      }
      if (live?.verdict != liveChord?.verdict ||
          live?.badStrings.length != liveChord?.badStrings.length) {
        changed = true;
      }
      liveChord = live;

      // 소리로 따라가기: 다음 코드가 지금 코드보다 또렷하게 들리면 넘어가요.
      if (heard != null && _canHearNext(_step)) {
        final next = _judgeFrame(_step + 1, heard, probs);
        final nextFits =
            (next?.verdict == ChordVerdict.good ||
                next?.verdict == ChordVerdict.close) &&
            _fit(next) > _fit(live);
        _nextHeard = nextFits ? _nextHeard + 1 : 0;
        if (_nextHeard >= _nextHeardNeeded) {
          _advance(_beat, frame.endTime);
          changed = true;
        }
      }
    }
    if (changed) notifyListeners();
  }

  /// 판정하려면 적어도 이만큼은 들어야 해요 (한 번이 약 0.09초).
  /// 코드가 너무 짧거나 소리가 금방 끊겨서 이보다 적게 들었으면 "판정 못 함"으로 남겨요.
  static const minJudgeFrames = 2;

  /// 지금 칸을 마치면서, 그동안 들은 소리를 모아 코드를 판정해요.
  void _finishStep() {
    if (!_micOn) return;
    final expected = _expected(_step);
    if (expected == null) return;
    final result = results[_step] ??= StepResult();
    final frames = _judgeMode == JudgeMode.model
        ? _noteAccumulator.frames
        : _chromaFrames;
    final chord = frames > 0 && frames < minJudgeFrames
        ? const ChordJudgement(ChordVerdict.unsure)
        : _judgeMode == JudgeMode.model
        ? StringCheck.judge(
            _noteAccumulator.frames == 0 ? null : _noteAccumulator.heard,
            expected,
            _expectedNotes(_step),
          )
        : ChordJudge.judge(_chromaFrames == 0 ? null : _chromaSum, expected);
    result.chord = chord;
    if (!chord.verdict.judged) {
      // 기타 소리를 확인하지 못한 칸에서 잡힌 "친 순간"은 말소리나 주변 소리일 수
      // 있어서, 박자와 코드 바꾸기 기록에도 넣지 않아요.
      result.timings.clear();
      result.startBeats = null;
      result.lateStart = null;
    }
  }
}
