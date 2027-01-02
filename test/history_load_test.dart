// 저장된 연습 기록에 망가진 항목이 하나 있어도 나머지는 살려요.
//
// 예전에는 항목 하나만 읽지 못해도 빈 기록으로 시작했고, 다음에 저장할 때
// 그 빈 기록이 덮어써서 지금까지의 연습 기록이 통째로 사라졌어요.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:korean_chord_app/practice/practice_coach.dart';

const _key = 'practice.history';
const _broken = 'practice.history.broken';

Future<Map<String, Object?>> _saved() async {
  final h = PracticeHistory(
    sessions: [
      SessionRecord.fromJson({'song': 'a', 'day': 20000}),
      SessionRecord.fromJson({'song': 'b', 'day': 20001}),
    ],
    days: {20000: 2, 20001: 1},
  );
  await h.save();
  final prefs = await SharedPreferences.getInstance();
  return (jsonDecode(prefs.getString(_key)!) as Map).cast<String, Object?>();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('망가진 바퀴 하나는 건너뛰고 나머지 바퀴는 읽는다', () async {
    final j = await _saved();
    (j['sessions'] as List).insert(1, 'oops');
    SharedPreferences.setMockInitialValues({_key: jsonEncode(j)});

    final h = await PracticeHistory.load();
    expect([for (final s in h.sessions) s.songId], ['a', 'b']);
    expect(h.days, {20000: 2, 20001: 1});
  });

  test('코드·자리·날짜 기록 가운데 하나가 망가져도 바퀴 기록은 남는다', () async {
    final j = await _saved();
    j['chords'] = {
      'C': 'oops',
      'G': {'tries': 3, 'good': 2, 'bad': <String, Object?>{}},
    };
    j['spots'] = {
      'a': {
        'not-a-number': <String, Object?>{},
        '3': {
          'c': 'G',
          'p': 'C',
          'r': [9],
        },
        '4': 'oops',
      },
      'b': 'oops',
    };
    j['days'] = {'20000': 2, 'x': 1, '20001': 'many'};
    SharedPreferences.setMockInitialValues({_key: jsonEncode(j)});

    final h = await PracticeHistory.load();
    expect(h.sessions, hasLength(2));
    expect(h.chords.keys, ['G']);
    expect(h.chords['G']!.tries, 3);
    expect(h.spots.keys, ['a']);
    expect(h.spots['a']!.keys, [3]);
    expect(h.days, {20000: 2});
  });

  test('묶음 모양이 틀려도 (목록 자리에 글자) 다른 묶음은 읽는다', () async {
    final j = await _saved();
    j['chords'] = 'oops';
    j['spots'] = [1, 2];
    SharedPreferences.setMockInitialValues({_key: jsonEncode(j)});

    final h = await PracticeHistory.load();
    expect(h.sessions, hasLength(2));
    expect(h.days, {20000: 2, 20001: 1});
  });

  test('바퀴 묶음 모양이 틀려도 날짜 기록은 읽는다', () async {
    final j = await _saved();
    j['sessions'] = 'oops';
    SharedPreferences.setMockInitialValues({_key: jsonEncode(j)});

    final h = await PracticeHistory.load();
    expect(h.sessions, isEmpty);
    expect(h.days, {20000: 2, 20001: 1});
  });

  test('통째로 못 읽으면 원래 글자를 따로 남겨서 덮어써도 잃지 않는다', () async {
    SharedPreferences.setMockInitialValues({_key: '{oops'});

    final h = await PracticeHistory.load();
    expect(h.sessions, isEmpty);
    await h.save();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_broken), '{oops');
  });

  test('잘 읽힌 기록은 따로 남기지 않는다', () async {
    final j = await _saved();
    SharedPreferences.setMockInitialValues({_key: jsonEncode(j)});

    await PracticeHistory.load();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_broken), isNull);
  });
}
