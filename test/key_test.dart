import 'package:flutter_test/flutter_test.dart';
import 'package:korean_chord_app/chord/key_detector.dart';
import 'package:korean_chord_app/data/sample_songs.dart';

void main() {
  test('간단한 진행', () {
    expect(KeyDetector.detect('[G] [Em] [C] [D] [G]'), 'G');
    expect(KeyDetector.detect('[C] [Am] [F] [G7] [C]'), 'C');
    expect(KeyDetector.detect('[Am] [Dm] [E7] [Am]'), 'Am');
  });

  test('앱에 있는 곡들의 키를 맞힌다', () {
    for (final s in sampleSongs) {
      expect(KeyDetector.detect(s.sheet), s.originalKey, reason: s.title);
    }
  });
}
