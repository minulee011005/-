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
import 'timing_judge.dart';

/// 코드 한 칸을 연습한 결과.
class StepResult {
  ChordJudgement? chord;
  final List<TimingJudgement> timings = [];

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
  });

  /// 소리로 판정한 코드 수와 그 가운데 맞은/비슷한 수.
  final int judgedChords, goodChords, closeChords;

  /// 박자를 판정한 타격 수와 그 가운데 정박 수.
  final int strums, onTimeStrums;

  /// 평균 박자 오차(ms). 음수면 빠른 편, 양수면 느린 편.
  final int? meanOffsetMs;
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
    int beatsPerBar = 4,
    int? beatsPerChord,
    bool? sound,
    this._judgeMode = JudgeMode.model,
    Float64List Function(Float64List notes)? predict,
  }) : _predict = predict ?? NoteModel.instance.predict,
       _bpm = bpm.clamp(minBpm, maxBpm),
       _beatsPerBar = beatsPerBar,
       _beatsPerChord = beatsPerChord ?? beatsPerBar,
       _sound = sound ?? audio.canPlaySound;

  static const minBpm = 40.0;
  static const maxBpm = 240.0;

  final PracticeAudio audio;
  final List<PracticeStep> steps;

  /// 음별 세기를 받아 음마다 울릴 확률을 내는 함수 (기본은 앱에 든 학습 모델).
  final Float64List Function(Float64List notes) _predict;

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

  int _beatsPerBar;
  int get beatsPerBar => _beatsPerBar;

  int _beatsPerChord;

  /// 코드 하나를 몇 박 동안 치는지.
  int get beatsPerChord => _beatsPerChord;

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
      if (status != MicStatus.ok) return status;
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

  /// 시작 전 예비박이 몇 박 남았는지. 예비박이 아니면 0.
  int get countIn => _running && _beat < _beatsPerBar
      ? _beatsPerBar - (_beat < 0 ? 0 : _beat)
      : 0;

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
    _resetStepListening();
    _summary = null;
    notifyListeners();
  }

  void start() {
    if (_running || steps.isEmpty) return;
    if (_calibrator != null) _endCalibration();
    if (_step >= steps.length - 1 && results.isNotEmpty) _step = 0;
    results.removeWhere((index, _) => index >= _step);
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
    // 중간에 멈춰도, 그때까지 판정한 것이 있으면 결과를 남겨요.
    _summary = results.isEmpty ? null : _summarize();
    _running = false;
    _beat = -1;
    audio.stop();
    _stopMicLoop();
    liveChord = null;
    notifyListeners();
  }

  void toggle() => _running ? stop() : start();

  @override
  void dispose() {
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

    if (beat < _beatsPerBar) {
      // 예비박 한 마디
      notifyListeners();
      return;
    }
    if (_countingIn) {
      _countingIn = false;
      _stepStartBeat = beat;
      _stepStartTime = time;
      _resetStepListening();
    } else if (beat - _stepStartBeat >= _beatsPerChord &&
        !_canHearNext(_step)) {
      if (!_advance(beat, time)) return;
    }
    notifyListeners();
  }

  /// 지금 칸을 마치고 다음 칸으로 넘어가요. 마지막 칸이었으면 연습을 끝내고 false.
  bool _advance(int beat, double time) {
    _finishStep();
    if (_step >= steps.length - 1) {
      _finish();
      return false;
    }
    _step++;
    _stepStartBeat = beat;
    _stepStartTime = time;
    _resetStepListening();
    return true;
  }

  void _finish() {
    _summary = _summarize();
    _running = false;
    _beat = -1;
    audio.stop();
    _stopMicLoop();
    liveChord = null;
    notifyListeners();
  }

  PracticeSummary _summarize() {
    var judged = 0, good = 0, close = 0, strums = 0, onTime = 0;
    var offsetSum = 0.0;
    for (final r in results.values) {
      final c = r.chord;
      if (c != null) {
        judged++;
        if (c.verdict == ChordVerdict.good) good++;
        if (c.verdict == ChordVerdict.close) close++;
      }
      for (final t in r.timings) {
        strums++;
        offsetSum += t.offset;
        if (t.verdict == TimingVerdict.onTime) onTime++;
      }
    }
    return PracticeSummary(
      judgedChords: judged,
      goodChords: good,
      closeChords: close,
      strums: strums,
      onTimeStrums: onTime,
      meanOffsetMs: strums == 0 ? null : (offsetSum / strums * 1000).round(),
    );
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
    }

    if (frame.endTime - _lastChromaTime >= _chromaEvery) {
      _lastChromaTime = frame.endTime;
      final heard = NoteSpectrum.analyze(frame.samples, frame.sampleRate);
      final probs = heard != null && _judgeMode == JudgeMode.model
          ? _predict(heard.notes)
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

  /// 지금 칸을 마치면서, 그동안 들은 소리를 모아 코드를 판정해요.
  void _finishStep() {
    if (!_micOn) return;
    final expected = _expected(_step);
    if (expected == null) return;
    final result = results[_step] ??= StepResult();
    result.chord = _judgeMode == JudgeMode.model
        ? StringCheck.judge(
            _noteAccumulator.frames == 0 ? null : _noteAccumulator.heard,
            expected,
            _expectedNotes(_step),
          )
        : ChordJudge.judge(_chromaFrames == 0 ? null : _chromaSum, expected);
  }
}
