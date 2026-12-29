/// 메트로놈 소리와 마이크.
///
/// 웹에서는 브라우저 소리 기능을, 휴대폰 앱에서는 기기의 스피커와 마이크를 써요.
/// 그 밖(자동 테스트 등)에서는 소리 없이 박자만 세요.
library;

export 'practice_audio_base.dart';
export 'practice_audio_stub.dart'
    if (dart.library.js_interop) 'practice_audio_web.dart'
    if (dart.library.io) 'practice_audio_native.dart'
    show createPracticeAudio;
