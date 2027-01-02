// 코드 전환 훈련: 두 코드를 번갈아 치면 몇 번 바꿨는지 세요.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/practice/audio/practice_audio_base.dart';
import 'package:korean_chord_app/practice/change_drill.dart';
import 'package:korean_chord_app/practice/chord_tones.dart';
import 'package:korean_chord_app/practice/model/note_model.dart';
import 'package:korean_chord_app/practice/practice_day.dart';
import 'package:korean_chord_app/practice/string_check.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'low_rate_test.dart' show addStrumAt;
import 'practice_test.dart' show FakeAudio, sampleRate;

/// 마이크를 켜고 끈 횟수를 세는 가짜 소리 장치.
class CountingAudio extends FakeAudio {
  int started = 0, stopped = 0;
  MicStatus status = MicStatus.ok;

  @override
  Future<MicStatus> startMic() async {
    started++;
    return status;
  }

  @override
  void stopMic() => stopped++;
}

/// [chords]를 [every]초마다 하나씩 친 소리 (첫 코드는 0.5초에).
Float32List played(
  List<String> chords, {
  double every = 1.0,
  double gain = 0.3,
  double tail = 1.5,
}) {
  final out = Float32List(
    ((0.5 + chords.length * every + tail) * sampleRate).round(),
  );
  for (var i = 0; i < chords.length; i++) {
    addStrumAt(
      out,
      sampleRate,
      chords[i],
      at: 0.5 + i * every,
      gain: gain,
      until: i + 1 < chords.length ? 0.5 + (i + 1) * every : null,
    );
  }
  return out;
}

/// [signal]을 처음부터 [until]초까지 훈련에 들려줘요.
void feed(ChangeDrill drill, FakeAudio audio, double until) {
  for (var t = audio.now + 0.03; t <= until; t += 0.03) {
    audio.now = t;
    drill.listenNow();
  }
}

ChangeDrill drillOf(
  FakeAudio audio,
  String a,
  String b, {
  int seconds = 60,
  bool micAlreadyOn = true,
}) => ChangeDrill(
  audio: audio,
  first: a,
  second: b,
  seconds: seconds,
  micAlreadyOn: micAlreadyOn,
);

/// 운지대로 친 [chord]의 음이 다 또렷하게 들리는 소리 조각.
Float64List heard(String chord, {Set<int> without = const {}}) {
  final probs = Float64List(NoteModel.size);
  for (final midi in StringCheck.expectedNotes(chord)!) {
    if (midi == null || without.contains(midi % 12)) continue;
    probs[midi - NoteModel.lowMidi] = 0.95;
  }
  return probs;
}

ChangeCounter counterOf(String a, String b) => ChangeCounter(
  tones: [ChordTones.expected(a)!, ChordTones.expected(b)!],
  notes: [StringCheck.expectedNotes(a), StringCheck.expectedNotes(b)],
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('소리로', () {
    test('G와 C를 1초마다 번갈아 열 번 치면 아홉 번 바꾼 것으로 센다', () {
      final audio = FakeAudio()
        ..signal = played([for (var i = 0; i < 10; i++) i.isEven ? 'G' : 'C']);
      final drill = drillOf(audio, 'G', 'C')..begin();
      feed(drill, audio, 11.5);
      drill.counter.finish();
      expect(drill.counter.changes, 9);
      expect(drill.counter.clean, 9);
      expect(drill.counter.unclear, 0);
      expect(drill.counter.counted, [4, 5]);
      drill.dispose();
    });

    test('어느 코드부터 쳐도 된다 (C부터 시작)', () {
      final audio = FakeAudio()
        ..signal = played([for (var i = 0; i < 6; i++) i.isEven ? 'C' : 'G']);
      final drill = drillOf(audio, 'G', 'C')..begin();
      feed(drill, audio, 1.2);
      expect(drill.sounding, 'C');
      expect(drill.next, 'G');
      feed(drill, audio, 7.5);
      drill.counter.finish();
      expect(drill.counter.changes, 5);
      drill.dispose();
    });

    test('한 코드만 계속 치면 0번', () {
      final audio = FakeAudio()..signal = played(List.filled(10, 'G'));
      final drill = drillOf(audio, 'G', 'C')..begin();
      feed(drill, audio, 11.5);
      drill.counter.finish();
      expect(drill.sounding, 'G');
      expect(drill.counter.changes, 0);
      expect(drill.counter.unclear, 0);
      drill.dispose();
    });

    test('A 자리에 Am을 치면 A로 바꾼 것은 세지 않는다', () {
      final audio = FakeAudio()
        ..signal = played([for (var i = 0; i < 10; i++) i.isEven ? 'G' : 'Am']);
      final drill = drillOf(audio, 'G', 'A')..begin();
      feed(drill, audio, 11.5);
      drill.counter.finish();
      expect(drill.counter.counted[1], 0, reason: 'A는 한 번도 제대로 안 울렸어요');
      expect(drill.counter.missed[1], greaterThanOrEqualTo(4));
      drill.dispose();
    });

    test('0.7초마다 바꿔도 센다', () {
      final audio = FakeAudio()
        ..signal = played([
          for (var i = 0; i < 12; i++) i.isEven ? 'Em' : 'D',
        ], every: 0.7);
      final drill = drillOf(audio, 'Em', 'D')..begin();
      feed(drill, audio, 0.5 + 12 * 0.7 + 1);
      drill.counter.finish();
      expect(drill.counter.changes, 11);
      drill.dispose();
    });

    test('100분의 1 크기로 들어와도 센다', () {
      final audio = FakeAudio()
        ..signal = played([
          for (var i = 0; i < 10; i++) i.isEven ? 'G' : 'C',
        ], gain: 0.003);
      final drill = drillOf(audio, 'G', 'C')..begin();
      feed(drill, audio, 11.5);
      drill.counter.finish();
      // 맨 처음 친 소리는 키우기 전이라 놓칠 수 있어요.
      expect(drill.counter.changes, greaterThanOrEqualTo(8));
      drill.dispose();
    });

    test('조용하면 시간을 재지 않고 기다린다', () {
      final audio = FakeAudio()..signal = Float32List((5 * sampleRate).round());
      final drill = drillOf(audio, 'G', 'C', seconds: 3)..begin();
      feed(drill, audio, 4.9);
      expect(drill.waiting, isTrue);
      expect(drill.remaining, 3);
      expect(drill.done, isFalse);
      drill.dispose();
    });
  });

  group('시간', () {
    test('첫 코드가 들린 때부터 재고, 다 되면 결과를 남기고 멈춘다', () {
      final audio = FakeAudio()
        ..signal = played([for (var i = 0; i < 12; i++) i.isEven ? 'G' : 'C']);
      PracticeDay.clock = () => DateTime(2027, 1, 2, 21);
      addTearDown(() => PracticeDay.clock = DateTime.now);
      final drill = drillOf(audio, 'G', 'C', seconds: 5);
      var notified = 0;
      drill.addListener(() => notified++);
      drill.begin();
      feed(drill, audio, 2.0);
      expect(drill.running, isTrue);
      expect(drill.waiting, isFalse);
      // 첫 코드는 0.5초에 쳤어요.
      expect(drill.counter.startedAt, closeTo(0.6, 0.25));
      expect(
        drill.remaining,
        closeTo(5 - (2.0 - drill.counter.startedAt!), 0.05),
      );
      feed(drill, audio, 7.0);
      expect(drill.done, isTrue);
      expect(drill.running, isFalse);
      final result = drill.result!;
      expect(result.seconds, 5);
      expect(result.day, PracticeDay.of(DateTime(2027, 1, 2)));
      // 0.5초부터 5초 동안: 1.5, 2.5, 3.5, 4.5, (5.5)초에 바꿨어요.
      expect(result.changes, inInclusiveRange(4, 5));
      expect(result.perMinute, closeTo(result.changes * 12, 0.001));
      expect(notified, greaterThan(5));
      // 끝난 뒤에는 더 세지 않아요.
      feed(drill, audio, 9.0);
      expect(drill.result!.changes, result.changes);
      drill.dispose();
    });

    test('그만두면 결과를 남기지 않는다', () {
      final audio = FakeAudio()
        ..signal = played([for (var i = 0; i < 6; i++) i.isEven ? 'G' : 'C']);
      final drill = drillOf(audio, 'G', 'C')..begin();
      feed(drill, audio, 3.0);
      drill.cancel();
      expect(drill.running, isFalse);
      expect(drill.done, isFalse);
      expect(drill.result, isNull);
      drill.dispose();
    });
  });

  group('마이크', () {
    test('훈련이 켠 마이크는 끝나면 끈다', () async {
      final audio = CountingAudio()
        ..signal = played([for (var i = 0; i < 6; i++) i.isEven ? 'G' : 'C']);
      final drill = drillOf(audio, 'G', 'C', seconds: 2, micAlreadyOn: false);
      expect(await drill.start(), MicStatus.ok);
      expect(audio.started, 1);
      feed(drill, audio, 4.0);
      expect(drill.done, isTrue);
      expect(audio.stopped, 1);
      drill.dispose();
      expect(audio.stopped, 1);
    });

    test('이미 켜져 있던 마이크는 건드리지 않는다', () async {
      final audio = CountingAudio()
        ..signal = played([for (var i = 0; i < 6; i++) i.isEven ? 'G' : 'C']);
      final drill = drillOf(audio, 'G', 'C', seconds: 2);
      expect(await drill.start(), MicStatus.ok);
      feed(drill, audio, 4.0);
      drill.dispose();
      expect(audio.started, 0);
      expect(audio.stopped, 0);
    });

    test('마이크를 못 켜면 시작하지 않는다', () async {
      final audio = CountingAudio()..status = MicStatus.denied;
      final drill = drillOf(audio, 'G', 'C', micAlreadyOn: false);
      expect(await drill.start(), MicStatus.denied);
      expect(drill.running, isFalse);
      drill.dispose();
      expect(audio.stopped, 0);
    });

    test('도중에 나가면 켠 마이크를 끈다', () async {
      final audio = CountingAudio()..signal = played(['G', 'C']);
      final drill = drillOf(audio, 'G', 'C', micAlreadyOn: false);
      await drill.start();
      drill.dispose();
      expect(audio.stopped, 1);
    });
  });

  group('훈련할 수 있는 짝', () {
    test('소리로 가를 수 있는 두 코드만', () {
      expect(ChangeDrill.problem('G', 'C'), isNull);
      expect(ChangeDrill.problem('Am', 'F'), isNull);
      // 한쪽 음이 다른 쪽에 다 들어 있으면 어느 쪽을 치는지 알 수 없어요.
      expect(ChangeDrill.problem('C', 'Cmaj7'), isNotNull);
      expect(ChangeDrill.problem('C', 'C'), isNotNull);
      expect(ChangeDrill.problem('G', '???'), isNotNull);
    });
  });

  group('세는 규칙 (음으로 바로)', () {
    test('제대로 울린 것이 확인되면 떠나기 전에도 화면의 횟수가 오른다', () {
      final c = counterOf('G', 'C');
      var t = 0.0;
      for (var i = 0; i < 6; i++) {
        c.add(t += 0.09, heard('G'));
      }
      expect(c.at, 0);
      for (var i = 0; i < 6; i++) {
        c.add(t += 0.09, heard('C'));
      }
      expect(c.at, 1);
      expect(c.changes, 0, reason: '아직 C를 잡고 있어요');
      expect(c.shown, 1);
      c.finish();
      expect(c.changes, 1);
      expect(c.shown, 1);
    });

    test('잠깐 스친 소리에서 돌아온 것은 세지 않는다', () {
      final c = counterOf('G', 'C');
      var t = 0.0;
      for (var i = 0; i < 8; i++) {
        c.add(t += 0.09, heard('G'));
      }
      // C에만 있는 음(도, 미)만 0.27초 들렸어요 (C 코드가 제대로 울린 것은 아니에요).
      final blip = Float64List(NoteModel.size)
        ..[48 - NoteModel.lowMidi] = 0.9
        ..[52 - NoteModel.lowMidi] = 0.9;
      for (var i = 0; i < 3; i++) {
        c.add(t += 0.09, blip);
      }
      for (var i = 0; i < 8; i++) {
        c.add(t += 0.09, heard('G'));
      }
      c.finish();
      expect(c.changes, 0);
      expect(c.shown, 0);
    });

    test('제대로 안 울렸어도 한동안 잡고 있었으면, 거기서 돌아온 것은 센다', () {
      final c = counterOf('G', 'C');
      var t = 0.0;
      for (var i = 0; i < 8; i++) {
        c.add(t += 0.09, heard('G'));
      }
      final poor = Float64List(NoteModel.size)
        ..[48 - NoteModel.lowMidi] = 0.9
        ..[52 - NoteModel.lowMidi] = 0.9;
      for (var i = 0; i < 9; i++) {
        c.add(t += 0.09, poor);
      }
      expect(c.at, 1);
      expect(c.shown, 0, reason: '제대로 울리기 전에는 화면의 횟수도 안 올라요');
      for (var i = 0; i < 8; i++) {
        c.add(t += 0.09, heard('G'));
      }
      c.finish();
      expect(c.unclear, 1, reason: 'C는 제대로 안 울렸어요');
      expect(c.changes, 1, reason: 'G로 돌아온 것은 제대로 울렸어요');
      expect(c.counted, [1, 0]);
      expect(c.missed, [0, 1]);
    });

    test('음 하나가 빠진 것은 세고, 그 음을 옆 음으로 친 것은 세지 않는다', () {
      // Am에서 3음(도)이 빠졌을 때와, 도 대신 도#(A 코드의 3음)이 들렸을 때.
      for (final (wrongThird, counted) in [(false, 1), (true, 0)]) {
        final c = counterOf('G', 'Am');
        var t = 0.0;
        for (var i = 0; i < 8; i++) {
          c.add(t += 0.09, heard('G'));
        }
        final played = heard('Am', without: {0});
        if (wrongThird) played[61 - NoteModel.lowMidi] = 0.95;
        for (var i = 0; i < 8; i++) {
          c.add(t += 0.09, played);
        }
        c.finish();
        expect(c.changes, counted, reason: '틀린 3음: $wrongThird');
        expect(c.clean, 0, reason: '음이 빠졌으니 "줄이 다 울린" 것은 아니에요');
      }
    });

    test('옆 음이 아주 또렷하지 않아도, 빠진 음의 바로 위든 아래든 바꿔 친 것으로 본다', () {
      // (치려던 코드, 빠진 음, 대신 들린 음): Am의 도 대신 도#, A의 도# 대신 도.
      for (final (chord, missing, instead) in [('Am', 0, 61), ('A', 1, 60)]) {
        for (final wrong in [false, true]) {
          final c = counterOf('G', chord);
          var t = 0.0;
          for (var i = 0; i < 8; i++) {
            c.add(t += 0.09, heard('G'));
          }
          final played = heard(chord, without: {missing});
          // "코드에 없는 음"으로 칠 만큼(0.8)은 아니고, 들리긴 한 크기예요.
          if (wrong) played[instead - NoteModel.lowMidi] = 0.65;
          for (var i = 0; i < 8; i++) {
            c.add(t += 0.09, played);
          }
          c.finish();
          expect(c.changes, wrong ? 0 : 1, reason: '$chord, 바꿔 침: $wrong');
        }
      }
    });

    test('코드 음이 약하게 들렸어도 바로 옆 음이 그보다 크게 들렸으면 세지 않는다', () {
      // A(라 도# 미)를 칠 자리에 Am(라 도 미)을 치면, 라의 배음 때문에 도#도 약하게
      // 잡혀요. 그래서 "빠진 음이 없다"고 보고 세던 것을 막아요.
      // 거꾸로 Am 자리에 A를 쳤을 때도 같아요 (옆 음이 위에 있는 경우).
      // (칠 코드, 그 코드의 3음, 대신 들린 옆 음, 3음의 크기, 옆 음의 크기, 세는지)
      for (final (chord, third, near, thirdLevel, nearLevel, counted) in [
        ('A', 1, 60, 0.30, 0.65, 0), // 도가 도#보다 훨씬 커요: 단조를 친 거예요.
        ('Am', 0, 61, 0.30, 0.65, 0), // 도#이 도보다 훨씬 커요: 장조를 친 거예요.
        ('A', 1, 60, 0.95, 0.30, 1), // 도#이 또렷하고 도는 살짝: 맞게 친 거예요.
        ('A', 1, 60, 0.30, 0.20, 1), // 도가 너무 작아요 (0.25보다 작음).
        ('A', 1, 60, 0.05, 0.20, 1), // 도#이 빠졌을 뿐, 도를 쳤다고 볼 만큼은 아니에요.
        ('A', 1, 60, 0.60, 0.65, 1), // 도가 조금 더 크지만 차이가 0.1이 안 돼요.
      ]) {
        final c = counterOf('G', chord);
        var t = 0.0;
        for (var i = 0; i < 8; i++) {
          c.add(t += 0.09, heard('G'));
        }
        final played = heard(chord);
        for (var i = 0; i < played.length; i++) {
          if ((NoteModel.lowMidi + i) % 12 == third && played[i] > 0) {
            played[i] = thirdLevel;
          }
        }
        played[near - NoteModel.lowMidi] = nearLevel;
        for (var i = 0; i < 8; i++) {
          c.add(t += 0.09, played);
        }
        c.finish();
        expect(
          c.changes,
          counted,
          reason: '$chord: 3음 $thirdLevel, 옆 음 $nearLevel',
        );
      }
    });

    test('코드 음끼리 반음 차이일 때 (Cmaj7의 시와 도) 한쪽이 더 커도 센다', () {
      final c = counterOf('G', 'Cmaj7');
      var t = 0.0;
      for (var i = 0; i < 8; i++) {
        c.add(t += 0.09, heard('G'));
      }
      final played = heard('Cmaj7');
      for (var i = 0; i < played.length; i++) {
        if ((NoteModel.lowMidi + i) % 12 == 0 && played[i] > 0) played[i] = 0.6;
      }
      for (var i = 0; i < 8; i++) {
        c.add(t += 0.09, played);
      }
      c.finish();
      expect(c.changes, 1);
    });

    test('첫 코드는 더 잘 맞는 쪽으로 알아듣고, 그 소리가 처음 들린 때부터 시간을 잰다', () {
      final c = counterOf('G', 'C');
      c.add(1.00, heard('C'));
      expect(c.at, isNull);
      c.add(1.09, heard('C'));
      expect(c.at, 1);
      expect(c.startedAt, 1.00);
    });

    test('다른 코드의 음이 희미하게만 들리면 바꿨다고 하지 않는다', () {
      final c = counterOf('G', 'C');
      var t = 0.0;
      for (var i = 0; i < 6; i++) {
        c.add(t += 0.09, heard('G'));
      }
      // 솔만 또렷하고 (시, 레는 잦아듦) C에만 있는 도, 미가 희미하게 들려요.
      final faint = Float64List(NoteModel.size)
        ..[55 - NoteModel.lowMidi] = 0.9
        ..[48 - NoteModel.lowMidi] = 0.2
        ..[52 - NoteModel.lowMidi] = 0.2;
      for (var i = 0; i < 6; i++) {
        c.add(t += 0.09, faint);
      }
      expect(c.at, 0);
    });

    test('지금 코드의 음이 더 크게 울리는 동안에는 바꿨다고 하지 않는다', () {
      final c = counterOf('G', 'C');
      var t = 0.0;
      for (var i = 0; i < 6; i++) {
        c.add(t += 0.09, heard('G'));
      }
      // G를 잡은 채로 도, 미가 섞여 들려요 (꾸밈음이나 옆 줄을 건드린 소리).
      final mixed = heard('G')
        ..[48 - NoteModel.lowMidi] = 0.5
        ..[52 - NoteModel.lowMidi] = 0.5;
      for (var i = 0; i < 6; i++) {
        c.add(t += 0.09, mixed);
      }
      expect(c.at, 0);
      c.finish();
      expect(c.changes, 0);
      expect(c.unclear, 0);
    });

    test('아주 잠깐 잡았다 떠난 코드는 바꾼 직후의 소리로 판정한다', () {
      final c = counterOf('G', 'C');
      var t = 0.0;
      for (var i = 0; i < 6; i++) {
        c.add(t += 0.09, heard('G'));
      }
      // C를 0.36초만 잡았어요: 알아채는 데 두 조각, 남은 두 조각으로 판정해요.
      for (var i = 0; i < 4; i++) {
        c.add(t += 0.09, heard('C'));
      }
      for (var i = 0; i < 6; i++) {
        c.add(t += 0.09, heard('G'));
      }
      c.finish();
      expect(c.unclear, 0);
      expect(c.changes, 2, reason: 'C로 간 것과 G로 돌아온 것');
      expect(c.counted, [1, 1]);
    });

    test('바꾼 바로 뒤의 소리는 판정에 쓰지 않는다 (앞 코드의 울림이 빈 줄을 채워요)', () {
      final c = counterOf('G', 'C');
      var t = 0.0;
      for (var i = 0; i < 6; i++) {
        c.add(t += 0.09, heard('G'));
      }
      // 바꾼 직후에는 앞 코드(G)의 솔이 아직 울려서 C가 다 울린 것처럼 들리지만,
      // 그 뒤로는 솔(3번 줄)이 안 울려요.
      for (var i = 0; i < 3; i++) {
        c.add(t += 0.09, heard('C'));
      }
      for (var i = 0; i < 6; i++) {
        c.add(t += 0.09, heard('C', without: {7}));
      }
      c.finish();
      expect(c.changes, 1);
      expect(c.clean, 0, reason: '솔이 빠졌으니 줄이 다 울린 것은 아니에요');
    });

    test('사전과 다른 운지로 잡아도, 코드의 음이 빠짐없이 들리면 센다', () {
      // C를 높은 자리에서 잡은 소리: 도 미 솔이 다 있지만 사전의 줄별 음과는 달라요.
      Float64List highC({bool third = true}) {
        final probs = Float64List(NoteModel.size);
        for (final midi in [60, if (third) 64, 67, 72]) {
          probs[midi - NoteModel.lowMidi] = 0.95;
        }
        return probs;
      }

      for (final (third, counted) in [(true, 1), (false, 0)]) {
        final c = counterOf('G', 'C');
        var t = 0.0;
        for (var i = 0; i < 8; i++) {
          c.add(t += 0.09, heard('G'));
        }
        for (var i = 0; i < 8; i++) {
          c.add(t += 0.09, highC(third: third));
        }
        c.finish();
        expect(c.changes, counted, reason: '미가 들림: $third');
        expect(c.clean, counted);
        expect(c.unclear, 1 - counted, reason: '음이 빠졌으면 운지대로 본 것을 따라요');
      }

      // 맨 처음 코드도 다른 운지로 알아들어요.
      final first = counterOf('G', 'C');
      first.add(0.09, highC());
      first.add(0.18, highC());
      expect(first.at, 1);
    });

    test('바꾼 직후에는 다시 바꿨다고 하지 않는다', () {
      final c = counterOf('G', 'C');
      var t = 0.0;
      for (var i = 0; i < 6; i++) {
        c.add(t += 0.09, heard('G'));
      }
      c.add(t += 0.09, heard('C'));
      c.add(t += 0.09, heard('C'));
      expect(c.at, 1);
      // 0.25초 안에 G가 다시 들려도 (앞 코드의 남은 울림) 넘어가지 않아요.
      c.add(t += 0.09, heard('G'));
      c.add(t += 0.09, heard('G'));
      expect(c.at, 1);
      c.add(t += 0.09, heard('G'));
      c.add(t += 0.09, heard('G'));
      expect(c.at, 0);
    });

    test('조용한 조각이 끼면 처음부터 다시 센다', () {
      final c = counterOf('G', 'C');
      var t = 0.0;
      c.add(t += 0.09, heard('G'));
      c.add(t += 0.09, null);
      c.add(t += 0.09, heard('G'));
      expect(c.at, isNull);
      c.add(t += 0.09, heard('G'));
      expect(c.at, 0);
    });
  });

  group('기록', () {
    test('두 코드의 순서와 상관없이 같은 전환으로 모은다', () {
      final h = DrillHistory();
      h.add(
        'G',
        'C',
        const DrillResult(changes: 20, clean: 18, unclear: 1, seconds: 60),
      );
      h.add(
        'C',
        'G',
        const DrillResult(changes: 24, clean: 20, unclear: 0, seconds: 60),
      );
      h.add(
        'C',
        'G',
        const DrillResult(changes: 30, clean: 20, unclear: 0, seconds: 30),
      );
      expect(h.of('G', 'C'), hasLength(3));
      expect(h.best('G', 'C', seconds: 60)!.changes, 24);
      expect(h.best('G', 'C', seconds: 30)!.changes, 30);
      expect(h.best('G', 'D', seconds: 60), isNull);
    });

    test('저장했다가 다시 읽는다', () async {
      final h = DrillHistory();
      h.add(
        'Am',
        'F',
        const DrillResult(
          changes: 12,
          clean: 9,
          unclear: 3,
          seconds: 60,
          day: 20000,
        ),
      );
      await h.save();
      final again = await DrillHistory.load();
      final r = again.of('F', 'Am').single;
      expect(
        (r.changes, r.clean, r.unclear, r.seconds, r.day),
        (12, 9, 3, 60, 20000),
      );
    });

    test('전환마다 최근 것만 남긴다', () {
      final h = DrillHistory();
      for (var i = 0; i < DrillHistory.kept + 5; i++) {
        h.add(
          'G',
          'C',
          DrillResult(changes: i, clean: i, unclear: 0, seconds: 60),
        );
      }
      expect(h.of('G', 'C'), hasLength(DrillHistory.kept));
      expect(h.of('G', 'C').first.changes, 5);
      for (var i = 0; i < DrillHistory.maxPairs + 3; i++) {
        h.add(
          'X$i',
          'Y',
          const DrillResult(changes: 1, clean: 1, unclear: 0, seconds: 60),
        );
      }
      expect(h.results, hasLength(DrillHistory.maxPairs));
      expect(h.of('G', 'C'), isEmpty, reason: '가장 오래전에 한 전환부터 지워요');
    });

    test('망가진 기록은 빈 기록으로 읽는다', () async {
      SharedPreferences.setMockInitialValues({'practice.drills': '{oops'});
      expect((await DrillHistory.load()).results, isEmpty);
    });
  });
}
