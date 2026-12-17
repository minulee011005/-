/// 휴대폰 앱 등 웹이 아닌 곳: 온라인 저장소 없음.
class CloudStore {
  /// 저장된 곡들(JSON 목록). 쓸 수 없으면 null.
  static Future<List<Object?>?> load() async => null;

  /// 온라인 목록이 바뀌면 알려 줘요 (웹 아니면 아무것도 안 함).
  static void listen(void Function() onChange) {}

  /// 곡 하나를 저장해요. 성공하면 true.
  static Future<bool> save(String id, Map<String, Object?> json) async => false;
}
