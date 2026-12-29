/// 메트로놈 소리와 마이크.
///
/// 웹에서는 브라우저 소리 기능을 쓰고, 그 밖에서는 소리 없이 박자만 세요.
library;

export 'practice_audio_base.dart';
export 'practice_audio_stub.dart'
    if (dart.library.js_interop) 'practice_audio_web.dart'
    show createPracticeAudio;
