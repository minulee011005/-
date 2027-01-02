import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../chord/chord_transposer.dart';
import 'audio/practice_audio_base.dart';
import 'chord_judge.dart';
import 'chord_tones.dart';
import 'dsp/click_echo.dart';
import 'dsp/input_level.dart';
import 'dsp/note_spectrum.dart';
import 'dsp/onset_detector.dart';
import 'latency_calibrator.dart';
import 'model/note_model.dart';
import 'practice_timeline.dart';
import 'string_check.dart';
import 'string_probe.dart';
import 'strum_pattern.dart';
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

  /// [startBeats]를 잴 때 "이 기기에서 늘 밀리는 정도"로 보고 뺀 값(초)과 그때의
  /// 한 박 길이(초). 나중에 밀리는 정도를 더 잘 알게 되면 다시 볼 때 써요.
  double startShift = 0;
  double startInterval = 0;

  /// 그 값들을 적은 때의 박자 보정이 몇 번째 것인지. 박자 보정이 바뀌면 그 전의
  /// 값과는 견줄 수 없어요.
  int startEpoch = 0;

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
    this.betweenStrums = 0,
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

  /// 박자 눈금 가까이에서 친 타격 수와 그 가운데 정박 수 ([TimingScore]).
  final int strums, onTimeStrums;

  /// 눈금 사이에서 쳐서 (16분음표 등) 박자 점수에 넣지 않은 타격 수.
  final int betweenStrums;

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
  /// [shift]: 이 기기에서 친 것이 늘 밀리는 정도(초). 이번에 친 것만으로 알 수 없을 때 써요.
  /// [swing]: 조금 전까지 스윙으로 치고 있었으면 뒤 박을 늦춘 정도 (눈금 간격의 몇 배).
  /// [firstHits], [known]: 밀린 정도를 찾을 때 쓰는 것들 ([TimingScore.estimate]의
  /// starts, known). 화면에서 찾은 값과 요약이 같은 쪽을 보게 같이 넘겨요.
  factory PracticeSummary.of(
    Iterable<StepResult> results, {
    int playable = 0,
    double shift = 0,
    double swing = 0,
    double swingAt = 0,
    List<double> firstHits = const [],
    double? known,
  }) {
    var judged = 0, good = 0, close = 0, unheard = 0;
    var starts = 0, lateStarts = 0;
    final timings = <TimingJudgement>[];
    for (final r in results) {
      final c = r.chord;
      if (c != null && !c.verdict.judged) unheard++;
      if (c != null && c.verdict.judged) {
        judged++;
        if (c.verdict == ChordVerdict.good) good++;
        if (c.verdict == ChordVerdict.close) close++;
      }
      timings.addAll(r.timings);
      if (r.lateStart != null) {
        starts++;
        if (r.lateStart!) lateStarts++;
      }
    }
    final score = TimingScore.of(
      timings,
      fallbackShift: shift,
      fallbackSwing: swing,
      fallbackSwingAt: swingAt,
      starts: firstHits,
      known: known,
    );
    return PracticeSummary(
      judgedChords: judged,
      goodChords: good,
      closeChords: close,
      strums: score.counted,
      onTimeStrums: score.onTime,
      betweenStrums: score.between,
      meanOffsetMs: score.counted == 0
          ? null
          : (score.meanOffset * 1000).round(),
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
    this._strum,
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
    _flushPending();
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
    // 보정값이 바뀌었으니, 그 전에 친 것으로 찾아 둔 "밀린 정도"는 버려요.
    _forgetTimingShift();
    notifyListeners();
  }

  // ── 메트로놈 소리의 되울림으로 기기 지연 재기 ──

  final _echo = ClickEcho();

  /// 메트로놈 소리가 스피커에서 마이크로 되돌아오는 데 걸린 시간에서, 기기가 알려 주는
  /// 스피커 지연을 뺀 나머지(초). 마이크 쪽 지연처럼 기기가 알려 주지 않는 부분이에요.
  /// 되울림이 안 들렸으면 (이어폰, 메트로놈 소리 끔) null.
  double? _echoExtra;
  int _echoLocks = 0;

  /// 메트로놈 되울림으로 잰 기기 지연(초). 잰 적이 없으면 null.
  double? get echoLatency =>
      _echoExtra == null ? null : audio.outputLatency + _echoExtra!;

  /// 잰 값이 지금 쓰는 보정과 이만큼 넘게 다를 때만 보정을 바꿔요 (초).
  static const _echoChange = 0.012;

  /// 이번에 시작한 뒤로 되울림을 들었는지. 전에 잰 값은 보정의 바탕으로만 쓰고
  /// (이어폰을 꽂았을 수 있으니) 밀린 정도를 읽는 기준으로는 쓰지 않아요.
  bool _echoFresh = false;

  /// 보정을 직접 정하지 않았을 때 쓸 값: 기기가 알려 주는 스피커 지연에,
  /// 되울림으로 잰 나머지를 더한 것.
  double get _deviceLatency =>
      (audio.outputLatency + (_echoExtra ?? 0)).clamp(0.0, 0.5);

  /// 방금 되울림으로 잰 기기 지연 가운데 박자 보정([latency])에 아직 안 들어간 만큼(초).
  /// 이번에 되울림을 못 들었으면 null. 친 박자에서 찾는 밀린 정도는 이 언저리에 있어요.
  double? get _knownShift => _echoFresh ? _deviceLatency - _latency : null;

  /// 코드가 바뀐 칸의 첫 타격으로 "어느 쪽이 박 위인지"를 가릴지. 기기 지연을 모르면
  /// 쓰지 않아요: 소리가 늦게 들어오는 기기에서는 코드를 바꾸기 직전에 친 16분음표가
  /// 첫 박 자리에 들어와서, 제대로 찾은 값을 반 칸 틀리게 옮겨 버려요.
  /// 되울림으로 쟀으면 그 값으로 가리니까 필요 없고, 박자 보정을 직접 맞춘 기기에서만 써요.
  List<double> get _firstHits =>
      latencyCustom && !_echoFresh ? _recentStarts : const [];

  /// [results]를 지금 아는 밀린 정도·스윙으로 요약해요.
  PracticeSummary summarize(Iterable<StepResult> results, {int playable = 0}) =>
      PracticeSummary.of(
        results,
        playable: playable,
        shift: _timingShift,
        swing: _timingSwing,
        swingAt: _timingSwingAt,
        firstHits: _firstHits,
        known: _knownShift,
      );

  /// 되울림으로 새로 잰 값이 있으면 써요.
  ///
  /// 예비박 동안이면 박자 보정을 그 값으로 바꿔요 (보정을 직접 정했으면 그대로 둬요).
  /// 치는 도중에는 보정을 바꾸지 않아요: 그 앞에서 잰 박자와 섞이니까요. 대신 그 차이를
  /// "이 기기에서 늘 밀리는 정도"([timingShift])로 써서 바로 맞춰 듣고, 다음 예비박이나
  /// 다음에 시작할 때 보정으로 옮겨요.
  void _useEcho() {
    final heard = _echo.delay;
    if (heard == null || _echo.locks == _echoLocks) return;
    _echoLocks = _echo.locks;
    _echoExtra = heard - audio.outputLatency;
    _echoFresh = true;
    if (latencyCustom) return;
    final gap = _deviceLatency - _latency;
    if (gap.abs() <= _echoChange) return;
    if (_countingIn) {
      _latency = _deviceLatency;
      _forgetTimingShift();
      notifyListeners();
      return;
    }
    // 이미 찾아 둔 값이 있으면 잰 값 쪽의 것으로 다시 읽고, 없으면 잰 값을 그대로 써요.
    final found = TimingScore.estimate(
      _recentHits,
      notByChance: _sureShift,
      known: gap,
    );
    final next = found?.shift ?? gap;
    if ((next - _timingShift).abs() < 0.001) return;
    _timingShift = next;
    _timingShiftWide = next;
    if (found != null) _timingShiftPeriod = found.period;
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
      _inputLevel.reset();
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
      _inputLevel.reset();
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

  /// 코드 바꾸기 훈련 창(또는 전환 고르는 창)이 열려 있는지. 열려 있는 동안에는
  /// 곡 화면이 연습 결과 창을 그 위에 띄우지 않아요.
  bool drillOpen = false;

  /// 시작한 뒤로 몇 번째 박인지 (예비박부터 0, 1, 2, ...). 시작 전이면 -1.
  int get beat => _beat;

  StrumPattern? _strum;

  /// 화면에 보여 줄 스트로크 패턴. 고르지 않았거나, 골라 둔 패턴이 지금 박자와
  /// 박 수가 다르면 null. 보여 주기만 하고 판정에는 쓰지 않아요.
  StrumPattern? get strum => _strum?.beats == _beatsPerBar ? _strum : null;

  /// 골라 둔 패턴을 글자로 적은 것 (지금 박자와 안 맞아서 안 보이는 것도). 없으면 null.
  String? get strumCode => _strum?.code;

  void setStrum(StrumPattern? pattern) {
    if (pattern == _strum) return;
    _strum = pattern;
    notifyListeners();
  }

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

  /// 작게 들어오는 마이크 소리를 알맞은 크기로 키우는 것.
  final _inputLevel = InputLevel();

  /// 마이크가 켜져 있는 동안 이 화면의 다른 듣기(코드 바꾸기 훈련)가 이어받아 쓰게 내줘요.
  InputLevel get inputLevel => _inputLevel;

  /// 지금 마이크 소리를 몇 배로 키워서 듣고 있는지 (1이면 그대로).
  @visibleForTesting
  double get inputGain => _inputLevel.gain;
  double _lastChromaTime = 0;
  final Float64List _chromaSum = Float64List(12);
  int _chromaFrames = 0;
  final _noteAccumulator = NoteAccumulator();

  /// 기타 조율이 표준에서 얼마나 틀어졌는지 (치는 소리를 들으면서 어림해요).
  /// 연습 화면을 여는 동안 계속 이어서 써요: 조율은 곡 도중에 바뀌지 않으니까요.
  final tuning = Tuning();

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

  /// 끄면 운지 사전의 운지와 견주지 않고, 코드의 구성음이 들렸는지만 봐요.
  /// 운지가 적혀 있지 않은 녹음으로 잴 때 써요 (tool/eval_practice.dart).
  bool useFingering = true;

  List<int?>? _expectedNotes(int index) => steps[index].isRest || !useFingering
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
    // 눈금 간격이 달라지니 새로 모아요 (찾아 둔 밀린 정도는 기기의 것이라 그대로 써요).
    // 스윙은 박 안에서의 자리로 기억하는 것이라 새 빠르기에서 다시 찾아요.
    _recentHits.clear();
    _recentStarts.clear();
    _timingSwing = 0;
    _timingSwingAt = 0;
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
      // 끝소리를 듣던 칸은 지금까지 들은 것으로 판정해요 (더는 들을 수 없으니까요).
      _flushPending();
      _stopMicLoop();
      audio.stopMic();
      _inputLevel.reset();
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
      _inputLevel.reset();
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
    _flushPending();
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
    _startNotedBeat = -1; // 박 번호는 시작할 때마다 0부터 다시 세요.
    _echoFresh = false;
    _ending = false;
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
    // (브라우저가 알려 주는 값은 조금씩 흔들려요. 1ms 넘게 달라졌을 때만 바뀐 것으로 봐요.)
    if (!latencyCustom && (_latency - _deviceLatency).abs() > 0.001) {
      // 기기가 알려 주는 스피커 지연이 달라졌으면 (블루투스를 연결했다든지),
      // 그 전의 보정값으로 찾아 둔 "밀린 정도"는 맞지 않아요.
      // 치는 도중에 메트로놈 되울림으로 잰 값도 여기서 (다음에 시작할 때) 써요.
      _latency = _deviceLatency;
      _forgetTimingShift();
    }
    if (_micOn) _startMicLoop();
    notifyListeners();
  }

  void stop() {
    if (!_running) return;
    _flushPending();
    // 곡의 마지막 칸의 끝소리를 듣던 중이었으면 방금 끝났어요.
    if (!_running) return;
    // 치다 만 칸은 코드를 판정하지 못했으니, 그 칸에서 잡힌 "친 순간"도 기록하지 않아요
    // (멈춤 버튼을 누르는 소리가 "어긋난 박"으로 남지 않게).
    if (_micOn && !_countingIn) {
      final unfinished = results[_step];
      if (unfinished != null && unfinished.chord == null) results.remove(_step);
    }
    // 중간에 멈춰도, 그때까지 판정한 것이 있으면 결과를 남겨요.
    if (results.isNotEmpty) {
      _recheckStarts(results.values);
      _summary = summarize(results.values);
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
    _inputLevel.reset();
    super.dispose();
  }

  // ── 박 세기 ──

  void _onBeat(int beat, double time) {
    if (!_running || _ending) return;
    _beat = beat;
    _lastBeatTime = time;
    if (_sound && _micOn) {
      // 첫 박은 높은 음으로 울려요 (web/practice.js).
      _echo.beat(time, accent: beat % _beatsPerBar == 0, interval: 60 / _bpm);
    }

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
    final loop = this.loop;
    // 늦게 들어오는 끝소리까지 듣고 나서 판정해요. 구간이나 곡의 마지막 칸도 그래요:
    // 그 끝소리는 예비박 동안(또는 곡이 끝난 바로 뒤)에 들어와요.
    final late = _micOn ? _heardLate : 0.0;
    _finishStep(until: late > 0 ? time + late : null);
    if (loop != null && _step >= loop.$2) {
      // 구간의 끝: 이번 바퀴를 기록하고, 예비박 뒤에 구간의 처음으로 돌아가요.
      final to = _step;
      void close() {
        if (_recordPass(to)) _lapsThisRun++;
        results.removeWhere((index, _) => index >= loop.$1 && index <= loop.$2);
      }

      if (_pendingStep != null) {
        _afterPending = close;
      } else {
        close();
      }
      _earlyHit = null;
      _step = loop.$1;
      _passStart = _step;
      _passMixed = false;
      _passJumped = false;
      _countingIn = true;
      // 예비박은 적어도 두 박, 그리고 마디의 첫 박(센 박)에서 다시 시작하게 맞춰요.
      final bar = _beatsPerBar;
      _countInEnd = ((beat + 2 + bar - 1) ~/ bar) * bar;
      _resetStepListening(keepHeard: _pendingStep != null);
      lastTiming = null;
      return true;
    }
    if (_step >= steps.length - 1) {
      if (_pendingStep != null) {
        // 메트로놈은 멈추고, 마지막 칸의 끝소리만 마저 들은 뒤에 끝내요.
        _ending = true;
        _afterPending = _finish;
        audio.stop();
        notifyListeners();
      } else {
        _finish();
      }
      return false;
    }
    _step++;
    _stepStartBeat = beat;
    _stepStartTime = time;
    _resetStepListening(keepHeard: _pendingStep != null);
    // 첫 박 바로 앞에서 친 소리는 이 칸을 조금 일찍 친 거예요.
    final early = _earlyHit;
    _earlyHit = null;
    if (early != null) _noteStart(early);
    return true;
  }

  /// 이 화면에서 가장 최근에 친 것들. 기기 지연처럼 늘 같은 만큼 밀리는 것을 찾는 데 써요.
  final _recentHits = <TimingJudgement>[];
  static const _recentHitsKept = 48;
  double _timingShift = 0;

  /// 이 기기에서 친 것이 늘 밀리는 정도(초, 양수면 늦게). 박자 보정([latency])을 하고도
  /// 남은 것이에요. 아직 충분히 치지 않았거나 친 것이 한곳에 모이지 않으면 0.
  ///
  /// 바퀴마다 새로 찾지 않고 이어서 써요: 구간 반복은 한 바퀴에 몇 번 안 쳐서
  /// 그 바퀴만으로는 찾을 수 없어요.
  double get timingShift => _timingShift;

  /// [_timingShift]를 어느 간격까지만 아는지 (초). 아직 찾지 못했으면 0.
  /// 느린 빠르기에서 찾은 값일수록 눈금이 넓어서 더 믿을 만해요.
  double _timingShiftPeriod = 0;

  /// 요즘 뒤 박("엔")을 늘 늦춰 치고 있으면 (스윙) 그 정도: 눈금 간격의 몇 배인지.
  /// 그리고 그때 제자리에 친 무리가 박 하나 안에서 어디에 있는지(초). 어느 것이 늦춰 친
  /// 것인지 가릴 때 써요 ([TimingScore.estimate]).
  double _timingSwing = 0, _timingSwingAt = 0;
  double get timingSwing => _timingSwing;
  double get timingSwingAt => _timingSwingAt;

  /// 박자 보정이 바뀔 때마다 올라가요 ([StepResult.startEpoch]).
  int _shiftEpoch = 0;

  /// 밀린 정도는 이만큼 뚜렷하게 모여 있을 때만 믿어요. 칠 때마다 다시 보니까
  /// ([TimingScore.estimate]의 기본값으로는 아무 때나 쳐도 100번쯤 치면 넷 중 셋이 걸려요.)
  static const _sureShift = 6.0;

  /// [_timingShiftPeriod]만큼 넓은 눈금에서 마지막으로 찾은 값. 더 촘촘한 눈금에서 찾은
  /// 값은 이것과 이어지게 읽어요 (방금 읽은 값에 이어 붙이면 반 칸씩 계속 옮겨 갈 수 있어요).
  double _timingShiftWide = 0;

  /// 코드가 바뀐 칸에서 처음 친 것이 그 칸의 첫 박에서 얼마나 떨어져 있었는지 (초, 밀린
  /// 만큼을 빼기 전). 16분음표를 섞어 치면 "박 위"와 "반 칸 옆" 가운데 어느 쪽이 제자리인지
  /// 친 것만으로는 알 수 없는데, 코드는 보통 박 위에서 바꿔 치니까 이것으로 가려요.
  final _recentStarts = <double>[];
  static const _recentStartsKept = 12;
  @visibleForTesting
  List<double> get recentStarts => List.unmodifiable(_recentStarts);

  /// 첫 타격을 이미 적은 칸이 시작한 박.
  int _startNotedBeat = -1;

  /// 친 순간([raw], 밀린 만큼을 빼기 전)이 코드가 바뀐 칸의 첫 타격이면 적어 둬요.
  void _noteFirstHit(double raw) {
    final interval = 60 / _bpm;
    final loop = this.loop;
    // 다음 칸의 첫 박 바로 앞(눈금 4분의 1 안)에서 친 것은 다음 칸 것.
    final nextBeat = _stepStartBeat + lengthOf(_step);
    final nextTime = _lastBeatTime + (nextBeat - _beat) * interval;
    final int beat;
    final double start;
    if (raw >= nextTime - interval / 8 &&
        _step + 1 < steps.length &&
        (loop == null || _step < loop.$2) &&
        !_canHearNext(_step) &&
        _measuresStart(_step + 1)) {
      beat = nextBeat;
      start = nextTime;
    } else if (_measuresStart(_step) && raw >= _stepStartTime - interval / 8) {
      beat = _stepStartBeat;
      start = _stepStartTime;
    } else {
      return;
    }
    if (beat == _startNotedBeat) return;
    _startNotedBeat = beat;
    _recentStarts.add(raw - start);
    if (_recentStarts.length > _recentStartsKept) _recentStarts.removeAt(0);
  }

  void _forgetTimingShift() {
    _recentHits.clear();
    _recentStarts.clear();
    _timingShift = 0;
    _timingShiftWide = 0;
    _timingShiftPeriod = 0;
    _timingSwing = 0;
    _timingSwingAt = 0;
    _shiftEpoch++;
  }

  void _noteHit(TimingJudgement t) {
    _recentHits.add(t);
    if (_recentHits.length > _recentHitsKept) _recentHits.removeAt(0);
    final known = _knownShift;
    final found = TimingScore.estimate(
      _recentHits,
      notByChance: _sureShift,
      starts: _firstHits,
      known: known,
    );
    if (found == null) return;
    _timingSwing = found.swing;
    _timingSwingAt = found.swingAt;
    // 기기 지연을 쟀으면 그 언저리의 값으로 이미 읽었으니 그대로 써요.
    if (known != null || found.period >= _timingShiftPeriod - 1e-9) {
      // 처음 찾았거나, 찾아 둔 값만큼은 넓은 눈금에서 찾은 값: 그대로 써요.
      // (같은 빠르기에서는 늘 이쪽이라, 잘못 잡힌 값이 있어도 제대로 치면 바로 고쳐져요.)
      _timingShift = found.shift;
      _timingShiftWide = found.shift;
      _timingShiftPeriod = found.period;
      return;
    }
    // 더 촘촘한 눈금(빠른 빠르기, 16분음표)에서 찾은 값: 눈금 한 칸 차이 나는 값은 소리로
    // 가를 수 없으니, 넓은 눈금에서 찾아 둔 값과 이어지는 쪽으로 읽어요
    // (빠르기를 올렸다고 150ms 늦던 기기가 40ms 이른 기기가 되지는 않아요).
    _timingShift = TimingScore.nearest(
      found.shift,
      found.period,
      _timingShiftWide,
    );
  }

  /// 화면에 바로 보여 줄 박자 판정. 친 것들이 전체적으로 밀려 있으면 (기기 지연 등)
  /// 그만큼 맞춰서 보여 줘요 ([timingShift]). 스윙으로 치고 있으면 뒤 박은 늦춘 자리를
  /// 기준으로 봐요. 칸에 적어 두는 값은 맞추기 전의 것이에요.
  TimingJudgement _centered(TimingJudgement t) {
    if (_timingShift == 0 && _timingSwing == 0) return t;
    final offset = TimingScore.centered(
      t,
      _timingShift,
      swing: _timingSwing,
      swingAt: _timingSwingAt,
    );
    return TimingJudgement(
      offset,
      TimingJudge.verdictOf(offset, t.grid),
      grid: t.grid,
      offBeat: t.offBeat,
    );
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

  /// 이 칸에서 "앞 칸의 코드를 떠나 이 칸의 코드로 넘어온 소리"를 처음 들은 때
  /// (보정한 시각). 아직 못 들었으면 null.
  double? _movedAt;

  /// 그때 "제때 쳐야 하는 자리"(칸의 첫 박 언저리)의 소리 세기가 새 코드가 들린 때의
  /// 몇 배였는지. 0에 가까우면 그 자리에서는 안 친 거예요 (손을 옮기느라 비운 것).
  double _startLevel = 0;

  /// 소리 조각은 0.37초 길이라서, 앞 코드가 울리는 위에 새 코드를 치면 조각의 대부분이
  /// 새 코드로 찬 뒤에야 (친 지 0.3초쯤 뒤) 새 코드로 들려요. 그래서 "제때"의 끝에서
  /// 이만큼(초) 뒤에 끝난 조각까지 봐요. (녹음으로 재서 고른 값: tool/eval_practice.dart)
  static const _heardLag = 0.25;

  /// 첫 박 언저리의 소리 세기가 새 코드가 들린 때의 이 비율보다 작으면, 그 자리는
  /// 비어 있었다고 봐요. 조용하다가 친 소리는 금방 새 코드로 들려서, 이걸 안 보면
  /// 늦게 친 것도 "제때 들렸다"가 돼요.
  static const _quietRatio = 0.1;

  /// [frame] 안에서 [from]~[to](마이크 시각, 초) 사이의 소리 세기가, 조각에서 가장 크게
  /// 들린 0.1초의 몇 배인지. 그 자리가 조각에 거의 안 들어 있으면 1.
  /// (조각의 끝부분과 견주면 안 돼요: 새 코드의 음을 미리 한 번 치고 손을 뗀 뒤라면
  /// 끝부분도 조용해서, 비어 있던 첫 박이 "끝부분만큼은 들렸다"가 돼요.)
  /// [_levelIn]에서 조각의 끝부분이 가장 컸던 소리의 이 배수보다 조용하면, 끝부분 대신
  /// 가장 컸던 소리의 이 배수와 견줘요. 늘 가장 컸던 소리와 견주면(1) 제때 바꾼 것을
  /// "늦게 바꿈"이라고 하는 일이 7.9% → 10.8%로 늘었어요 (GuitarSet 녹음).
  static const _faded = 0.1;

  ///
  /// 세기는 낮은 소리([OnsetDetector.cutoffHz] 아래)에서만 재요. 메트로놈 소리(2600Hz 이상)가
  /// 스피커에서 마이크로 크게 들어오면 (휴대폰은 스피커가 마이크 바로 옆에 있어요), 비어 있던
  /// 첫 박 자리가 "소리가 있었다"로 보여서 늦게 바꾼 것을 놓쳐요.
  static double _levelIn(AudioFrame frame, double from, double to) {
    final rate = frame.sampleRate;
    final x = _lowOnly(frame.samples, rate);
    int at(double t) =>
        (x.length - (frame.endTime - t) * rate).round().clamp(0, x.length);
    double level(int a, int b) {
      if (b <= a) return 0;
      var sum = 0.0;
      for (var i = a; i < b; i++) {
        sum += x[i] * x[i];
      }
      return sum / (b - a);
    }

    final a = at(from), b = at(to);
    if (b - a < 0.03 * rate) return 1;
    final block = (0.1 * rate).round();
    var loudest = 0.0;
    for (var i = 0; i < x.length; i += block ~/ 2) {
      final end = math.min(i + block, x.length);
      loudest = math.max(loudest, level(math.max(0, end - block), end));
    }
    // 보통은 조각의 끝부분(새 코드가 들리고 있는 지금)과 견줘요. 지금이 훨씬 조용하면
    // (새 코드의 음을 미리 한 번 치고 손을 뗀 것) 가장 컸던 소리의 [_faded]배와 견줘요.
    final tail = level(x.length - block, x.length);
    final against = math.max(tail, loudest * _faded);
    return against > 0 ? level(a, b) / against : 0;
  }

  /// [samples]에서 낮은 소리만 남긴 것 (친 순간을 찾을 때와 같은 거름망).
  static Float32List _lowOnly(Float32List samples, double rate) {
    final alpha = 1 - math.exp(-2 * math.pi * OnsetDetector.cutoffHz / rate);
    final out = Float32List(samples.length);
    var f1 = 0.0, f2 = 0.0, f3 = 0.0, f4 = 0.0;
    for (var i = 0; i < samples.length; i++) {
      f1 += alpha * (samples[i] - f1);
      f2 += alpha * (f1 - f2);
      f3 += alpha * (f2 - f3);
      f4 += alpha * (f3 - f4);
      out[i] = f4;
    }
    return out;
  }

  /// 새 코드의 음이 제때 들리기 시작했는지 (첫 박 자리가 비어 있지 않았고).
  bool _movedInTime() {
    final moved = _movedAt;
    return moved != null &&
        _startLevel >= _quietRatio &&
        moved - _stepStartTime <= lateStartWindow(60 / _bpm) + _heardLag;
  }

  /// 첫 박보다 이만큼(박의 몇 분의 몇) 안쪽으로 앞서 친 것만 "그 칸을 조금 일찍 친 것"으로
  /// 봐요. 16분음표 하나(4분의 1박) 앞에서 친 것은 앞 칸에서 친 거예요: 그것까지 다음 칸의
  /// 첫 타격으로 보면, 칸 끝에 16분음표를 넣는 주법에서는 늦게 바꿔도 늘 "제때"가 돼요.
  static const _earlyPart = 0.125;

  /// 친 순간([at], 보정한 시각)이 지금 칸의 첫 타격이면 얼마나 늦었는지 적어요.
  void _noteStart(double at) {
    final interval = 60 / _bpm;
    // 칸의 마지막 박 끝자락에서 친 것은 다음 칸의 첫 박을 조금 일찍 친 거예요.
    if (_beat - _stepStartBeat >= lengthOf(_step) - 1 &&
        at >= _lastBeatTime + interval * (1 - _earlyPart)) {
      _earlyHit = at;
      return;
    }
    if (!_measuresStart(_step)) return;
    // 소리가 늦게 들어오는 기기에서는 앞 칸에서 친 것이 칸이 넘어간 뒤에 들어와요.
    // 그것은 이 칸의 첫 타격이 아니에요 (첫 박 바로 앞에서 친 것만 조금 일찍 친 것으로 봐요).
    if (at < _stepStartTime - interval * _earlyPart) return;
    final result = results[_step] ??= StepResult();
    if (result.startBeats != null) return;
    final delay = at - _stepStartTime;
    result.startBeats = delay / interval;
    result.lateStart = delay > lateStartWindow(interval);
    result.startShift = _timingShift;
    result.startInterval = interval;
    result.startEpoch = _shiftEpoch;
  }

  /// "늦게 바꿈"을 지금 아는 밀린 정도로 다시 봐요. 처음 몇 칸은 이 기기에서 소리가
  /// 얼마나 늦게 들어오는지 모르는 채로 재서, 제때 바꾼 것도 늦었다고 적혀 있어요.
  void _recheckStarts(Iterable<StepResult> results) {
    if (_timingShiftPeriod == 0 && _knownShift == null) return;
    for (final r in results) {
      final beats = r.startBeats;
      // 그 칸을 칠 때의 빠르기와 박자 보정으로 잰 값만 다시 볼 수 있어요.
      if (r.lateStart != true ||
          beats == null ||
          r.startInterval <= 0 ||
          r.startEpoch != _shiftEpoch) {
        continue;
      }
      final more = _timingShift - r.startShift;
      if (more <= 0) continue;
      final delay = beats * r.startInterval - more;
      if (delay > lateStartWindow(r.startInterval)) continue;
      r.startBeats = delay / r.startInterval;
      r.startShift = _timingShift;
      r.lateStart = false;
    }
  }

  /// 방금 친 바퀴([_passStart]부터 [to]까지)를 기록에 남겨요. 판정한 것이 없으면 안 남겨요.
  bool _recordPass(int to, {bool complete = true}) {
    final kept = {
      for (final e in results.entries)
        if (e.key >= _passStart && e.key <= to) e.key: e.value,
    };
    if (kept.isEmpty) return false;
    _recheckStarts(kept.values);
    final record = PassRecord(
      from: _passStart,
      to: to,
      bpm: _bpm,
      results: kept,
      summary: summarize(kept.values, playable: _playableIn(_passStart, to)),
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
    _ending = false;
    _recheckStarts(results.values);
    _summary = summarize(results.values);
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

  /// 이 기기에서 소리가 박보다 늦게 들어오는 만큼 (초): 알려 준 스피커 지연에 찾아낸 밀림을
  /// 더한 것. 코드 소리를 모으는 구간을 이만큼 통째로 늦춰요: 칸이 시작하고 이만큼은 앞 칸의
  /// 끝소리라서 앞 칸에 넣고 ([_pendingStep]), 지금 칸은 그 뒤부터 모아요. 안 그러면 제대로
  /// 친 코드에 앞 코드의 소리가 섞여서 "비슷"이나 "다름"으로 나와요.
  /// 잘못 찾은 값 때문에 칸을 통째로 못 듣지 않게 0.3초까지만 늦춰요.
  /// 소리로 따라가는 칸은 들린 때가 곧 칸의 시작이라 늦추지 않아요.
  double get _heardLate =>
      _followBySound ? 0 : (_latency + _timingShift).clamp(0.0, 0.3);

  /// 코드 판정용 분석을 하는 간격(초).
  static const _chromaEvery = 0.09;

  void _startMicLoop() {
    _micTimer?.cancel();
    _onsets = null;
    _inputLevel.resume();
    _micTimer = Timer.periodic(
      const Duration(milliseconds: 15),
      (_) => _listen(),
    );
  }

  void _stopMicLoop() {
    _micTimer?.cancel();
    _micTimer = null;
  }

  /// [keepHeard]: 모아 둔 소리를 그대로 둬요 (앞 칸의 끝소리를 아직 듣는 중일 때).
  void _resetStepListening({bool keepHeard = false}) {
    if (!keepHeard) {
      _flushPending();
      _resetHeard();
    }
    _nextHeard = 0;
    _movedAt = null;
    _startLevel = 0;
    liveChord = null;
  }

  void _resetHeard() {
    _chromaSum.fillRange(0, 12, 0);
    _chromaFrames = 0;
    _noteAccumulator.reset();
  }

  /// 마이크 소리를 지금 한 번 읽고 판정해요 (테스트에서 직접 불러요).
  @visibleForTesting
  void listenNow() => _listen();

  void _listen() {
    final raw = audio.read();
    if (raw == null) {
      // 마이크가 끊겼으면 곡의 마지막 칸은 지금까지 들은 것으로 판정하고 끝내요.
      if (_ending) _flushPending();
      return;
    }
    final detector = _onsets ??= OnsetDetector(raw.sampleRate);
    // 작게 들어오는 소리는 알맞은 크기로 키워서 봐요.
    final louder = _inputLevel.add(raw.samples, raw.endTime, raw.sampleRate);
    if (louder != 1) detector.rescale(louder);
    final frame = _inputLevel.gain == 1
        ? raw
        : AudioFrame(
            _inputLevel.apply(raw.samples),
            raw.endTime,
            raw.sampleRate,
          );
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
        tuning: tuning,
      );
      final heard = faint != null && faint.strength >= NoteSpectrum.silence
          ? faint
          : null;
      final probs = heard == null
          ? null
          : _listener.hear(heard.notes, frame.endTime);
      // 줄마다의 크기는 키우기 전의 것으로 넘겨요 (치기 전과 친 뒤를 견주는 값이라,
      // 그 사이에 키우는 배수가 바뀌면 안 돼요).
      final levels = faint?.levels;
      if (levels != null && _inputLevel.gain != 1) {
        for (var i = 0; i < levels.length; i++) {
          levels[i] /= _inputLevel.gain;
        }
      }
      if (probe.add(frame.endTime, hits, probs, levels: levels)) {
        notifyListeners();
      }
      return;
    }

    if (_running && _sound) {
      // 되울림은 키우기 전의 소리로 찾아요 (배수가 바뀌는 순간을 메트로놈 소리로 잘못 보지 않게).
      // 대신 "너무 작은 소리"의 기준을 키운 만큼 낮춰요.
      _echo.add(
        raw.samples,
        raw.endTime,
        raw.sampleRate,
        gain: _inputLevel.gain,
      );
      _useEcho();
    }

    if (_running && (_countingIn || _ending)) {
      // 구간이나 곡의 마지막 칸의 끝소리는 예비박 동안(곡이 끝난 바로 뒤)에 들어와요.
      // 그것까지 듣고 나서 그 칸을 판정해요.
      if (_pendingStep == null) return;
      if (frame.endTime >= _pendingUntil) {
        _flushPending();
        notifyListeners();
      } else if (frame.endTime - _lastChromaTime >= _chromaEvery) {
        _lastChromaTime = frame.endTime;
        final heard = NoteSpectrum.analyze(
          frame.samples,
          frame.sampleRate,
          tuning: tuning,
        );
        if (heard != null && _hearsPending(frame)) {
          _collect(
            heard,
            _judgeMode == JudgeMode.model
                ? _listener.hear(heard.notes, frame.endTime)
                : null,
          );
        }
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
      _noteFirstHit(hit - latency);
      _noteHit(t);
      lastTiming = _centered(t);
      changed = true;
      // 늘 밀리는 만큼은 빼고 봐요. 안 그러면 기기 지연이 큰 휴대폰에서는
      // 코드를 제때 바꿔도 전부 "늦게 바꿈"이 돼요.
      _noteStart(hit - latency - _timingShift);
    }

    if (frame.endTime - _lastChromaTime >= _chromaEvery) {
      _lastChromaTime = frame.endTime;
      final heard = NoteSpectrum.analyze(
        frame.samples,
        frame.sampleRate,
        tuning: tuning,
      );
      // 규칙 방식으로 판정할 때도 음은 모델로 들어 둬요: "새 코드의 음이 제때 들렸는지"는
      // 어느 방식에서나 같은 눈으로 봐야 해요 (안 그러면 규칙 방식에서는 첫 스트로크를
      // 놓칠 때마다 "늦게 바꿈"이 돼요).
      final notes = heard == null
          ? null
          : _listener.hear(heard.notes, frame.endTime);
      final probs = _judgeMode == JudgeMode.model ? notes : null;
      final live = heard == null ? null : _judgeFrame(_step, heard, probs);

      // 새 코드의 음이 언제부터 들렸는지 적어 둬요 ("늦게 바꿈"을 다시 볼 때 써요).
      if (notes != null && _movedAt == null && _measuresStart(_step)) {
        final here = _expected(_step), before = _expected(_step - 1);
        // 이 칸의 첫 박 자리가 조각에 들어온 뒤부터 봐요 (소리가 늦게 들어오는 기기에서는
        // 칸이 넘어간 직후의 조각에 아직 앞 칸의 소리만 있어요).
        if (here != null &&
            before != null &&
            frame.endTime - latency - _timingShift >= _stepStartTime + 0.03 &&
            StringCheck.movedTo(notes, before.allowed, here.allowed) == true) {
          _movedAt = frame.endTime - latency - _timingShift;
          final start = _stepStartTime + latency + _timingShift;
          _startLevel = _levelIn(
            frame,
            start,
            start + lateStartWindow(60 / _bpm),
          );
        }
      }

      // 앞 칸의 끝소리를 다 들었으면 앞 칸을 판정해요.
      if (_pendingStep != null && frame.endTime >= _pendingUntil) {
        _flushPending();
        changed = true;
      }
      // 판정용으로 모으기 (코드가 바뀐 직후의 소리는 빼요). 앞 칸의 끝소리를 듣는 동안에는
      // 앞 칸 것으로 모아요.
      if (heard != null &&
          (_pendingStep != null
              ? _hearsPending(frame)
              : live != null &&
                    frame.endTime - _stepStartTime >= _settle + _heardLate)) {
        _collect(heard, probs);
      }
      if (live?.verdict != liveChord?.verdict ||
          live?.badStrings.length != liveChord?.badStrings.length) {
        changed = true;
      }
      liveChord = live;

      // 소리로 따라가기: 다음 코드가 지금 코드보다 또렷하게 들리면 넘어가요.
      if (heard != null && _canHearNext(_step)) {
        // 모델로 들을 때는 다음 코드에만 있는 음이 들리는지를 봐요. 두 코드를 음으로
        // 가를 수 없거나 규칙 방식이면, 다음 코드로 판정한 것이 더 잘 맞는지를 봐요.
        final moved = probs == null
            ? null
            : StringCheck.movedTo(
                probs,
                _expected(_step)?.allowed ?? const {},
                _expected(_step + 1)!.allowed,
              );
        final next = moved == null
            ? _judgeFrame(_step + 1, heard, probs)
            : null;
        final nextFits =
            moved ??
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

  /// 끝소리를 듣고 있는 칸([_pendingStep])의 소리로 모아도 되는 조각인지: 그 칸이 시작하고
  /// [_settle]이 지난 뒤의 것만 (그 앞은 아직 그 앞 코드의 소리예요).
  bool _hearsPending(AudioFrame frame) =>
      frame.endTime - _pendingStart >= _settle + _pendingLate;

  /// 들은 소리를 코드 판정용으로 모아요.
  void _collect(NoteSpectrum heard, Float64List? probs) {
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

  /// 판정하려면 적어도 이만큼은 들어야 해요 (한 번이 약 0.09초).
  /// 코드가 너무 짧거나 소리가 금방 끊겨서 이보다 적게 들었으면 "판정 못 함"으로 남겨요.
  static const minJudgeFrames = 2;

  /// 앞 칸 코드의 음이름들 (이번 바퀴에서 앞 칸부터 이어서 쳤을 때). 이 음이
  /// [index]번 칸에서 들리면 코드를 늦게 바꾼 것일 수 있어요.
  Set<int> _carriedTones(int index) => index > _passStart
      ? (_expected(index - 1)?.allowed ?? const {})
      : const {};

  /// 지금 칸을 마치면서, 그동안 들은 소리를 모아 코드를 판정해요.
  /// [until]을 주면 그때까지 들어오는 소리도 이 칸의 것으로 모은 뒤에 판정해요
  /// (기기에서 소리가 늦게 들어오면, 칸의 끝소리는 다음 칸이 시작한 뒤에 들어와요).
  void _finishStep({double? until}) {
    _flushPending();
    if (!_micOn) return;
    if (_expected(_step) == null) return;
    final result = results[_step] ??= StepResult();
    // 첫 스트로크를 못 잡으면 그다음에 잡힌 것을 첫 타격으로 보고 "늦게 바꿈"이라고
    // 하게 돼요. 새 코드의 음이 제때 들리기 시작했고, 첫 박 자리가 비어 있지 않았으면
    // 늦게 바꾼 것이 아니에요.
    // 다만 잡힌 타격이 "제때"를 조금 넘긴 것이면 그게 (늦은) 첫 스트로크예요. 다음
    // 스트로크(8분음표 뒤)쯤 되는 것만 "첫 스트로크를 놓치고 그다음 것이 잡혔다"로 봐요.
    final interval = result.startInterval;
    if (result.lateStart == true &&
        (result.startBeats ?? 0) * interval >=
            math.min(lateStartWindow(interval) + 0.1, interval / 2 - 0.03) &&
        _movedInTime()) {
      result.lateStart = false;
    }
    if (until != null) {
      _pendingStep = _step;
      _pendingUntil = until;
      _pendingStart = _stepStartTime;
      _pendingLate = _heardLate;
      return;
    }
    _judgeStep(_step);
  }

  /// 끝소리를 마저 듣고 있는 칸과, 언제까지 들을지. 없으면 null.
  int? _pendingStep;
  double _pendingUntil = 0;

  /// 그 칸이 시작한 때와, 그때 소리가 늦게 들어오던 정도. 끝소리를 듣는 동안에도
  /// "코드가 바뀐 직후의 소리는 뺀다"([_settle])를 그 칸 기준으로 지켜요 (짧은 칸에서는
  /// 끝소리 구간의 앞쪽이 아직 그 앞 코드의 소리예요).
  double _pendingStart = 0, _pendingLate = 0;

  /// 끝소리를 다 듣고 그 칸을 판정한 다음에 할 일 (구간의 바퀴를 기록하거나 곡을 끝내기).
  void Function()? _afterPending;

  /// 곡의 마지막 칸의 끝소리를 듣는 중 (메트로놈은 멈췄어요).
  bool _ending = false;

  /// 끝소리를 듣고 있던 칸이 있으면 지금까지 들은 것으로 판정해요.
  void _flushPending() {
    final index = _pendingStep;
    if (index == null) return;
    _pendingStep = null;
    _judgeStep(index);
    _resetHeard();
    final then = _afterPending;
    _afterPending = null;
    then?.call();
  }

  /// 모아 둔 소리로 [index]번 칸의 코드를 판정해서 적어요.
  void _judgeStep(int index) {
    final expected = _expected(index);
    final result = results[index];
    if (expected == null || result == null) return;
    final frames = _judgeMode == JudgeMode.model
        ? _noteAccumulator.frames
        : _chromaFrames;
    final chord = frames > 0 && frames < minJudgeFrames
        ? const ChordJudgement(ChordVerdict.unsure)
        : _judgeMode == JudgeMode.model
        ? StringCheck.judge(
            _noteAccumulator.frames == 0 ? null : _noteAccumulator.heard,
            expected,
            _expectedNotes(index),
            held: _noteAccumulator.held,
            frames: _noteAccumulator.frames,
            carried: _carriedTones(index),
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
