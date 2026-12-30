import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 곡 등록 권한(관리자 로그인).
///
/// Supabase를 쓰면 관리자로 로그인했을 때만 곡을 등록·수정할 수 있어요.
/// Supabase를 안 쓰는 경우(테스트, 휴대폰에만 저장)는 예전처럼 항상 가능해요.
class AdminAuth {
  AdminAuth._();

  /// 지금 곡을 등록·수정할 수 있는지.
  static final canEdit = ValueNotifier<bool>(true);

  static bool _online = false;

  /// Supabase가 켜졌는지 (로그인 버튼을 보여줄지).
  static bool get online => _online;

  @visibleForTesting
  static set online(bool v) => _online = v;

  /// 온라인 저장소를 켜지 못했을 때 true. 누구인지 알 수 없으니 시험 기능을 숨겨요.
  static bool connectFailed = false;

  /// 아직 시험 중인 기능(연습 모드, 음원·사진에서 읽기, 빠르기·코드 길이)을 보여줄지.
  /// 사이트에서는 관리자로 로그인했을 때만 보여요.
  /// 모두에게 공개하려면 이 값을 true로 바꾸면 돼요.
  static bool get showPreview => canEdit.value && !connectFailed;

  /// Supabase를 켠 뒤 한 번 불러요.
  static void attach() {
    _online = true;
    final auth = Supabase.instance.client.auth;
    canEdit.value = auth.currentSession != null;
    auth.onAuthStateChange.listen((s) {
      canEdit.value = s.session != null;
    });
  }

  /// 로그인. 실패하면 이유를 돌려줘요 (성공하면 null).
  static Future<String?> signIn(String email, String password) async {
    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      return null;
    } on AuthException catch (e) {
      if (e.message.toLowerCase().contains('invalid')) {
        return '이메일이나 비밀번호가 맞지 않아요.';
      }
      return e.message;
    } catch (_) {
      return '인터넷 연결을 확인해 주세요.';
    }
  }

  static Future<void> signOut() async {
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (_) {}
    canEdit.value = false;
  }
}
