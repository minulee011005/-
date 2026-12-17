import 'package:flutter/foundation.dart';

/// 온라인 곡 목록이 바뀌면 (다른 기기에서 저장 등) 알려 주는 곳.
class SongEvents {
  SongEvents._();

  static final changed = ChangeNotifier();

  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  static void notify() => changed.notifyListeners();
}
