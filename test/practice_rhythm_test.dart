import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/chord/chord_sheet_parser.dart';
import 'package:korean_chord_app/chord/sheet_editing.dart';
import 'package:korean_chord_app/models/song.dart';
import 'package:korean_chord_app/practice/practice_controller.dart';
import 'package:korean_chord_app/practice/practice_timeline.dart';

import 'practice_test.dart' show FakeAudio;

/// 박을 하나씩 흘려보내는 도우미. 박 사이는 [interval]초.
class Beats {
  Beats(this.audio, {this.interval = 0.5});
  final FakeAudio audio;
  double interval;
  int beat = 0;
  double time = 0;

  void tick([int n = 1]) {
    for (var i = 0; i < n; i++) {
      audio.onBeat?.call(beat, time);
      beat++;
      time += interval;
    }
  }

  /// 메트로놈을 새로 켰을 때 (박 번호가 0부터 다시 시작해요).
  void restart() => beat = 0;
}

void main() {
  const sheet = '[C]하나 [G]둘 [Am]셋 [F]넷\n[C]다섯 [G]여섯';

  List<PracticeStep> steps([List<int?>? beats]) =>
      buildPracticeSteps(ChordSheetParser.parse(sheet), beats: beats);

  group('코드마다의 길이', () {
    test('곡에 적힌 길이를 칸마다 붙인다', () {
      final s = steps([2, 2, 4, null, 8, 1]);
      expect(s.map((e) => e.beats), [2, 2, 4, null, 8, 1]);
      expect(s.map((e) => e.chord), ['C', 'G', 'Am', 'F', 'C', 'G']);
    });

    test('길이 정보가 없는 예전 곡은 그대로 연습된다', () {
      expect(steps().every((e) => e.beats == null), isTrue);
      final c = PracticeController(audio: FakeAudio(), steps: steps());
      expect(c.hasWrittenBeats, isFalse);
      expect(c.lengthOf(0), 4);
    });

    test('코드 수와 안 맞는 길이 목록은 쓰지 않는다', () {
      // 악보를 다른 곳에서 고쳐서 코드 수가 달라진 경우
      expect(steps([2, 2, 4]).every((e) => e.beats == null), isTrue);
    });

    test('2박·2박·4박 진행을 적힌 길이대로 따라간다', () {
      final audio = FakeAudio();
      final c = PracticeController(
        audio: audio,
        steps: steps([2, 2, 4, null, null, null]),
      )..start();
      final b = Beats(audio);
      b.tick(4); // 예비박
      expect(c.countIn, 1);
      b.tick(); // C 첫 박
      expect((c.step, c.countIn), (0, 0));
      b.tick(); // C 둘째 박
      expect(c.step, 0);
      b.tick(); // G
      expect(c.step, 1);
      b.tick(2); // Am
      expect(c.step, 2);
      b.tick(3);
      expect(c.step, 2);
      b.tick(); // F: 길이가 안 적힌 칸은 연습 화면에서 고른 길이(한 마디)
      expect(c.step, 3);
      expect(c.lengthOf(3), 4);
      b.tick(4);
      expect(c.step, 4);
    });

    test('연주 중에 빠르기를 바꿔도 코드 칸과 박이 어긋나지 않는다', () {
      final audio = FakeAudio();
      final c = PracticeController(
        audio: audio,
        steps: steps([2, 2, 4, 4, 4, 4]),
      )..start();
      final b = Beats(audio);
      b.tick(5); // 예비박 + C 첫 박
      c.setBpm(60); // 박 간격이 0.5초 → 1초로
      b.interval = 1.0;
      expect(audio.bpm, 60);
      b.tick(); // C 둘째 박
      expect(c.step, 0);
      b.tick(); // G: 박 수로 세니까 빠르기가 바뀌어도 같은 박에서 넘어가요
      expect(c.step, 1);
      expect(c.beatInBar, 2);
      b.tick(2);
      expect(c.step, 2);
      expect(c.beatInBar, 0);
    });

    test('멈췄다가 다시 시작하면 그 칸부터 예비박 뒤에 이어간다', () {
      final audio = FakeAudio();
      final c = PracticeController(
        audio: audio,
        steps: steps([2, 2, 4, 4, 4, 4]),
      )..start();
      final b = Beats(audio);
      b.tick(4 + 2 + 2 + 1); // Am의 첫 박까지
      expect(c.step, 2);
      c.stop();
      expect(c.running, isFalse);
      expect(c.step, 2);

      c.start();
      b.restart();
      b.tick(4);
      expect((c.step, c.countIn), (2, 1));
      b.tick(); // Am 첫 박부터 다시
      expect((c.step, c.countIn, c.beatInBar), (2, 0, 0));
      b.tick(4);
      expect(c.step, 3);
    });
  });

  group('구간 반복', () {
    test('고른 구간만 되풀이하고, 바퀴 사이에 예비박을 둔다', () {
      final audio = FakeAudio();
      final c = PracticeController(
        audio: audio,
        steps: steps([4, 4, 2, 2, 4, 4]),
      )..setLoop(3, 2); // 거꾸로 골라도 Am~F
      expect(c.loop, (2, 3));
      expect(c.step, 2);

      c.start();
      final b = Beats(audio);
      b.tick(4);
      expect(c.countIn, 1);
      b.tick(); // Am (2박)
      expect(c.step, 2);
      b.tick(2); // F (2박)
      expect(c.step, 3);
      b.tick(2); // 구간 끝 → 예비박
      expect(c.running, isTrue);
      expect(c.step, 2);
      expect(c.countIn, greaterThanOrEqualTo(2));
      // 다음 바퀴는 마디의 첫 박(센 박)에서 시작해요.
      while (c.countIn > 0) {
        b.tick();
      }
      expect(c.step, 2);
      expect(c.beatInBar, 0);
      b.tick(2);
      expect(c.step, 3);
    });

    test('구간이 한 마디로 딱 떨어지면 예비박은 한 마디', () {
      final audio = FakeAudio();
      final c = PracticeController(audio: audio, steps: steps())
        ..setLoop(1, 1)
        ..start();
      final b = Beats(audio);
      b.tick(4 + 4); // 예비박 + G 한 마디
      expect(c.step, 1);
      b.tick(); // 구간 끝
      expect(c.countIn, 4);
      b.tick(4);
      expect((c.step, c.countIn, c.beatInBar), (1, 0, 0));
    });

    test('구간 밖에서 시작하면 구간의 처음으로 간다', () {
      final c = PracticeController(audio: FakeAudio(), steps: steps())
        ..setLoop(2, 3)
        ..nudge(2); // 5번째 칸으로
      expect(c.step, 4);
      c.start();
      expect(c.step, 2);
    });

    test('구간을 풀면 끝까지 이어서 친다', () {
      final audio = FakeAudio();
      final c = PracticeController(audio: audio, steps: steps())
        ..setLoop(4, 5)
        ..clearLoop();
      expect(c.loop, isNull);
      c.start();
      final b = Beats(audio);
      b.tick(4 + 4 * 2 + 1);
      expect(c.running, isFalse); // 마지막 칸까지 치고 끝
    });
  });

  group('느리게 연습하고 원래 빠르기로', () {
    test('원래 빠르기의 몇 %로 낮췄다가 되돌린다', () {
      final audio = FakeAudio();
      final c = PracticeController(audio: audio, steps: steps(), bpm: 120);
      expect(c.homeBpm, 120);
      c.setSpeed(75);
      expect(c.bpm, 90);
      expect(c.speedPercent, 75);
      c.setSpeed(100);
      expect(c.bpm, 120);
    });

    test('느리게 저장해 둔 곡도 원래 빠르기를 기억한다', () {
      final c = PracticeController(
        audio: FakeAudio(),
        steps: steps(),
        bpm: 60,
        homeBpm: 100,
      );
      expect(c.speedPercent, 60);
      c.setSpeed(100);
      expect(c.bpm, 100);
    });
  });

  group('편집 화면의 코드 길이', () {
    test('저장했다가 다시 열어도 코드마다의 길이가 남는다', () {
      final lines = EditLine.parse(sheet);
      lines[0].setBeats(0, 2);
      lines[0].setBeats(1, 2);
      lines[1].setBeats(1, 8);
      final song = Song(
        id: 't',
        title: '시험',
        artist: '',
        originalKey: 'C',
        sheet: EditLine.join(lines),
        beats: EditLine.joinBeats(lines),
      );
      final back = Song.fromJson(song.toJson());
      expect(back.beats, [2, 2, null, null, null, 8]);
      final reopened = EditLine.parse(back.sheet, beats: back.beats);
      expect(reopened[0].beats, [2, 2, null, null]);
      expect(reopened[1].beats, [null, 8]);
      // 연습 칸에도 같은 순서로 붙어요.
      expect(
        buildPracticeSteps(
          ChordSheetParser.parse(back.sheet),
          beats: back.beats,
        ).map((e) => e.beats),
        [2, 2, null, null, null, 8],
      );
    });

    test('길이를 하나도 안 정한 곡은 저장되는 모양이 예전과 같다', () {
      final lines = EditLine.parse(sheet);
      expect(EditLine.joinBeats(lines), isNull);
      const song = Song(
        id: 't',
        title: '시험',
        artist: '',
        originalKey: 'C',
        sheet: sheet,
      );
      expect(song.toJson().containsKey('beats'), isFalse);
      expect(song.toJson().containsKey('bpm'), isFalse);
      // 예전에 저장한 곡(길이·빠르기 없음)도 그대로 읽혀요.
      final old = Song.fromJson(const {
        'id': 'a',
        'title': '옛 곡',
        'sheet': '[G]가 [C]나',
      });
      expect(old.beats, isNull);
      expect(old.bpm, isNull);
    });

    test('가운데에 코드를 끼워 넣거나 빼도 남은 코드의 길이는 그대로', () {
      final line = EditLine(chords: ['C', 'G', 'Am'], beats: [2, 2, 4]);
      line.setChordsText('C Em G Am');
      expect(line.beats, [2, null, 2, 4]);
      line.setChordsText('C Am');
      expect(line.beats, [2, 4]);
      // 이름만 고치면 같은 자리의 길이를 유지해요.
      line.setChordsText('C Am7');
      expect(line.beats, [2, 4]);
    });

    test('가사 위 자리 순서가 달라도 악보에 적히는 순서로 길이를 낸다', () {
      // 코드 목록은 G, C 순서지만 가사 위에서는 C가 앞
      final line = EditLine(
        lyric: '가나다라',
        chords: ['G', 'C'],
        positions: [2, 0],
        beats: [4, 2],
      );
      expect(line.toSheet(), '[C]가나[G]다라');
      expect(line.sheetBeats(), [2, 4]);
    });

    test('이상한 길이 값은 버린다', () {
      final song = Song.fromJson(const {
        'id': 'a',
        'sheet': '[G]가 [C]나 [D]다',
        'beats': [2, 0, 'x'],
        'bpm': 9999,
      });
      expect(song.beats, [2, null, null]);
      expect(song.bpm, isNull);
    });
  });
}
