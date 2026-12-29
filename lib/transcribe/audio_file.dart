/// 음원 파일 고르기.
///
/// 웹에서는 브라우저의 파일 고르기와 소리 풀기(web/audio_file.js)를 쓰고,
/// 휴대폰 앱에서는 기기의 파일 고르기와 소리 풀기를 써요.
library;

export 'audio_file_base.dart';
export 'audio_file_stub.dart'
    if (dart.library.js_interop) 'audio_file_web.dart'
    if (dart.library.io) 'audio_file_native.dart'
    show canPickAudioFile, pickAudioFile;
