import 'dart:typed_data';

import '../practice/dsp/note_spectrum.dart';
import '../practice/model/note_model.dart';

/// 기타만 녹음한 소리일 때: 학습한 음 인식 모델이 들은 음을
/// [NoteSpectrum.notes]와 같은 순서(MIDI 39부터)로 돌려줘요.
///
/// 모델은 기타 소리로만 학습해서, 노래·드럼이 섞인 음원에는 쓰지 않아요.
Float64List guitarNoteLevels(NoteSpectrum spectrum) {
  final probs = NoteModel.instance.predict(spectrum.notes);
  final notes = Float64List(spectrum.notes.length);
  for (var i = 0; i < probs.length; i++) {
    notes[NoteModel.lowMidi + i - NoteSpectrum.lowMidi] = probs[i];
  }
  return notes;
}
