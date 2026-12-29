import 'dart:async';
import 'dart:typed_data';

import 'click_track.dart';

/// 메트로놈 소리 조각을 스피커로 내보내는 곳.
abstract class ClickOutput {
  /// 소리 낼 준비를 해요. 쌓아 둔 소리가 줄어들 때마다 [onNeed](남은 샘플 수)를 불러요.
  Future<void> open(void Function(int remaining) onNeed);

  /// 소리 조각을 뒤에 이어 붙여요.
  Future<void> feed(Int16List samples);

  Future<void> close();
}

/// 휴대폰 앱의 메트로놈: 소리 데이터를 조금씩 앞서 만들어 보내고, 박마다 알려 줘요.
///
/// 박의 시각은 "스피커로 보낸 샘플 수"로 세요. 소리를 못 내는 상황(준비 실패,
/// 소리가 끊김)이면 소리 없이 같은 방식으로 박만 세요.
class MetronomeEngine {
  MetronomeEngine({required this.now, this.output, int sampleRate = 44100})
    : track = ClickTrack(sampleRate: sampleRate);

  /// 지금 시각(초). 마이크 소리의 시각과 같은 시계여야 해요.
  final double Function() now;
  final ClickOutput? output;
  final ClickTrack track;

  static const _chunkSeconds = 0.05;
  static const _fullSeconds = 0.25; // 이만큼 앞서 만들어 둬요
  static const _quietSeconds = 1.0; // 이만큼 소식이 없으면 소리가 끊긴 걸로 봐요

  bool _running = false;
  int _run = 0;
  void Function(int beat, double time)? _onBeat;

  int _fed = 0;
  double _origin = 0; // 0번 샘플이 나가는 시각
  bool _resync = true;
  bool _silent = false;
  bool _opened = false;
  double _lastNeed = 0;
  Timer? _pump;
  Timer? _watchdog;
  final Set<Timer> _beatTimers = {};

  int get _rate => track.sampleRate;

  /// 소리가 실제로 나가고 있는지 (끊겨서 박만 세는 중이면 false).
  bool get playing => _running && _opened && !_silent;

  void start({
    required double bpm,
    required int beatsPerBar,
    required bool sound,
    required void Function(int beat, double time) onBeat,
  }) {
    stop();
    track
      ..bpm = bpm
      ..beatsPerBar = beatsPerBar
      ..sound = sound
      ..reset();
    _onBeat = onBeat;
    _running = true;
    _fed = 0;
    _origin = now();
    _resync = true;
    _silent = false;
    final run = ++_run;
    if (output == null) {
      _goSilent();
    } else {
      _open(run);
    }
  }

  Future<void> _open(int run) async {
    try {
      await output!.open(_onNeed);
      if (run != _run) return;
      _opened = true;
      _origin = now();
      _lastNeed = now();
      _fill(0);
      _watchdog = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (now() - _lastNeed > _quietSeconds) _goSilent();
      });
    } catch (_) {
      if (run == _run) _goSilent();
    }
  }

  void _onNeed(int remaining) {
    if (!_running || _silent) return;
    final t = now();
    _lastNeed = t;
    // 알림은 늦게 올 수는 있어도 일찍 올 수는 없으니, 가장 이른 값을 믿어요.
    // 쌓아 둔 소리가 바닥났으면(끊겼으면) 다음 알림에서 새로 맞춰요.
    final candidate = t - (_fed - remaining) / _rate;
    if (_resync || candidate < _origin) _origin = candidate;
    _resync = remaining == 0;
    _fill(remaining);
  }

  /// 소리 없이 박만 세요. 이미 만든 데까지는 그대로 이어 가요.
  void _goSilent() {
    if (!_running || _silent) return;
    _silent = true;
    _watchdog?.cancel();
    _watchdog = null;
    if (_opened) _origin = now() - _fed / _rate;
    _pumpSilent();
    _pump = Timer.periodic(
      const Duration(milliseconds: 50),
      (_) => _pumpSilent(),
    );
  }

  void _pumpSilent() {
    final played = ((now() - _origin) * _rate).floor();
    _fill((_fed - played).clamp(0, _fed));
  }

  void _fill(int remaining) {
    final chunk = (_chunkSeconds * _rate).round();
    final full = (_fullSeconds * _rate).round();
    final run = _run;
    for (var queued = remaining; queued < full; queued += chunk) {
      final beats = <(int, int)>[];
      final samples = track.next(chunk, beats);
      _fed += chunk;
      for (final (beat, frame) in beats) {
        _scheduleBeat(beat, frame, run);
      }
      if (!_silent) {
        output!.feed(samples).catchError((Object _) {
          if (run == _run) _goSilent();
        });
      }
    }
  }

  void _scheduleBeat(int beat, int frame, int run) {
    final wait = _origin + frame / _rate - now();
    late final Timer timer;
    timer = Timer(
      Duration(microseconds: wait > 0 ? (wait * 1e6).round() : 0),
      () {
        _beatTimers.remove(timer);
        if (run != _run || !_running) return;
        // 기다리는 동안 더 정확해진 기준으로 시각을 다시 계산해요.
        _onBeat?.call(beat, _origin + frame / _rate);
      },
    );
    _beatTimers.add(timer);
  }

  void setBpm(double bpm) => track.bpm = bpm;
  void setBeatsPerBar(int beatsPerBar) => track.beatsPerBar = beatsPerBar;
  void setSound(bool on) => track.sound = on;

  void stop() {
    _run++;
    _onBeat = null;
    _pump?.cancel();
    _pump = null;
    _watchdog?.cancel();
    _watchdog = null;
    for (final t in _beatTimers) {
      t.cancel();
    }
    _beatTimers.clear();
    if (!_running) return;
    _running = false;
    if (_opened) {
      _opened = false;
      output!.close().catchError((Object _) {});
    }
  }
}
