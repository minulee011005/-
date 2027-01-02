import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'chord_judge.dart';
import 'practice_controller.dart';
import 'practice_day.dart';
import 'practice_timeline.dart';

/// 코드 하나를 지금까지 연습한 기록.
class ChordStat {
  ChordStat({this.tries = 0, this.good = 0, Map<int, int>? badStrings})
    : badStrings = badStrings ?? {};

  /// 판정받은 횟수와 그 가운데 맞은 횟수.
  int tries, good;

  /// 줄 번호 → 그 줄이 제대로 안 울린 횟수.
  final Map<int, int> badStrings;

  double get rate => tries == 0 ? 0 : good / tries;

  /// 횟수가 이만큼을 넘으면 지금까지의 기록을 절반으로 줄여요.
  /// 오래전에 많이 틀린 것이 끝없이 남지 않고, 요즘 친 것이 더 크게 보이게 하려는 거예요.
  static const window = 24;

  /// 코드를 한 번 판정한 결과를 더해요. [bad]: 제대로 안 울린 줄 번호들.
  void add({required bool good, Iterable<int> bad = const []}) {
    tries++;
    if (good) this.good++;
    for (final string in bad) {
      badStrings[string] = (badStrings[string] ?? 0) + 1;
    }
    if (tries > window) {
      tries ~/= 2;
      this.good ~/= 2;
      badStrings.updateAll((_, n) => n ~/ 2);
      badStrings.removeWhere((_, n) => n == 0);
    }
  }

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

/// 곡의 한 자리(악보의 몇 번째 코드)를 연습한 기록. 최근 몇 번의 결과만 남겨요.
///
/// 오래전에 틀린 것이 계속 약점으로 남지 않게, 연습해서 나아지면 사라져요.
class SpotStat {
  SpotStat(this.chord, this.prev, [List<int>? recent]) : recent = recent ?? [];

  /// 이 자리와 바로 앞자리에 적힌 코드 (악보에 적힌 그대로).
  /// 악보를 고쳐서 달라지면 이 기록은 버려요.
  final String chord;
  final String? prev;

  /// 최근 결과들, 오래된 것부터 (최대 [keep]개).
  /// 한 번의 결과 = 코드(0 판정 못 함, 1 맞음, 2 비슷, 3 틀림)
  ///              + 4 × 코드 바꾸기(0 못 잼, 1 제때, 2 늦음)
  final List<int> recent;

  static const keep = 8;

  void add(ChordVerdict? verdict, bool? late) {
    final c = verdict == null || !verdict.judged
        ? 0
        : verdict == ChordVerdict.good
        ? 1
        : verdict == ChordVerdict.close
        ? 2
        : 3;
    final t = late == null ? 0 : (late ? 2 : 1);
    if (c == 0 && t == 0) return; // 판정하지 못한 것은 남기지 않아요.
    recent.add(c + 4 * t);
    if (recent.length > keep) recent.removeRange(0, recent.length - keep);
  }

  int get chordTries => recent.where((r) => r % 4 != 0).length;
  int get wrong => recent.where((r) => r % 4 == 3).length;
  int get startTries => recent.where((r) => r ~/ 4 != 0).length;
  int get late => recent.where((r) => r ~/ 4 == 2).length;

  Map<String, Object?> toJson() => {'c': chord, 'p': ?prev, 'r': recent};

  factory SpotStat.fromJson(Map<String, Object?> j) => SpotStat(
    j['c'] as String? ?? '',
    j['p'] as String?,
    [for (final r in (j['r'] as List?) ?? const []) (r as num).toInt()],
  );
}

/// 이 곡에서 되풀이해서 막히는 코드 전환.
class WeakSpot {
  const WeakSpot({
    required this.index,
    required this.places,
    required this.chordTries,
    required this.wrong,
    required this.startTries,
    required this.late,
  });

  /// 가장 자주 막힌 자리 (악보의 몇 번째 코드인지, 0부터).
  final int index;

  /// 같은 전환이 기록된 자리 수.
  final int places;

  /// 코드를 판정한 횟수와 그 가운데 틀린 횟수.
  final int chordTries, wrong;

  /// 코드를 바꾼 횟수(첫 박을 잰 것)와 그 가운데 늦은 횟수.
  final int startTries, late;

  /// 되풀이되는 약점으로 보는 기준: 세 번 넘게 지켜봤고, 두 번 넘게 그리고
  /// 절반 넘게 놓쳤을 때. 한 번 실수한 것은 약점이라고 하지 않아요.
  static const minTries = 3;
  static bool recurring(int tries, int misses) =>
      tries >= minTries && misses >= 2 && misses * 2 >= tries;

  bool get weakChord => recurring(chordTries, wrong);
  bool get weakStart => recurring(startTries, late);

  double get score {
    final c = weakChord ? wrong / chordTries : 0.0;
    final t = weakStart ? late / startTries : 0.0;
    return c > t ? c : t;
  }

  /// 이 자리만 되풀이할 구간: 앞 코드에서 이 코드로 넘어가는 두 칸.
  (int, int) loopIn(int stepCount) =>
      index > 0 ? (index - 1, index) : (0, stepCount > 1 ? 1 : 0);
}

/// 연습 한 판(구간 반복이면 한 바퀴)의 기록.
class SessionRecord {
  const SessionRecord({
    required this.songId,
    required this.bpm,
    required this.chords,
    required this.goodChords,
    required this.strums,
    required this.onTime,
    required this.meanOffsetMs,
    this.from,
    this.to,
    this.starts = 0,
    this.lateStarts = 0,
    this.complete = true,
    this.steady = true,
    this.playable = 0,
    this.sig,
    this.rule = currentRule,
    this.closeChords = 0,
    this.day = 0,
  });

  /// 연습한 날 ([PracticeDay]). 옛 기록에는 없어서 0 (모름).
  final int day;

  /// 판정 방식이 바뀔 때마다 올려요. 방식이 다른 기록끼리는 견주지 않아요
  /// (같은 연주가 "지난번보다 나아졌어요"로 보이면 안 되니까요).
  /// 2: 눈금 사이에서 친 것을 박자 점수에서 빼고, 늘 밀리는 만큼을 맞춘 뒤에 봐요.
  ///    코드에 없는 음이 잠깐 스친 것은 봐줘요.
  static const currentRule = 2;

  /// 이 기록을 남길 때의 판정 방식. 옛 기록에는 없어서 1로 읽어요.
  final int rule;

  final String songId;

  /// 마칠 때의 빠르기. [steady]가 false면 도중에 바꾼 것이라 이 값으로만 친 게 아니에요.
  final double bpm;
  final int chords, goodChords, strums, onTime;

  /// 판정한 코드 가운데 "비슷"(음 하나가 빠지거나 하나가 더 들림)이었던 수.
  /// 옛 기록에는 없어서 0.
  final int closeChords;
  final int meanOffsetMs;

  /// 친 범위 (악보의 몇 번째 코드부터 몇 번째까지, 0부터). 옛 기록에는 없어요.
  final int? from, to;

  /// 코드를 바꾼 횟수(첫 박을 잰 것)와 그 가운데 늦게 바꾼 횟수.
  final int starts, lateStarts;

  /// 구간(또는 곡)을 끝까지 쳤는지.
  final bool complete;

  /// 처음부터 끝까지 같은 빠르기로 쳤는지 (치는 도중에 빠르기를 바꾸지 않았는지).
  /// 옛 기록에는 없어서 true로 읽어요.
  final bool steady;

  /// 쳐야 했던 코드 수 (쉼 제외). 옛 기록에는 없어서 0 (모름).
  final int playable;

  /// 친 범위의 코드들을 줄인 값. 악보를 고쳐서 같은 자리의 코드가 달라졌으면 이 값도 달라져요.
  /// 옛 기록에는 없어요.
  final int? sig;

  /// [steps]의 [from]번부터 [to]번까지 코드 이름과 길이를 줄인 값.
  static int signature(List<PracticeStep> steps, int from, int to) {
    // 실행할 때마다, 기기마다 같은 값이 나오게 직접 계산해요 (FNV-1a).
    var h = 0x811c9dc5;
    void mix(int v) => h = ((h ^ (v & 0xff)) * 0x01000193) & 0xffffffff;
    for (var i = from; i <= to && i < steps.length; i++) {
      steps[i].chord.codeUnits.forEach(mix);
      mix(0);
      mix(steps[i].beats ?? 0);
    }
    return h;
  }

  /// 쳐야 했던 코드를 충분히 판정했는지. 쳐야 했던 수를 모르면 true.
  bool get observedEnough => PracticeSummary.enough(chords, playable);

  /// 코드를 맞게 친 정도 (0~1). 판정한 코드가 너무 적으면 null.
  ///
  /// "비슷"은 절반으로 쳐요. 잘 치는 사람의 녹음에서도 꾸밈음이나 덜 울린 줄 때문에
  /// 다섯에 하나쯤은 "비슷"이 나와서, 틀린 것으로 세면 잘 친 연주의 넷에 하나에게
  /// 빠르기를 낮추라고 하게 돼요. 반대로 장조 자리에 단조를 치는 것처럼 정말 틀린
  /// 코드는 거의 전부 "비슷"으로 나오니, 맞은 것으로 다 쳐 줄 수도 없어요
  /// (tool/eval_practice.dart 로 잰 것).
  double? get chordRate =>
      chords >= 4 ? (goodChords + closeChords / 2) / chords : null;

  /// 정박에 친 비율. 친 횟수가 너무 적으면 null.
  double? get timingRate => strums >= 8 ? onTime / strums : null;

  /// 같은 곡의 같은 구간을 같은 빠르기로 끝까지 친 기록인지 (견줄 수 있는지).
  /// 도중에 빠르기를 바꾼 기록은 어느 빠르기와도 견주지 않아요.
  bool sameTaskAs(SessionRecord other) =>
      songId == other.songId &&
      from != null &&
      from == other.from &&
      to == other.to &&
      complete &&
      other.complete &&
      steady &&
      other.steady &&
      // 그사이에 악보를 고쳐서 그 자리의 코드가 달라졌으면 같은 연습이 아니에요.
      (sig == null || other.sig == null || sig == other.sig) &&
      rule == other.rule &&
      bpm.round() == other.bpm.round();

  Map<String, Object?> toJson() => {
    'song': songId,
    'bpm': bpm,
    'chords': chords,
    'good': goodChords,
    if (closeChords > 0) 'close': closeChords,
    'strums': strums,
    'onTime': onTime,
    'offset': meanOffsetMs,
    'from': ?from,
    'to': ?to,
    if (starts > 0) 'starts': starts,
    if (lateStarts > 0) 'late': lateStarts,
    if (!complete) 'done': false,
    if (!steady) 'mixed': true,
    if (playable > 0) 'of': playable,
    'sig': ?sig,
    'rule': rule,
    if (day > 0) 'day': day,
  };

  factory SessionRecord.fromJson(Map<String, Object?> j) => SessionRecord(
    songId: j['song'] as String? ?? '',
    bpm: (j['bpm'] as num?)?.toDouble() ?? 90,
    chords: (j['chords'] as num?)?.toInt() ?? 0,
    goodChords: (j['good'] as num?)?.toInt() ?? 0,
    closeChords: (j['close'] as num?)?.toInt() ?? 0,
    strums: (j['strums'] as num?)?.toInt() ?? 0,
    onTime: (j['onTime'] as num?)?.toInt() ?? 0,
    meanOffsetMs: (j['offset'] as num?)?.toInt() ?? 0,
    from: (j['from'] as num?)?.toInt(),
    to: (j['to'] as num?)?.toInt(),
    starts: (j['starts'] as num?)?.toInt() ?? 0,
    lateStarts: (j['late'] as num?)?.toInt() ?? 0,
    complete: j['done'] as bool? ?? true,
    steady: !(j['mixed'] as bool? ?? false),
    playable: (j['of'] as num?)?.toInt() ?? 0,
    sig: (j['sig'] as num?)?.toInt(),
    rule: (j['rule'] as num?)?.toInt() ?? 1,
    day: (j['day'] as num?)?.toInt() ?? 0,
  );
}

/// 같은 구간을 같은 빠르기로 친 지난번과 이번을 견준 것.
class AttemptCompare {
  const AttemptCompare(this.before, this.now);
  final SessionRecord before, now;

  /// 나아졌으면 1, 비슷하면 0, 지난번이 더 좋았으면 -1.
  int get trend {
    var delta = 0.0;
    if (before.chords > 0 && now.chords > 0) {
      // "비슷"은 절반으로 쳐요 ([SessionRecord.chordRate]와 같게).
      double rate(SessionRecord r) =>
          (r.goodChords + r.closeChords / 2) / r.chords;
      delta += rate(now) - rate(before);
    }
    if (before.strums > 0 && now.strums > 0) {
      delta += now.onTime / now.strums - before.onTime / before.strums;
    }
    if (before.starts > 0 && now.starts > 0) {
      delta += before.lateStarts / before.starts - now.lateStarts / now.starts;
    }
    return delta > 0.05 ? 1 : (delta < -0.05 ? -1 : 0);
  }

  String get headline => switch (trend) {
    1 => '지난번보다 나아졌어요',
    -1 => '지난번이 조금 더 좋았어요',
    _ => '지난번과 비슷해요',
  };

  /// 예: "코드 2/4 → 3/4 · 정박 60% → 75% · 늦게 바꿈 2 → 1"
  String get detail {
    String pct(int a, int b) => '${(a / b * 100).round()}%';
    return [
      if (before.chords > 0 && now.chords > 0)
        // "비슷"도 절반으로 쳐서 견주니까, 있으면 같이 보여 줘요.
        before.closeChords > 0 || now.closeChords > 0
            ? '코드 ${before.goodChords}/${before.chords} (비슷 '
                  '${before.closeChords}) → ${now.goodChords}/${now.chords} '
                  '(비슷 ${now.closeChords})'
            : '코드 ${before.goodChords}/${before.chords} → '
                  '${now.goodChords}/${now.chords}',
      if (before.strums > 0 && now.strums > 0)
        '정박 ${pct(before.onTime, before.strums)} → '
            '${pct(now.onTime, now.strums)}',
      if (before.starts > 0 && now.starts > 0)
        '늦게 바꿈 ${before.lateStarts} → ${now.lateStarts}',
    ].join(' · ');
  }
}

/// 지금까지의 연습 기록. 이 기기에만 저장해요 (서버에 보내지 않아요).
class PracticeHistory {
  PracticeHistory({
    Map<String, ChordStat>? chords,
    List<SessionRecord>? sessions,
    Map<String, Map<int, SpotStat>>? spots,
    Map<int, int>? days,
  }) : chords = chords ?? {},
       sessions = sessions ?? [],
       spots = spots ?? {},
       days = days ?? {};

  /// 코드 이름 → 기록.
  final Map<String, ChordStat> chords;

  /// 최근 연습들 (오래된 것부터. 곡마다 [maxSessionsPerSong]개, 모두 합쳐 [maxSessions]개까지).
  final List<SessionRecord> sessions;

  /// 곡 id → (악보의 몇 번째 코드인지 → 그 자리의 기록).
  /// 최근에 연습한 곡 [maxSongs]개만 남겨요.
  final Map<String, Map<int, SpotStat>> spots;

  /// 연습한 날([PracticeDay]) → 그날 끝까지 친 바퀴 수 (치다 만 것만 있으면 0).
  /// [sessions]는 곡마다 [maxSessionsPerSong]개만 남아서, 구간 반복을 많이 한 날이면
  /// 며칠 전의 기록이 밀려나요. 며칠째 이어서 했는지는 여기서 세요.
  /// 최근 [maxDays]일만 남겨요.
  final Map<int, int> days;

  static const maxDays = 120;
  static const maxSessions = 400;
  static const maxSessionsPerSong = 40;
  static const maxSongs = 30;
  static const _key = 'practice.history';

  /// 방금 끝난 연습을 기록에 더해요. 판정한 것이 없으면 null.
  SessionRecord? addRun(String songId, PracticeController c) {
    if (c.results.isEmpty) return null;
    final keys = c.results.keys.toList()..sort();
    return addPass(
      songId,
      c,
      PassRecord(
        from: keys.first,
        to: keys.last,
        bpm: c.bpm,
        results: c.results,
        summary: c.summarize(
          c.results.values,
          playable: [
            for (var i = keys.first; i <= keys.last; i++)
              if (!c.steps[i].isRest) i,
          ].length,
        ),
      ),
    );
  }

  /// 구간을 한 번 친 것(구간 반복이면 한 바퀴)을 기록에 더해요.
  /// 판정한 것이 없으면 null. 못 들었거나 너무 짧게 들은 칸은 세지 않아요.
  SessionRecord? addPass(String songId, PracticeController c, PassRecord pass) {
    final summary = pass.summary;
    if (summary.judgedChords == 0 && summary.strums == 0) return null;

    // 최근에 연습한 곡이 맨 뒤에 오게 다시 넣어요.
    final song = spots.remove(songId) ?? {};
    spots[songId] = song;
    while (spots.length > maxSongs) {
      spots.remove(spots.keys.first);
    }

    pass.results.forEach((index, result) {
      final verdict = result.chord?.verdict;
      final judged = verdict != null && verdict.judged;
      if (judged) {
        (chords[c.shownChord(index)] ??= ChordStat()).add(
          good: verdict == ChordVerdict.good,
          bad: result.chord!.badStrings.map((s) => s.string),
        );
      }
      if (!judged && result.lateStart == null) return;
      final chord = c.steps[index].chord;
      final prev = index == 0 ? null : c.steps[index - 1].chord;
      var spot = song[index];
      if (spot == null || spot.chord != chord || spot.prev != prev) {
        spot = song[index] = SpotStat(chord, prev);
      }
      spot.add(verdict, result.lateStart);
    });

    final record = SessionRecord(
      songId: songId,
      bpm: pass.bpm,
      chords: summary.judgedChords,
      goodChords: summary.goodChords,
      closeChords: summary.closeChords,
      strums: summary.strums,
      onTime: summary.onTimeStrums,
      meanOffsetMs: summary.meanOffsetMs ?? 0,
      from: pass.from,
      to: pass.to,
      starts: summary.starts,
      lateStarts: summary.lateStarts,
      complete: pass.complete,
      steady: pass.steady,
      playable: summary.playable,
      sig: SessionRecord.signature(c.steps, pass.from, pass.to),
      day: PracticeDay.today(),
    );
    sessions.add(record);
    if (record.day > 0) {
      days[record.day] = (days[record.day] ?? 0) + (record.complete ? 1 : 0);
      while (days.length > maxDays) {
        days.remove(days.keys.reduce((a, b) => a < b ? a : b));
      }
    }
    // 한 곡을 구간 반복으로 오래 쳐도 (한 바퀴가 기록 하나) 다른 곡의 기록을 밀어내지 않게,
    // 곡마다 따로 세어서 오래된 것부터 지워요.
    var mine = sessions.where((s) => s.songId == songId).length;
    for (var i = 0; mine > maxSessionsPerSong && i < sessions.length;) {
      if (sessions[i].songId == songId) {
        sessions.removeAt(i);
        mine--;
      } else {
        i++;
      }
    }
    if (sessions.length > maxSessions) {
      sessions.removeRange(0, sessions.length - maxSessions);
    }
    return record;
  }

  /// [record]보다 앞서, 같은 구간을 같은 빠르기로 끝까지 친 가장 최근 기록.
  SessionRecord? previousOf(SessionRecord record) {
    var at = sessions.lastIndexWhere((s) => identical(s, record));
    if (at < 0) at = sessions.length;
    for (var i = at - 1; i >= 0; i--) {
      if (sessions[i].sameTaskAs(record)) return sessions[i];
    }
    return null;
  }

  /// 이 곡에서 되풀이해서 막히는 코드 전환들, 심한 것부터.
  ///
  /// 같은 전환(앞 코드 → 이 코드)은 곡의 여러 자리에 나와도 하나로 모아서 봐요.
  /// 그래서 곡을 한 번만 쳤어도 같은 전환을 여러 번 놓쳤으면 찾아내요.
  /// [steps]: 지금 악보의 칸들 (악보가 바뀌어 맞지 않는 기록은 빼요).
  List<WeakSpot> weakSpots(
    String songId,
    List<PracticeStep> steps, {
    int limit = 3,
  }) {
    final song = spots[songId];
    if (song == null) return const [];
    final groups = <(String?, String), List<MapEntry<int, SpotStat>>>{};
    for (final e in song.entries) {
      final i = e.key, stat = e.value;
      if (i >= steps.length || steps[i].chord != stat.chord) continue;
      if ((i == 0 ? null : steps[i - 1].chord) != stat.prev) continue;
      (groups[(stat.prev, stat.chord)] ??= []).add(e);
    }
    final found = <WeakSpot>[];
    for (final members in groups.values) {
      var chordTries = 0, wrong = 0, startTries = 0, late = 0;
      var worst = members.first;
      for (final m in members) {
        final s = m.value;
        chordTries += s.chordTries;
        wrong += s.wrong;
        startTries += s.startTries;
        late += s.late;
        final misses = s.wrong + s.late;
        final worstMisses = worst.value.wrong + worst.value.late;
        if (misses > worstMisses ||
            misses == worstMisses && m.key < worst.key) {
          worst = m;
        }
      }
      final spot = WeakSpot(
        index: worst.key,
        places: members.length,
        chordTries: chordTries,
        wrong: wrong,
        startTries: startTries,
        late: late,
      );
      if (spot.weakChord || spot.weakStart) found.add(spot);
    }
    found.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byMisses = (b.wrong + b.late).compareTo(a.wrong + a.late);
      return byMisses != 0 ? byMisses : a.index.compareTo(b.index);
    });
    return found.take(limit).toList();
  }

  /// 약한 코드들: 세 번 넘게 쳐 봤고 맞은 비율이 낮은 순서로.
  List<MapEntry<String, ChordStat>> weakChords({int limit = 3}) {
    final list = [
      for (final e in chords.entries)
        if (e.value.tries >= 3 && e.value.rate < 0.8) e,
    ]..sort((a, b) => a.value.rate.compareTo(b.value.rate));
    return list.take(limit).toList();
  }

  /// 통째로 읽지 못한 기록을 그대로 옮겨 두는 자리. 다음 저장이 덮어써도
  /// 원래 글자는 남아요.
  static const _brokenKey = 'practice.history.broken';

  static Future<PracticeHistory> load() async {
    SharedPreferences? prefs;
    String? raw;
    try {
      prefs = await SharedPreferences.getInstance();
      raw = prefs.getString(_key);
      if (raw == null) return PracticeHistory();
      final j = jsonDecode(raw) as Map<String, Object?>;
      // 한 항목이 망가져 있어도 나머지 기록은 살려요. 예전에는 하나만 못
      // 읽어도 빈 기록으로 시작해서, 다음 저장 때 전부 지워졌어요.
      final chords = <String, ChordStat>{};
      for (final e in _entries(j['chords'])) {
        _tolerant(() {
          chords[e.key as String] = ChordStat.fromJson(
            (e.value as Map).cast<String, Object?>(),
          );
        });
      }
      final sessions = <SessionRecord>[];
      for (final s in (j['sessions'] is List ? j['sessions'] as List : [])) {
        _tolerant(() {
          sessions.add(
            SessionRecord.fromJson((s as Map).cast<String, Object?>()),
          );
        });
      }
      final spots = <String, Map<int, SpotStat>>{};
      for (final song in _entries(j['spots'])) {
        for (final e in _entries(song.value)) {
          _tolerant(() {
            final stat = SpotStat.fromJson(
              (e.value as Map).cast<String, Object?>(),
            );
            (spots[song.key as String] ??= {})[int.parse(e.key as String)] =
                stat;
          });
        }
      }
      final days = <int, int>{};
      for (final e in _entries(j['days'])) {
        _tolerant(() {
          days[int.parse(e.key as String)] = (e.value as num).toInt();
        });
      }
      return PracticeHistory(
        chords: chords,
        sessions: sessions,
        spots: spots,
        days: days,
      );
    } catch (_) {
      if (prefs != null && raw != null) {
        try {
          await prefs.setString(_brokenKey, raw);
        } catch (_) {}
      }
      return PracticeHistory();
    }
  }

  static Iterable<MapEntry<Object?, Object?>> _entries(Object? map) =>
      map is Map ? map.entries : const [];

  static void _tolerant(void Function() read) {
    try {
      read();
    } catch (_) {}
  }

  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          'chords': {for (final e in chords.entries) e.key: e.value.toJson()},
          'sessions': [for (final s in sessions) s.toJson()],
          'spots': {
            for (final song in spots.entries)
              song.key: {
                for (final e in song.value.entries)
                  '${e.key}': e.value.toJson(),
              },
          },
          if (days.isNotEmpty)
            'days': {for (final e in days.entries) '${e.key}': e.value},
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
  ///
  /// 정박 비율은 박자 눈금 가까이에서 친 것만 세요 ([TimingScore]). 아무 때나 쳐도
  /// 0.6쯤 나오고, 메트로놈에 맞춰 친 전문 연주자의 녹음은 가운데값이 0.92예요
  /// (tool/eval_onsets.dart). 0.65 아래면 박자가 흔들린다고 봐요.
  static const lowerChordRate = 0.6;
  static const lowerTimingRate = 0.65;

  /// 평균이 이만큼(ms) 넘게 한쪽으로 밀려 있으면 기기 지연일 수 있다고 알려 줘요.
  static const latencyHintMs = 60;

  static CoachAdvice forSession(SessionRecord s) {
    final chord = s.chordRate, timing = s.timingRate;
    if (chord == null && timing == null) {
      return const CoachAdvice(message: '조금 더 길게 쳐 보면 다음 연습을 추천해 드릴게요.');
    }
    final lean = s.meanOffsetMs.abs() < 20
        ? ''
        : (s.meanOffsetMs < 0
                  ? ' 평균 ${-s.meanOffsetMs}ms 빨리 치는 편이에요.'
                  : ' 평균 ${s.meanOffsetMs}ms 늦게 치는 편이에요.') +
              (s.meanOffsetMs.abs() >= latencyHintMs
                  ? ' 늘 그렇다면 기기 지연일 수 있어요. 설정의 박자 보정을 다시 맞춰 보세요.'
                  : '');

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
    // 판정한 코드가 서넛뿐이면 코드 점수는 안 내지만 ([SessionRecord.chordRate]),
    // 그 몇 개가 틀렸는데 박자만 보고 올리라고 하지는 않아요.
    final fewChordsOk =
        s.chords == 0 ||
        (s.goodChords + s.closeChords / 2) / s.chords >= raiseChordRate;
    final ready =
        (chord == null ? fewChordsOk : chord >= raiseChordRate) &&
        (timing == null || timing >= raiseTimingRate);
    if (ready && !s.observedEnough) {
      // 일부만 들렸는데 "잘 쳤다"고 하지 않아요. 실제로 확인한 만큼만 말해요.
      return CoachAdvice(
        message:
            '코드 ${s.playable}개 중 ${s.chords}개를 판정했어요. '
            '나머지는 소리를 알아듣지 못했어요. 같은 빠르기로 한 번 더 쳐 봐요.$lean',
      );
    }
    if (ready && !s.steady) {
      return CoachAdvice(
        message: '도중에 빠르기를 바꿨어요. 한 가지 빠르기로 끝까지 쳐 보면 다음 연습을 추천해 드릴게요.$lean',
      );
    }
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

/// 결과 창에서 가장 먼저 권하는 다음 연습 하나. 누르면 그 조건으로 바로 시작해요.
class NextAction {
  const NextAction({
    required this.label,
    required this.reason,
    this.loop,
    this.clearLoop = false,
    this.bpm,
    this.startAt,
  });

  /// 버튼에 쓰는 말. 예: "후렴 G → C만 70 BPM으로 반복"
  final String label;

  /// 왜 이걸 권하는지.
  final String reason;

  /// 되풀이할 구간 (그대로 두려면 null).
  final (int, int)? loop;

  /// 구간 반복을 끌지.
  final bool clearLoop;

  /// 바꿀 빠르기 (그대로 두려면 null).
  final double? bpm;

  /// 시작할 칸 (그대로 두려면 null).
  final int? startAt;

  /// 이 조건으로 맞추고 바로 연습을 시작해요.
  void run(PracticeController c) {
    apply(c);
    c.start();
  }

  /// 이 조건으로 맞추기만 해요 (시작은 사용자가 눌러요).
  void apply(PracticeController c) {
    if (c.running) c.stop();
    if (clearLoop) c.clearLoop();
    if (loop != null) c.setLoop(loop!.$1, loop!.$2);
    if (bpm != null) c.setBpm(bpm!);
    if (startAt != null) c.nudge(startAt! - c.step);
  }

  static double _round5(double bpm) => (bpm / 5).round() * 5.0;

  /// [index]번 칸으로 넘어가는 전환의 이름. 예: "후렴 G → C"
  static String spotName(PracticeController c, int index) {
    String name(int i) => c.steps[i].isRest ? '쉼' : c.shownChord(i);
    final section = c.steps[index].section;
    final pair = index > 0 ? '${name(index - 1)} → ${name(index)}' : name(0);
    return section == null ? pair : '$section $pair';
  }

  /// 약점을 한 줄로. 예: "바꾼 5번 가운데 4번 늦음"
  static String weakText(WeakSpot w) => [
    if (w.weakStart) '바꾼 ${w.startTries}번 가운데 ${w.late}번 늦음',
    if (w.weakChord) '${w.chordTries}번 가운데 ${w.wrong}번 틀림',
  ].join(' · ');

  /// 지금 상태에서 가장 도움이 되는 다음 연습을 골라요. 권할 것이 없으면 null.
  ///
  /// 1. 구간 반복 중: 같은 빠르기로 두 바퀴를 연달아 잘 치면 빠르기를 올리고
  ///    (원래 빠르기까지), 원래 빠르기에서도 되면 구간 반복을 끄고 처음부터.
  ///    두 바퀴 연달아 많이 놓치면 더 느리게.
  /// 2. 되풀이해서 막히는 전환이 있으면: 그 자리만 느리게 반복.
  /// 3. 그 밖에는 전체 결과를 보고 빠르기를 올리거나 내려요.
  static NextAction? choose({
    required PracticeController c,
    required PracticeHistory history,
    required String songId,
    SessionRecord? session,
  }) {
    final bpm = c.bpm.round();
    final loop = c.loop;
    final laps = [
      if (loop != null)
        for (final p in c.passes)
          if (p.complete && p.from == loop.$1 && p.to == loop.$2) p,
    ];
    // 구간을 잡기만 하고 아직 한 바퀴도 안 쳤으면 아래의 다른 추천으로 넘어가요.
    if (laps.isNotEmpty) {
      // 잘 친 바퀴: 쳐야 하는 코드를 충분히 판정했고, "다름"이 없고, "비슷"이 절반을
      // 넘지 않고, 늦게 바꾼 곳이 없어요. ("비슷"만 나오는 바퀴는 장조 자리에 단조를
      // 치는 것처럼 다른 코드를 치고 있는 것일 수 있어요.)
      bool clean(PracticeSummary s) =>
          s.judgedChords > 0 &&
          s.observedEnough &&
          s.goodChords + s.closeChords == s.judgedChords &&
          s.closeChords * 2 <= s.judgedChords &&
          s.lateStarts == 0;
      // 많이 놓친 바퀴: 쳐야 하는 코드의 절반 넘게 틀렸거나, 바꾼 곳의 절반 넘게 늦었어요.
      // 판정하지 못한 칸은 틀린 것으로 세지 않아요.
      bool rough(PracticeSummary s) {
        final missed = s.judgedChords - s.goodChords - s.closeChords;
        final of = s.playable > 0 ? s.playable : s.judgedChords;
        return missed > 0 && missed * 2 >= of ||
            s.starts > 0 && s.lateStarts * 2 >= s.starts;
      }

      var cleanRun = 0, roughRun = 0;
      for (final p in laps.reversed) {
        // 도중에 빠르기를 바꾼 바퀴는 어느 빠르기의 기록도 아니에요.
        if (!p.steady || p.bpm.round() != bpm) break;
        if (clean(p.summary) && roughRun == 0) {
          cleanRun++;
        } else if (rough(p.summary) && cleanRun == 0) {
          roughRun++;
        } else {
          break;
        }
      }
      final home = c.homeBpm.round();
      if (cleanRun >= 2 && bpm < home) {
        final step = (home * 0.1).round() < 5 ? 5 : (home * 0.1).round();
        final next = bpm + step >= home ? home : bpm + step;
        return NextAction(
          label: next == home
              ? '이 구간을 원래 빠르기($next BPM)로 연습'
              : '이 구간을 $next BPM으로 올려서 연습',
          reason: '$bpm BPM으로 $cleanRun바퀴를 연달아 잘 쳤어요.',
          bpm: next.toDouble(),
        );
      }
      if (cleanRun >= 2) {
        return NextAction(
          label: '구간 반복을 끄고 처음부터 연습',
          reason:
              '이 구간은 $bpm BPM으로 $cleanRun바퀴를 연달아 잘 쳤어요. '
              '이제 곡 전체에 이어서 쳐 봐요.',
          clearLoop: true,
          startAt: 0,
        );
      }
      final slower = _round5(bpm * 0.85).clamp(PracticeController.minBpm, 999);
      if (roughRun >= 2 && slower < bpm) {
        return NextAction(
          label: '이 구간을 ${slower.round()} BPM으로 낮춰서 연습',
          reason: '$roughRun바퀴 연달아 놓친 곳이 많아요. 더 천천히 해 봐요.',
          bpm: slower.toDouble(),
        );
      }
      final last = laps.last;
      final seen = last.summary;
      return NextAction(
        label: '이 구간을 같은 빠르기로 한 번 더',
        reason: !last.steady
            ? '방금 바퀴는 도중에 빠르기를 바꿨어요. $bpm BPM으로 끝까지 쳐 봐요.'
            : !seen.observedEnough
            ? '방금 바퀴는 코드 ${seen.playable}개 중 ${seen.judgedChords}개를 판정했어요. '
                  '나머지는 소리를 알아듣지 못했어요. 마이크 가까이에서 또렷하게 쳐 보세요.'
            : cleanRun == 1
            ? '방금 바퀴는 잘 쳤어요. 한 바퀴 더 잘 치면 빠르기를 올려요.'
            : '아직 고르지 않아요. 같은 빠르기로 몇 바퀴 더 쳐 봐요.',
      );
    }

    final weak = history.weakSpots(songId, c.steps, limit: 1);
    if (weak.isNotEmpty) {
      final w = weak.first;
      final slow = _round5(bpm * 0.8).clamp(PracticeController.minBpm, bpm);
      return NextAction(
        label: '${spotName(c, w.index)}만 ${slow.round()} BPM으로 반복',
        reason: '${spotName(c, w.index)}: ${weakText(w)}',
        loop: w.loopIn(c.steps.length),
        bpm: slow.toDouble(),
      );
    }

    if (session == null) return null;
    if (session.chordRate == null && session.timingRate == null) return null;
    final advice = CoachAdvice.forSession(session);
    final from = session.from ?? 0;
    final where = from == 0 ? '처음부터' : '같은 곳부터';
    final next = advice.suggestedBpm;
    return NextAction(
      label: next == null
          ? '같은 빠르기로 $where 한 번 더'
          : '${next.round()} BPM으로 ${next < session.bpm ? '낮춰서' : '올려서'} '
                '$where 연습',
      reason: advice.message,
      bpm: next,
      startAt: from,
    );
  }
}
