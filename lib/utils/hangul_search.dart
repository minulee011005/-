/// 한글 초성 검색을 지원하는 검색 도구.
/// 예: 'ㅇㄹㄹ' 로 '아리랑'을 찾을 수 있어요.
class HangulSearch {
  static const _choseong = [
    'ㄱ', 'ㄲ', 'ㄴ', 'ㄷ', 'ㄸ', 'ㄹ', 'ㅁ', 'ㅂ', 'ㅃ', 'ㅅ', //
    'ㅆ', 'ㅇ', 'ㅈ', 'ㅉ', 'ㅊ', 'ㅋ', 'ㅌ', 'ㅍ', 'ㅎ',
  ];

  static bool _isSyllable(int c) => c >= 0xAC00 && c <= 0xD7A3;

  /// 한글 글자의 초성. 한글 음절이 아니면 null.
  static String? choseongOf(String ch) {
    final c = ch.codeUnitAt(0);
    if (!_isSyllable(c)) return null;
    return _choseong[(c - 0xAC00) ~/ 588];
  }

  static String _normalize(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'\s+'), '');

  /// [target] 안에 [query]가 들어 있는지. 초성만 쓴 글자는 초성으로 비교해요.
  static bool matches(String target, String query) {
    final t = _normalize(target).split('');
    final q = _normalize(query).split('');
    if (q.isEmpty) return true;
    for (var start = 0; start + q.length <= t.length; start++) {
      var ok = true;
      for (var j = 0; j < q.length; j++) {
        final tc = t[start + j];
        final qc = q[j];
        if (tc == qc) continue;
        if (_choseong.contains(qc) && choseongOf(tc) == qc) continue;
        ok = false;
        break;
      }
      if (ok) return true;
    }
    return false;
  }
}
