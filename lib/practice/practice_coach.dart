import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'chord_judge.dart';
import 'practice_controller.dart';
import 'timing_judge.dart';

/// 코드 하나를 지금까지 연습한 기록.
class ChordStat {
  ChordStat({this.tries = 0, this.good = 0, Map<int, int>? badStrings})
    : badStrings = badStrings ?? {};

  /// 판정받은 횟수와 그 가운데 맞은 횟수.
  int tries, good;

  /// 줄 번호 → 그 줄이 제대로 안 울린 횟수.
  final Map<int, int> badStrings;

  double get rate => tries == 0 ? 0 : good / tries;

  /// 가장 자주 안 울린 줄. 전체의 3분의 1 넘게 틀린 줄만 알려 줘요.
  int? get worstString {
    int? worst;
    var count = 0;
    badStrings.forEach((string, n) {
      if (n > count) {
        worst = string;
        count = n;
      }
    });
    return count * 3 > tries ? worst : null;
  }

  Map<String, Object?> toJson() => {
    'tries': tries,
    'good': good,
    'bad': {for (final e in badStrings.entries) '${e.key}': e.value},
  };

  factory ChordStat.fromJson(Map<String, Object?> j) => ChordStat(
    tries: (j['tries'] as num?)?.toInt() ?? 0,
    good: (j['good'] as num?)?.toInt() ?? 0,
    badStrings: {
      for (final e in ((j['bad'] as Map?) ?? const {}).entries)
        int.parse(e.key as String): (e.value as num).toInt(),
    },
  );
}

/// 연습 한 판의 기록.
class SessionRecord {
  const SessionRecord({
    required this.songId,
    required this.bpm,
    required this.chords,
    required this.goodChords,
    required this.strums,
    required this.onTime,
    required this.meanOffsetMs,
  });

  final String songId;
  final double bpm;
  final int chords, goodChords, strums, onTime;
  final int meanOffsetMs;

  /// 코드를 맞게 친 비율. 판정한 코드가 너무 적으면 null.
  double? get chordRate => chords >= 4 ? goodChords / chords : null;

  /// 정박에 친 비율. 친 횟수가 너무 적으면 null.
  double? get timingRate => strums >= 8 ? onTime / strums : null;

  Map<String, Object?> toJson() => {
    'song': songId,
    'bpm': bpm,
    'chords': chords,
    'good': goodChords,
    'strums': strums,
    'onTime': onTime,
    'offset': meanOffsetMs,
  };

  factory SessionRecord.fromJson(Map<String, Object?> j) => SessionRecord(
    songId: j['song'] as String? ?? '',
    bpm: (j['bpm'] as num?)?.toDouble() ?? 90,
    chords: (j['chords'] as num?)?.toInt() ?? 0,
    goodChords: (j['good'] as num?)?.toInt() ?? 0,
    strums: (j['strums'] as num?)?.toInt() ?? 0,
    onTime: (j['onTime'] as num?)?.toInt() ?? 0,
    meanOffsetMs: (j['offset'] as num?)?.toInt() ?? 0,
  );
}

/// 지금까지의 연습 기록. 이 기기에만 저장해요 (서버에 보내지 않아요).
class PracticeHistory {
  PracticeHistory({
    Map<String, ChordStat>? chords,
    List<SessionRecord>? sessions,
  }) : chords = chords ?? {},
       sessions = sessions ?? [];

  /// 코드 이름 → 기록.
  final Map<String, ChordStat> chords;

  /// 최근 연습들 (오래된 것부터, 최대 [maxSessions]개).
  final List<SessionRecord> sessions;

  static const maxSessions = 50;
  static const _key = 'practice.history';

  /// 방금 끝난 연습을 기록에 더해요. 판정한 것이 없으면 null.
  SessionRecord? addRun(String songId, PracticeController c) {
    var judged = 0, good = 0, strums = 0, onTime = 0;
    var offsetSum = 0.0;
    c.results.forEach((index, result) {
      final chord = result.chord;
      if (chord != null && chord.verdict != ChordVerdict.silent) {
        final stat = chords[c.shownChord(index)] ??= ChordStat();
        stat.tries++;
        judged++;
        if (chord.verdict == ChordVerdict.good) {
          stat.good++;
          good++;
        }
        for (final s in chord.badStrings) {
          stat.badStrings[s.string] = (stat.badStrings[s.string] ?? 0) + 1;
        }
      }
      for (final t in result.timings) {
        strums++;
        offsetSum += t.offset;
        if (t.verdict == TimingVerdict.onTime) onTime++;
      }
    });
    if (judged == 0 && strums == 0) return null;
    final record = SessionRecord(
      songId: songId,
      bpm: c.bpm,
      chords: judged,
      goodChords: good,
      strums: strums,
      onTime: onTime,
      meanOffsetMs: strums == 0 ? 0 : (offsetSum / strums * 1000).round(),
    );
    sessions.add(record);
    if (sessions.length > maxSessions) {
      sessions.removeRange(0, sessions.length - maxSessions);
    }
    return record;
  }

  /// 약한 코드들: 세 번 넘게 쳐 봤고 맞은 비율이 낮은 순서로.
  List<MapEntry<String, ChordStat>> weakChords({int limit = 3}) {
    final list = [
      for (final e in chords.entries)
        if (e.value.tries >= 3 && e.value.rate < 0.8) e,
    ]..sort((a, b) => a.value.rate.compareTo(b.value.rate));
    return list.take(limit).toList();
  }

  static Future<PracticeHistory> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return PracticeHistory();
      final j = jsonDecode(raw) as Map<String, Object?>;
      return PracticeHistory(
        chords: {
          for (final e in ((j['chords'] as Map?) ?? const {}).entries)
            e.key as String: ChordStat.fromJson(
              (e.value as Map).cast<String, Object?>(),
            ),
        },
        sessions: [
          for (final s in (j['sessions'] as List?) ?? const [])
            SessionRecord.fromJson((s as Map).cast<String, Object?>()),
        ],
      );
    } catch (_) {
      return PracticeHistory();
    }
  }

  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          'chords': {for (final e in chords.entries) e.key: e.value.toJson()},
          'sessions': [for (final s in sessions) s.toJson()],
        }),
      );
    } catch (_) {
      // 저장이 안 돼도 연습은 계속할 수 있어요.
    }
  }
}

/// 방금 연습한 결과를 보고 다음 연습을 어떻게 할지 권해 줘요.
class CoachAdvice {
  const CoachAdvice({required this.message, this.suggestedBpm});

  final String message;

  /// 권하는 빠르기. 지금 그대로가 좋으면 null.
  final double? suggestedBpm;

  /// 빠르기를 올려도 되는 기준 (코드 맞은 비율, 정박 비율).
  static const raiseChordRate = 0.9;
  static const raiseTimingRate = 0.8;

  /// 빠르기를 내려야 하는 기준.
  static const lowerChordRate = 0.6;
  static const lowerTimingRate = 0.5;

  static CoachAdvice forSession(SessionRecord s) {
    final chord = s.chordRate, timing = s.timingRate;
    if (chord == null && timing == null) {
      return const CoachAdvice(message: '조금 더 길게 쳐 보면 다음 연습을 추천해 드릴게요.');
    }
    final lean = s.meanOffsetMs.abs() < 20
        ? ''
        : s.meanOffsetMs < 0
        ? ' 평균 ${-s.meanOffsetMs}ms 빨리 치는 편이에요.'
        : ' 평균 ${s.meanOffsetMs}ms 늦게 치는 편이에요.';

    final tooHard =
        (chord != null && chord < lowerChordRate) ||
        (timing != null && timing < lowerTimingRate);
    if (tooHard) {
      final bpm = (s.bpm - 10).clamp(
        PracticeController.minBpm,
        PracticeController.maxBpm,
      );
      final why = chord != null && chord < lowerChordRate
          ? '코드를 바꾸기가 아직 빠듯해요.'
          : '박자가 많이 흔들려요.';
      return CoachAdvice(
        message: '$why 빠르기를 ${bpm.round()} BPM으로 낮춰서 다시 해 봐요.$lean',
        suggestedBpm: bpm == s.bpm ? null : bpm,
      );
    }
    final ready =
        (chord == null || chord >= raiseChordRate) &&
        (timing == null || timing >= raiseTimingRate);
    if (ready) {
      final bpm = (s.bpm + 5).clamp(
        PracticeController.minBpm,
        PracticeController.maxBpm,
      );
      return CoachAdvice(
        message: '아주 좋아요! 빠르기를 ${bpm.round()} BPM으로 올려 봐요.$lean',
        suggestedBpm: bpm == s.bpm ? null : bpm,
      );
    }
    return CoachAdvice(message: '지금 빠르기로 한 번 더 해 봐요.$lean');
  }
}
