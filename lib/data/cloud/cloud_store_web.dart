import 'dart:convert';
import 'dart:js_interop';

@JS('yjCloud')
external _Cloud? get _cloud;

extension type _Cloud(JSObject _) implements JSObject {
  external JSPromise<JSString?> load();
  external JSPromise<JSString> save(JSString id, JSString json);
}

/// 웹: 미리보기 링크의 온라인 저장 공간(web/cloud.js)을 써요.
class CloudStore {
  static Future<List<Object?>?> load() async {
    try {
      final cloud = _cloud;
      if (cloud == null) return null;
      final raw = (await cloud.load().toDart)?.toDart;
      if (raw == null) return null;
      return jsonDecode(raw) as List<Object?>;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> save(String id, Map<String, Object?> json) async {
    try {
      final cloud = _cloud;
      if (cloud == null) return false;
      final r = await cloud.save(id.toJS, jsonEncode(json).toJS).toDart;
      return r.toDart == 'ok';
    } catch (_) {
      return false;
    }
  }
}
