/// 악보 사진 읽기.
///
/// 웹에서는 브라우저 안에서 도는 글자 읽기(web/sheet_photo.js)를 쓰고,
/// 그 밖에서는 아직 지원하지 않아요.
///
/// 나중에 더 똑똑한 방식(예: 그림을 보는 AI를 서버에서 부르기)으로 바꾸려면
/// [readSheetPhoto]와 같은 모양의 함수를 만들어 화면에 넘기면 돼요.
library;

export 'sheet_photo_base.dart';
export 'sheet_photo_stub.dart'
    if (dart.library.js_interop) 'sheet_photo_web.dart'
    show canReadSheetPhoto, readSheetPhoto;
