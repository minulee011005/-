"""학습한 모델을 앱이 읽을 수 있는 Dart 파일로 내보내요.

    python export.py runs/<이름>/best.pt

만드는 파일:
    ../lib/practice/model/note_model_weights.dart   가중치 (8비트로 줄여서 저장)
    ../test/fixtures/note_model_fixture.json        Dart 계산이 Python과 같은지 확인하는 값

가중치는 층마다 -127~127 정수로 줄여 base64 글자로 넣어요. 약 9만 개 숫자가 120KB쯤 돼요.
"""

from __future__ import annotations

import base64
import json
import sys
from pathlib import Path

import numpy as np
import torch

from dataset import HOP, OUT_LOW_MIDI, OUT_SIZE
from features import LOW_MIDI, SIZE, WINDOW, note_spectrum
from model import NoteModel

ROOT = Path(__file__).parent
APP = ROOT.parent


def quantize(weight: np.ndarray):
    scale = float(np.abs(weight).max()) / 127 or 1.0
    q = np.clip(np.round(weight / scale), -127, 127).astype(np.int8)
    return q, scale


def forward(layers, x: np.ndarray) -> np.ndarray:
    """Dart 쪽과 같은 계산 (줄인 가중치로)."""
    h = np.sqrt(x.astype(np.float64))
    for i, (q, scale, bias) in enumerate(layers):
        h = h @ (q.astype(np.float64) * scale).T + bias
        if i < len(layers) - 1:
            h = np.maximum(h, 0)
    return 1 / (1 + np.exp(-h))


def synth_chord(midis, sample_rate=44100.0, seconds=0.5):
    """확인용으로 만든 기타 비슷한 소리 (test/practice_test.dart 의 addStrum 과 같은 식)."""
    n = int(sample_rate * seconds)
    t = np.arange(n) / sample_rate
    out = np.zeros(n)
    for s, midi in enumerate(midis):
        hz = 440 * 2 ** ((midi - 69) / 12)
        for h in range(1, 7):
            env = np.exp(-2.2 * t) * (1 - np.exp(-t * 900))
            out += 0.08 / h * env * np.sin(2 * np.pi * hz * h * t + s)
    return out.astype(np.float32)


def main():
    ckpt_path = Path(sys.argv[1])
    ckpt = torch.load(ckpt_path, map_location="cpu")
    config = ckpt["config"]
    context = config.get("context", 1)
    model = NoteModel(config["hidden"], 0.0, context)
    model.load_state_dict(ckpt["model"])
    model.eval()

    layers = []
    for module in model.net:
        if isinstance(module, torch.nn.Linear):
            q, scale = quantize(module.weight.detach().numpy())
            layers.append((q, scale, module.bias.detach().numpy().astype(np.float64)))

    # 8비트로 줄여도 결과가 거의 같은지 확인
    x = torch.rand(256, SIZE * context)
    x = x / x.sum(1, keepdim=True) * context
    with torch.no_grad():
        exact = torch.sigmoid(model(x)).numpy()
    approx = forward(layers, x.numpy())
    print(f"8비트로 줄인 뒤 확률 차이: 최대 {np.abs(exact - approx).max():.4f}")

    lines = [
        "// 이 파일은 ml/export.py 가 만들어요. 손으로 고치지 마세요.",
        f"// 원본: {ckpt_path.as_posix()} (검증 F1 {ckpt['val']['f1']:.3f})",
        "// 학습 데이터: GuitarSet (Q. Xi, R. Bittner, J. Pauwels, X. Ye, J. P. Bello, ISMIR 2018),",
        "//   https://zenodo.org/records/3371780, CC BY 4.0",
        "// ignore_for_file: lines_longer_than_80_chars",
        "",
        "/// 소리 조각 하나의 칸 수 (NoteSpectrum.size 와 같아야 해요).",
        f"const noteModelInputSize = {SIZE};",
        "",
        "/// 모델에 한 번에 넣는 조각 수. 2면 [바로 앞 조각, 지금 조각]을 이어 붙여 넣어요.",
        f"const noteModelContext = {context};",
        "",
        "/// 앞 조각과 지금 조각 사이의 간격(초). 학습 데이터를 자른 간격이에요.",
        f"const noteModelContextGap = {HOP / 44100:.4f};",
        "",
        "/// 입력 첫 칸의 MIDI 음 번호.",
        f"const noteModelInputLowMidi = {LOW_MIDI};",
        "",
        "/// 출력 첫 칸의 MIDI 음 번호와 칸 수.",
        f"const noteModelOutputLowMidi = {OUT_LOW_MIDI};",
        f"const noteModelOutputSize = {OUT_SIZE};",
        "",
        "/// 층마다: (출력 수, 입력 수, 정수 하나의 크기, 가중치(base64, int8), 더하는 값)",
        "const noteModelLayers = <(int, int, double, String, List<double>)>[",
    ]
    for q, scale, bias in layers:
        encoded = base64.b64encode(q.tobytes()).decode()
        biases = ", ".join(f"{b:.6g}" for b in bias)
        lines.append(f"  ({q.shape[0]}, {q.shape[1]}, {scale!r}, '{encoded}', [{biases}]),")
    lines += ["];", ""]
    out = APP / "lib" / "practice" / "model" / "note_model_weights.dart"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(lines))
    print(f"저장: {out} ({out.stat().st_size / 1024:.0f}KB)")

    # Dart 테스트용 확인 값: 같은 소리 → 같은 음별 세기 → 같은 확률이 나와야 해요.
    cases = []
    for name, midis in {
        "C": [48, 52, 55, 60, 64],
        "G": [43, 47, 50, 55, 59, 67],
        "Am": [45, 52, 57, 60, 64],
        "E": [40, 47, 52, 56, 59, 64],
    }.items():
        audio = synth_chord(midis)
        frame = audio[-WINDOW:][None, :]
        notes, strength, valid = note_spectrum(frame, 44100.0)
        assert valid[0]
        # 앞 조각이 없을 때는 지금 조각을 한 번 더 넣어요.
        probs = forward(layers, np.concatenate([notes] * context, axis=1))[0]
        # 앞 조각이 있을 때: 한 간격(HOP) 앞에서 끝나는 조각
        before, _, _ = note_spectrum(audio[-WINDOW - HOP : -HOP][None, :], 44100.0)
        with_before = forward(layers, np.concatenate([before, notes][-context:], axis=1))[0]
        cases.append(
            {
                "name": name,
                "midis": midis,
                "notes": [round(float(v), 6) for v in notes[0]],
                "strength": round(float(strength[0]), 6),
                "probs": [round(float(v), 5) for v in probs],
                "previousNotes": [round(float(v), 6) for v in before[0]],
                "probsWithPrevious": [round(float(v), 5) for v in with_before],
            }
        )
    fixture = APP / "test" / "fixtures" / "note_model_fixture.json"
    fixture.parent.mkdir(parents=True, exist_ok=True)
    fixture.write_text(json.dumps({"sampleRate": 44100, "seconds": 0.5, "cases": cases}))
    print(f"저장: {fixture}")


if __name__ == "__main__":
    main()
