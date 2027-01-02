"""소리 조각을 음 하나하나의 세기로 바꾸는 계산.

앱의 lib/practice/dsp/note_spectrum.dart 와 **똑같은 계산**이에요.
모델은 여기서 만든 값으로 학습하고 앱에서는 Dart 쪽 값으로 쓰니까,
한쪽을 고치면 다른 쪽도 같이 고치고 다시 학습해야 해요.
(두 쪽이 같은지는 tools/make_fixture.py 가 만든 값으로 Dart 테스트가 확인해요.)
"""

from __future__ import annotations

import numpy as np

WINDOW = 16384
MIN_HZ = 77.0
MAX_HZ = 2000.0
LOW_MIDI = 39
HIGH_MIDI = 95
SIZE = HIGH_MIDI - LOW_MIDI + 1
PEAK_FLOOR = 0.03
MAX_DETUNE = 0.4
SILENCE_RMS = 0.004


def _peaks(frames: np.ndarray, sample_rate: float):
    """→ (조각들, 봉우리 후보의 크기, 그 주파수의 MIDI 음 번호(소수), 봉우리인지, 조각의 최대 크기, 소리 크기)"""
    frames = np.asarray(frames, dtype=np.float64)
    n = frames.shape[1]
    window = 0.5 - 0.5 * np.cos(2 * np.pi * np.arange(n) / (n - 1))
    mag = np.abs(np.fft.rfft(frames * window, axis=1))

    bin_hz = sample_rate / n
    lo = max(2, int(np.floor(MIN_HZ / bin_hz)))
    hi = min(n // 2 - 2, int(np.ceil(MAX_HZ / bin_hz)))

    band = mag[:, lo - 1 : hi + 2]
    peak = band.max(axis=1)
    power = (band**2).sum(axis=1)
    strength = np.sqrt(2 * power / 0.375) / n

    m = mag[:, lo : hi + 1]
    a = mag[:, lo - 1 : hi]
    c = mag[:, lo + 1 : hi + 2]
    is_peak = (m >= peak[:, None] * PEAK_FLOOR) & (m > a) & (m >= c)

    denom = a - 2 * m + c
    with np.errstate(divide="ignore", invalid="ignore"):
        delta = np.where(denom == 0, 0.0, 0.5 * (a - c) / denom)
    hz = (np.arange(lo, hi + 1)[None, :] + delta) * bin_hz
    with np.errstate(divide="ignore", invalid="ignore"):
        midi = 69 + 12 * np.log2(np.maximum(hz, 1e-9) / 440)
    return frames, m, midi, is_peak, peak, strength


def tuning_of(frames: np.ndarray, sample_rate: float) -> float:
    """기타 전체가 표준 조율에서 얼마나 높은지(반음 단위, -0.5~0.5)를 어림해요.

    봉우리마다 "가장 가까운 반음에서 벗어난 정도"를 크기만큼 무게를 줘서 평균 내요
    (벗어난 정도는 ±0.5에서 이어지므로 원 위의 평균으로 구해요).
    줄 하나만 틀어진 것은 못 잡아요. 기타 전체가 같이 높거나 낮은 경우를 위한 거예요.
    """
    _, m, midi, is_peak, _, _ = _peaks(frames, sample_rate)
    w = np.where(is_peak, m, 0.0)
    angle = 2 * np.pi * (midi - np.floor(midi + 0.5))
    vector = (w * np.exp(1j * angle)).sum()
    if np.abs(vector) < 0.3 * w.sum() or w.sum() <= 0:
        return 0.0  # 봉우리들이 제각각이라 믿을 수 없어요
    return float(np.angle(vector) / (2 * np.pi))


# 앱(lib/practice/dsp/note_spectrum.dart 의 Tuning)과 같은 값
TUNING_MIN_FRAMES = 12
TUNING_MAX_FRAMES = 600
TUNING_MIN_AGREEMENT = 0.3
TUNING_MIN_FRAME_AGREEMENT = 0.2


def running_tuning(frames: np.ndarray, sample_rate: float) -> np.ndarray:
    """앱이 하는 대로, 조각을 차례로 들으면서 그때그때 어림한 조율 값 (조각마다 하나)."""
    _, m, midi, is_peak, _, strength = _peaks(frames, sample_rate)
    w = np.where(is_peak, m, 0.0)
    total = w.sum(axis=1)
    vectors = (w * np.exp(2j * np.pi * (midi - np.floor(midi + 0.5)))).sum(axis=1) / np.maximum(total, 1e-12)
    out = np.zeros(len(frames))
    acc, count = 0j, 0.0
    for i in range(len(frames)):
        # 봉우리가 제각각인 조각(방 안 소음)은 세지 않아요.
        if strength[i] >= SILENCE_RMS and total[i] > 0 and abs(vectors[i]) >= TUNING_MIN_FRAME_AGREEMENT:
            acc += vectors[i]
            count += 1
            if count > TUNING_MAX_FRAMES:
                acc, count = acc / 2, count / 2
        if count >= TUNING_MIN_FRAMES and abs(acc) >= TUNING_MIN_AGREEMENT * count:
            out[i] = np.angle(acc) / (2 * np.pi)
    return out


def note_spectrum(frames: np.ndarray, sample_rate: float, tuning=0.0):
    """frames: (개수, WINDOW) 소리 조각들. tuning: [tuning_of] 가 어림한 값 (0이면 표준 조율).

    돌려주는 값: (음별 세기 (개수, SIZE) — 줄마다 합이 1, 소리 크기 (개수,), 쓸 수 있는 조각인지 (개수,))
    """
    frames, m, midi, is_peak, peak, strength = _peaks(frames, sample_rate)
    midi = midi - np.reshape(np.asarray(tuning, dtype=np.float64), (-1, 1))  # 조각마다 달라도 돼요
    nearest = np.floor(midi + 0.5).astype(np.int64)
    keep = (
        is_peak
        & (np.abs(midi - nearest) <= MAX_DETUNE)
        & (nearest >= LOW_MIDI)
        & (nearest <= HIGH_MIDI)
    )

    notes = np.zeros((frames.shape[0], SIZE), dtype=np.float64)
    rows, cols = np.nonzero(keep)
    np.add.at(notes, (rows, nearest[rows, cols] - LOW_MIDI), m[rows, cols])
    total = notes.sum(axis=1)
    valid = (peak > 0) & (strength >= SILENCE_RMS) & (total > 0)
    notes[valid] /= total[valid, None]
    notes[~valid] = 0
    return notes.astype(np.float32), strength.astype(np.float32), valid
