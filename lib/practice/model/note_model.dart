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
  ///
  /// [previous]: 바로 앞 조각(약 [noteModelContextGap]초 전)의 음별 세기.
  /// 소리가 어떻게 변하는지도 같이 보면 더 잘 맞혀요. 없으면 지금 조각을 한 번 더 넣어요
  /// (학습할 때도 녹음의 첫 조각은 그렇게 했어요).
  Float64List predict(Float64List notes, {Float64List? previous}) {
    assert(notes.length == noteModelInputSize);
    assert(previous == null || previous.length == noteModelInputSize);
    final n = notes.length;
    var h = Float64List(n * noteModelContext);
    for (var k = 0; k < noteModelContext; k++) {
      // 마지막 묶음이 지금 조각, 그 앞은 앞 조각.
      final source = k == noteModelContext - 1 ? notes : (previous ?? notes);
      for (var i = 0; i < n; i++) {
        h[k * n + i] = math.sqrt(source[i]);
      }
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

/// 소리 조각을 차례로 받아서, 바로 앞 조각과 함께 모델에 넣어 줘요.
///
/// 모델은 [noteModelContextGap]초 간격으로 자른 조각으로 학습했어요. 앱은 조각을 더
/// 촘촘히 볼 때도 있어서 (한 줄씩 확인), 그 간격에 가장 가까운 지난 조각을 골라 줘요.
class NoteListener {
  NoteListener([this._predict]);

  /// 모델 대신 쓸 계산 (테스트용). 없으면 [NoteModel.instance].
  final Float64List Function(Float64List notes)? _predict;

  final _recent = <(double, Float64List)>[];

  /// 지난 조각을 잊어요 (연습을 새로 시작할 때).
  void reset() => _recent.clear();

  /// [time]초에 끝난 조각 [notes]를 듣고, 음마다 울리고 있을 확률을 돌려줘요.
  Float64List hear(Float64List notes, double time) {
    const gap = noteModelContextGap;
    // 너무 오래된 조각은 버려요.
    _recent.removeWhere((e) => time - e.$1 > gap * 3 || e.$1 > time);
    Float64List? previous;
    var best = double.infinity;
    for (final (at, old) in _recent) {
      final age = time - at;
      if (age < gap * 0.5) continue; // 너무 가까운 조각은 지금 조각과 거의 같아요.
      final off = (age - gap).abs();
      if (off < best) {
        best = off;
        previous = old;
      }
    }
    _recent.add((time, notes));
    final predict = _predict;
    return predict != null
        ? predict(notes)
        : NoteModel.instance.predict(notes, previous: previous);
  }
}
