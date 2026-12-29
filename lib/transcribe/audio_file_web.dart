import 'dart:js_interop';

import 'audio_file_base.dart';

@JS('yjAudioFile')
external _AudioFile? get _audioFile;

extension type _AudioFile(JSObject _) implements JSObject {
  external bool supported();
  external JSPromise<_Picked?> pick();
}

extension type _Picked(JSObject _) implements JSObject {
  external JSFloat32Array get samples;
  external double get sampleRate;
  external String get name;
}

/// web/audio_file.js 가 있고 브라우저가 소리 파일을 풀 수 있는지.
bool get canPickAudioFile {
  try {
    return _audioFile?.supported() ?? false;
  } catch (_) {
    return false;
  }
}

/// 파일 고르는 창을 띄워요. 고르지 않으면 null,
/// 소리로 풀 수 없는 파일이면 [AudioFileException].
Future<PickedAudio?> pickAudioFile() async {
  final js = _audioFile;
  if (js == null) return null;
  final _Picked? picked;
  try {
    picked = await js.pick().toDart;
  } catch (_) {
    throw const AudioFileException();
  }
  if (picked == null) return null;
  return PickedAudio(picked.samples.toDart, picked.sampleRate, picked.name);
}
