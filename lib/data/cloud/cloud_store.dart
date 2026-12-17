/// 온라인 저장소(웹 미리보기 링크의 저장 공간).
///
/// 웹에서만 동작하고, 휴대폰 앱에서는 아무것도 하지 않아요.
library;

export 'cloud_store_stub.dart'
    if (dart.library.js_interop) 'cloud_store_web.dart';
