"""스트로크(친 순간과 방향) 모델의 학습 자료를 만들어요.

GuitarSet 반주 녹음은 줄마다 음이 시작한 시각이 적혀 있어요. 그래서
- 친 순간: 0.05초 안에 이어진 음들을 한 번 친 것으로 묶고, 가장 이른 시각
- 방향: 세 줄 넘게 쳤을 때, 굵은 줄이 먼저 울렸으면 다운, 가는 줄이 먼저면 업
을 알 수 있어요.

    python strum_data.py            # → data/strum.npz
    python strum_data.py --fine     # → data/strum_fine.npz (띠 13개)
    python strum_data.py --fine --half   # → data/strum_fine_half.npz (0.0025초마다)

들려주는 것 (앱에서 Dart로 똑같이 계산할 수 있게 단순하게 골랐어요):
소리를 낮은 쪽부터 일곱 띠로 나누고, 0.005초마다 띠별 세기(로그)를 재요.
"""

from __future__ import annotations

import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from scipy.signal import lfilter

from dataset import DATA, load_audio, read_notes

HOP_SECONDS = 0.005
# 띠를 나누는 경계(Hz). 맨 위 띠는 4800Hz보다 높은 소리 전부.
EDGES = (150.0, 300.0, 600.0, 1200.0, 2400.0, 4800.0)
BANDS = len(EDGES) + 1
STRUM_GAP = 0.05
# 방향을 매기려면: 줄이 이만큼은 되고, 첫 줄과 끝 줄의 시각이 이만큼은 벌어져야 해요.
DIRECTION_MIN_STRINGS = 3
DIRECTION_MIN_SPREAD = 0.004
DIRECTION_MIN_ORDER = 0.6
STYLES = {"BN": "보사노바", "Funk": "펑크", "Jazz": "재즈", "Rock": "록", "SS": "싱어송라이터"}


def hop_of(sample_rate: float, seconds: float = HOP_SECONDS) -> int:
    return max(16, int(sample_rate * seconds + 0.5))


def lowpass(x: np.ndarray, sample_rate: float, cutoff: float) -> np.ndarray:
    """한 줄짜리 거름망을 두 번 겹친 것 (Dart에서 같은 식으로 계산해요)."""
    a = 1 - np.exp(-2 * np.pi * cutoff / sample_rate)
    once = lfilter([a], [1, -(1 - a)], x)
    return lfilter([a], [1, -(1 - a)], once)


def band_energy(audio: np.ndarray, sample_rate: float, edges=EDGES, seconds: float = HOP_SECONDS) -> np.ndarray:
    """→ [구간 수, 띠 수] 띠별 세기(제곱 평균)의 자연로그."""
    hop = hop_of(sample_rate, seconds)
    x = audio.astype(np.float64)
    lows = [lowpass(x, sample_rate, edge) for edge in edges]
    bands = [lows[0]] + [lows[i] - lows[i - 1] for i in range(1, len(lows))] + [x - lows[-1]]
    count = len(x) // hop
    out = np.empty((count, len(bands)), dtype=np.float32)
    for b, band in enumerate(bands):
        squared = band[: count * hop] ** 2
        out[:, b] = np.log(squared.reshape(count, hop).mean(axis=1) + 1e-12)
    return out


def strums(notes):
    """→ [(친 순간, 줄 수, 방향)] 방향: 1 다운, -1 업, 0 모름."""
    groups: list[list[tuple[float, int]]] = []
    for string, start, _, _ in sorted(notes, key=lambda n: n[1]):
        if groups and start - groups[-1][-1][0] <= STRUM_GAP:
            groups[-1].append((start, string))
        else:
            groups.append([(start, string)])
    out = []
    for group in groups:
        times = np.array([t for t, _ in group])
        strings = np.array([s for _, s in group], dtype=float)
        count = len(set(strings.tolist()))
        direction = 0
        if count >= DIRECTION_MIN_STRINGS and times.max() - times.min() >= DIRECTION_MIN_SPREAD:
            if strings.std() > 0 and times.std() > 0:
                order = float(np.corrcoef(strings, times)[0, 1])
                # 줄 번호 0이 가장 굵은 줄이에요. 굵은 줄이 먼저면(같이 커지면) 다운.
                if order >= DIRECTION_MIN_ORDER:
                    direction = 1
                elif order <= -DIRECTION_MIN_ORDER:
                    direction = -1
        out.append((float(times.min()), count, direction))
    return out


# 띠를 더 잘게 나눈 것 (반 옥타브마다): 방향을 알아듣는 데 도움이 되는지 보려고.
FINE_EDGES = tuple(110.0 * 2 ** (k / 2) for k in range(12))


def one(job):
    jams, fine, seconds = job
    wav = DATA / "audio" / f"{jams.stem}_mic.wav"
    if not wav.exists():
        return None
    sample_rate, audio = load_audio(wav)
    energy = band_energy(audio, sample_rate, FINE_EDGES if fine else EDGES, seconds)
    hits = strums(read_notes(jams))
    player = int(jams.stem.split("_")[0])
    style = jams.stem.split("_")[1].split("-")[0].rstrip("0123456789")
    return jams.stem, player, style, hop_of(sample_rate, seconds) / sample_rate, energy, hits


def main():
    fine = "--fine" in sys.argv
    half = "--half" in sys.argv
    seconds = HOP_SECONDS / 2 if half else HOP_SECONDS
    out = DATA / f"strum{'_fine' if fine else ''}{'_half' if half else ''}.npz"
    files = sorted((DATA / "annotation").glob("*_comp.jams"))
    with ProcessPoolExecutor() as pool:
        rows = [r for r in pool.map(one, [(f, fine, seconds) for f in files]) if r is not None]
    names, players, styles, hops, energies, onsets = [], [], [], [], [], []
    for name, player, style, hop, energy, hits in rows:
        names.append(name)
        players.append(player)
        styles.append(style)
        hops.append(hop)
        energies.append(energy)
        onsets.append(np.array(hits, dtype=np.float64).reshape(-1, 3))
    lengths = np.array([len(e) for e in energies])
    counts = np.array([len(o) for o in onsets])
    np.savez(
        out,
        names=np.array(names),
        players=np.array(players),
        styles=np.array(styles),
        hops=np.array(hops),
        lengths=lengths,
        energy=np.concatenate(energies),
        counts=counts,
        onsets=np.concatenate(onsets),
    )
    all_onsets = np.concatenate(onsets)
    print(f"녹음 {len(rows)}개, 구간 {lengths.sum()}개, 친 순간 {len(all_onsets)}개")
    print(f"  세 줄 넘게: {(all_onsets[:, 1] >= 3).sum()}개, 다운 {(all_onsets[:, 2] == 1).sum()}개, 업 {(all_onsets[:, 2] == -1).sum()}개")
    for style in sorted(set(styles)):
        chosen = np.concatenate([o for o, s in zip(onsets, styles) if s == style])
        print(
            f"  {STYLES.get(style, style)}: 친 순간 {len(chosen)}, "
            f"다운 {(chosen[:, 2] == 1).sum()}, 업 {(chosen[:, 2] == -1).sum()}, "
            f"방향 모름(세 줄 넘게) {((chosen[:, 1] >= 3) & (chosen[:, 2] == 0)).sum()}"
        )


if __name__ == "__main__":
    main()
