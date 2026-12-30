import 'dart:js_interop';

import 'sheet_photo_base.dart';
import 'sheet_photo_parser.dart';

@JS('yjSheetPhoto')
external _SheetPhoto? get _sheetPhoto;

extension type _SheetPhoto(JSObject _) implements JSObject {
  external bool supported();
  external JSPromise<JSString?> pickAndRead(JSFunction onStatus);
}

/// web/sheet_photo.js 가 있고 브라우저가 글자 읽기를 돌릴 수 있는지.
bool get canReadSheetPhoto {
  try {
    return _sheetPhoto?.supported() ?? false;
  } catch (_) {
    return false;
  }
}

/// 사진 고르는 창을 띄우고, 읽은 내용을 `[G]가사` 형식 악보 글로 돌려줘요.
/// 고르지 않으면 null, 읽을 수 없으면 [SheetPhotoException].
Future<String?> readSheetPhoto({
  void Function(SheetPhotoStage stage)? onStage,
}) async {
  final js = _sheetPhoto;
  if (js == null) return null;
  void status(JSString name) {
    final stage = switch (name.toDart) {
      'lib' => SheetPhotoStage.preparing,
      'chords' => SheetPhotoStage.chords,
      _ => SheetPhotoStage.reading,
    };
    onStage?.call(stage);
  }

  final String? json;
  try {
    json = (await js.pickAndRead(status.toJS).toDart)?.toDart;
  } catch (_) {
    throw const SheetPhotoException();
  }
  if (json == null) return null;
  return SheetPhotoParser.toSheet(OcrPage.fromJson(json));
}
