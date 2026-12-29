import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../dsp/note_spectrum.dart';
import 'note_model_weights.dart';

/// 지금 울리는 음들을 맞히는 학습 모델.
///
/// 입력: 음별 세기 ([NoteSpectrum.notes])
/// 출력: 기타 음(E2~C6) 각각이 지금 울리고 있을 확률
///
/// 모델은 ml/ 폴더의 Python 코드로 학습하고(ml/train.py), 가중치는
/// ml/export.py 가 note_model_weights.dart 로 내보내요. 여기서는 그 숫자로
/// 곱하고 더하는 계산만 해요. 외부 패키지 없이 웹과 휴대폰에서 똑같이 돌아요.
class NoteModel {
  NoteModel._(this._layers);

  /// 출력 첫 칸의 MIDI 음 번호 (E2 = 6번 줄 개방).
  static const lowMidi = noteModelOutputLowMidi;

  /// 출력 칸 수.
  static const size = noteModelOutputSize;

  static NoteModel? _instance;

  /// 앱에 들어 있는 모델. 처음 부를 때 한 번만 가중치를 풀어요.
  static NoteModel get instance => _instance ??= NoteModel._([
    for (final (rows, cols, scale, encoded, bias) in noteModelLayers)
      _Layer(rows, cols, scale, encoded, bias),
  ]);

  final List<_Layer> _layers;

  /// [notes]를 들었을 때 음마다 울리고 있을 확률 (0~1).
  /// `결과[i]`는 MIDI 음 번호 `lowMidi + i`.
  Float64List predict(Float64List notes) {
    assert(notes.length == noteModelInputSize);
    var h = Float64List(notes.length);
    for (var i = 0; i < notes.length; i++) {
      h[i] = math.sqrt(notes[i]);
    }
    for (var l = 0; l < _layers.length; l++) {
      final layer = _layers[l];
      final out = Float64List(layer.rows);
      final last = l == _layers.length - 1;
      for (var r = 0; r < layer.rows; r++) {
        var sum = 0.0;
        final offset = r * layer.cols;
        for (var c = 0; c < layer.cols; c++) {
          sum += layer.weights[offset + c] * h[c];
        }
        sum = sum * layer.scale + layer.bias[r];
        out[r] = last ? 1 / (1 + math.exp(-sum)) : (sum > 0 ? sum : 0); // ReLU
      }
      h = out;
    }
    return h;
  }

  /// [spectrum]에서 MIDI 음 [midi]가 울리고 있을 확률을 꺼내기 쉽게 감싼 것.
  static double at(Float64List probs, int midi) =>
      midi < lowMidi || midi >= lowMidi + size ? 0 : probs[midi - lowMidi];
}

class _Layer {
  _Layer(this.rows, this.cols, this.scale, String encoded, this.bias)
    : weights = Int8List.sublistView(base64Decode(encoded));

  final int rows, cols;

  /// 정수 가중치 하나가 뜻하는 실제 크기.
  final double scale;
  final Int8List weights;
  final List<double> bias;
}
