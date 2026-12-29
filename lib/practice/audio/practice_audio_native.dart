import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_pcm_sound/flutter_pcm_sound.dart' as pcm;
import 'package:record/record.dart';

import 'metronome_engine.dart';
import 'mic_buffer.dart';
import 'practice_audio_base.dart';
import 'practice_audio_stub.dart' show TimerPracticeAudio;

/// 휴대폰 앱(안드로이드/iOS)에서는 기기의 스피커와 마이크를 쓰고,
/// 그 밖(맥·윈도 앱, 자동 테스트)에서는 소리 없이 박자만 세요.
PracticeAudio createPracticeAudio() => Platform.isAndroid || Platform.isIOS
    ? NativePracticeAudio()
    : TimerPracticeAudio();

const _rate = 44100;

/// 휴대폰 앱의 메트로놈 소리와 마이크.
///
/// 박의 시각과 마이크 소리의 시각을 같은 시계([_now])로 재요.
class NativePracticeAudio implements PracticeAudio {
  NativePracticeAudio() {
    _engine = MetronomeEngine(
      now: _now,
      output: _PcmOutput(),
      sampleRate: _rate,
    );
  }

  final Stopwatch _clock = Stopwatch()..start();
  late final MetronomeEngine _engine;

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _micSub;
  MicBuffer? _mic;

  double _now() => _clock.elapsedMicroseconds / 1e6;

  @override
  bool get canPlaySound => true;

  @override
  bool get canListen => true;

  /// 기기마다 달라서 알 수 없어요. 연습 설정의 "자동으로 맞추기"로 재요.
  @override
  double get outputLatency => 0;

  @override
  void start({
    required double bpm,
    required int beatsPerBar,
    required bool sound,
    required void Function(int beat, double time) onBeat,
  }) {
    _engine.start(
      bpm: bpm,
      beatsPerBar: beatsPerBar,
      sound: sound,
      onBeat: onBeat,
    );
  }

  @override
  void setBpm(double bpm) => _engine.setBpm(bpm);

  @override
  void setBeatsPerBar(int beatsPerBar) => _engine.setBeatsPerBar(beatsPerBar);

  @override
  void setSound(bool on) => _engine.setSound(on);

  @override
  void stop() => _engine.stop();

  @override
  Future<MicStatus> startMic() async {
    if (_micSub != null) return MicStatus.ok;
    final recorder = AudioRecorder();
    try {
      if (!await recorder.hasPermission()) {
        await recorder.dispose();
        return MicStatus.denied;
      }
      // iOS는 녹음을 켜기 전에 스피커 쪽을 먼저 준비해야, 녹음 쪽이 정한
      // 소리 설정(스피커로 내보내기)이 나중에 덮이지 않아요.
      if (Platform.isIOS) await _PcmOutput.prepare();
      final stream = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: _rate,
          numChannels: 1,
          // 기타 소리가 깎이지 않게 통화용 보정은 꺼요.
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
          androidConfig: AndroidRecordConfig(
            audioSource: AndroidAudioSource.voiceRecognition,
          ),
          // 메트로놈 소리가 같이 나가도 녹음이 멈추지 않게 해요.
          audioInterruption: AudioInterruptionMode.none,
          audioRouteChange: AudioRouteChangeMode.follow,
        ),
      );
      final mic = MicBuffer(sampleRate: _rate);
      _mic = mic;
      _recorder = recorder;
      _micSub = stream.listen(
        (bytes) => mic.add(bytes, _now()),
        onError: (Object _) => stopMic(),
      );
      return MicStatus.ok;
    } catch (_) {
      try {
        await recorder.dispose();
      } catch (_) {}
      return MicStatus.error;
    }
  }

  @override
  void stopMic() {
    final recorder = _recorder;
    _micSub?.cancel();
    _micSub = null;
    _recorder = null;
    _mic = null;
    if (recorder != null) {
      recorder.stop().then((_) => recorder.dispose()).catchError((Object _) {});
    }
  }

  @override
  AudioFrame? read() => _mic?.read();
}

/// flutter_pcm_sound 패키지로 스피커에 소리 조각을 보내요.
class _PcmOutput implements ClickOutput {
  static bool _ready = false;

  /// 소리 낼 준비. 한 번 해 두면 다시 하지 않아요.
  static Future<void> prepare() async {
    if (_ready) return;
    await pcm.FlutterPcmSound.setLogLevel(pcm.LogLevel.error);
    await pcm.FlutterPcmSound.setup(
      sampleRate: _rate,
      channelCount: 1,
      iosAudioCategory: pcm.IosAudioCategory.playback,
    );
    await pcm.FlutterPcmSound.setFeedThreshold((_rate * 0.15).round());
    _ready = true;
  }

  @override
  Future<void> open(void Function(int remaining) onNeed) async {
    await prepare();
    pcm.FlutterPcmSound.setFeedCallback(onNeed);
  }

  @override
  Future<void> feed(Int16List samples) {
    final bytes = ByteData.sublistView(samples);
    return pcm.FlutterPcmSound.feed(pcm.PcmArrayInt16(bytes: bytes));
  }

  @override
  Future<void> close() async {
    pcm.FlutterPcmSound.setFeedCallback(null);
    // 안드로이드는 스피커를 놓아서 남은 소리를 바로 끊어요. iOS는 켜 둔 채로 둬요:
    // 다시 준비하면 소리 설정이 바뀌어 켜져 있는 마이크에 영향을 줄 수 있어요.
    if (Platform.isAndroid) {
      _ready = false;
      await pcm.FlutterPcmSound.release();
    }
  }
}
