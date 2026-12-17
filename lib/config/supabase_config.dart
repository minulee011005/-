/// Supabase(온라인 데이터베이스) 연결 정보.
///
/// 이 두 값은 원래 앱 안에 들어가는 공개용 값이에요. 곡을 쓰는 권한은
/// Supabase의 보안 규칙(supabase/setup.sql)이 관리자 계정에만 줘요.
/// 빌드할 때 `--dart-define=SUPABASE_URL=...`로 바꿔 넣을 수도 있어요.
class SupabaseConfig {
  static const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://zrncjzmwtbvxnabbjyis.supabase.co',
  );
  static const publishableKey = String.fromEnvironment(
    'SUPABASE_KEY',
    defaultValue: 'sb_publishable__btm7S2iWUgJCLZrIAFnAA_5cBqFsZA',
  );

  /// 연결 정보가 들어 있으면 Supabase를 써요.
  static bool get enabled => url.isNotEmpty && publishableKey.isNotEmpty;
}
