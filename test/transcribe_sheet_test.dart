import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/chord/sheet_editing.dart';
import 'package:korean_chord_app/transcribe/audio_file.dart';
import 'package:korean_chord_app/transcribe/transcribe_sheet.dart';
import 'package:material_ui/material_ui.dart';

import 'practice_test.dart' show sampleRate;
import 'song_analyzer_test.dart' show playBars;

void main() {
  /// 버튼을 누르면 코드 뽑기 창을 띄우고, 돌려받은 줄들을 [got]에 담는 화면.
  Future<void> open(
    WidgetTester tester, {
    required Future<PickedAudio?> Function() pick,
    required void Function(List<EditLine>? lines) got,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  got(await showTranscribeSheet(context, pick: pick)),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  testWidgets('음원을 고르면 코드를 찾아 보여 주고, 넣기를 누르면 줄로 돌려준다', (tester) async {
    const bars = ['C', 'G', 'Am', 'F', 'C', 'G', 'Am', 'F'];
    final audio = PickedAudio(playBars(bars, bpm: 100), sampleRate, '연습곡.mp3');
    List<EditLine>? lines;
    await open(tester, pick: () async => audio, got: (l) => lines = l);

    expect(find.text('음원에서 코드 뽑기'), findsOneWidget);
    expect(find.text('악보에 넣기'), findsNothing);

    await tester.tap(find.text('음원 파일 고르기'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('빠르기 약 100 BPM'), findsOneWidget);
    expect(find.textContaining('코드 8칸'), findsOneWidget);

    await tester.tap(find.text('악보에 넣기'));
    await tester.pumpAndSettle();
    expect(lines, isNotNull);
    expect(EditLine.join(lines!), '[C] [G] [Am] [F]\n[C] [G] [Am] [F]\n');
  });

  testWidgets('파일을 고르지 않으면 그대로 있고, 못 읽는 파일이면 알려 준다', (tester) async {
    var fail = false;
    await open(
      tester,
      pick: () async => fail ? throw const AudioFileException() : null,
      got: (_) {},
    );
    await tester.tap(find.text('음원 파일 고르기'));
    await tester.pumpAndSettle();
    expect(find.text('음원 파일 고르기'), findsOneWidget);
    expect(find.textContaining('읽을 수 없어요'), findsNothing);

    fail = true;
    await tester.tap(find.text('음원 파일 고르기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('읽을 수 없어요'), findsOneWidget);
    expect(find.text('악보에 넣기'), findsNothing);
  });

  testWidgets('조용한 소리는 코드를 찾지 못했다고 알려 준다', (tester) async {
    final audio = PickedAudio(Float32List(44100 * 10), sampleRate, '빈.wav');
    await open(tester, pick: () async => audio, got: (_) {});
    await tester.tap(find.text('음원 파일 고르기'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('코드를 찾지 못했어요'), findsOneWidget);
  });
}
