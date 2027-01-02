"""GuitarSet(공개 기타 녹음 데이터)에서 학습용 입력과 정답을 만들어요.

입력: 0.37초짜리 소리 조각의 음별 세기 (features.note_spectrum)
정답: 그 순간 실제로 울리고 있던 음들 (줄마다 따로 적힌 주석에서 가져와요)

데이터: https://zenodo.org/records/3371780 (CC BY 4.0)
    data/audio/*_mic.wav      마이크로 녹음한 통기타 소리
    data/annotation/*.jams    줄마다 어떤 음을 언제 쳤는지

    python dataset.py             → data/features.npz 를 만들어요
    python dataset.py --augment   → data/features_aug.npz (같은 녹음을 여러 조건으로 바꾼 것까지)
    python dataset.py --songs     → data/features_aug_songs.npz (바꾼 소리의 절반에 다른 노래도 섞어요.
                                    data/gtzan 의 음원이 있어야 해요)

--augment: 녹음마다 원본에 더해 바꾼 소리 4개를 만들어요. 실제로 쓰일 조건을 흉내 내요.
    - 음높이 옮기기: 카포를 끼우거나 반음 내린 기타 (GuitarSet에는 카포 녹음이 없어요)
    - 음색 바꾸기: 휴대폰 마이크처럼 낮은 소리가 약하거나, 기타마다 다른 울림
    - 잡음, 방 울림
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from fractions import Fraction

from scipy import signal
from scipy.io import wavfile

from features import WINDOW, note_spectrum

ROOT = Path(__file__).parent
DATA = ROOT / "data"

# 모델이 맞히는 음의 범위: 기타 6번 줄 개방(E2=40)부터 C6(84)까지.
OUT_LOW_MIDI = 40
OUT_HIGH_MIDI = 84
OUT_SIZE = OUT_HIGH_MIDI - OUT_LOW_MIDI + 1

HOP = 4096  # 조각을 0.09초씩 옮겨 가며 잘라요
LABEL_HALF = 0.09  # 조각 한가운데 ±0.09초 안에서
LABEL_MIN_OVERLAP = 0.05  # 0.05초 넘게 울린 음만 "울리는 중"으로 봐요


def read_notes(jams_path: Path):
    """주석 파일에서 줄마다의 음을 읽어요. → [(줄 0~5, 시작(초), 끝(초), MIDI 음 번호)]"""
    doc = json.loads(jams_path.read_text())
    notes = []
    string = 0
    for ann in doc["annotations"]:
        if ann["namespace"] != "note_midi":
            continue
        source = ann.get("annotation_metadata", {}).get("data_source")
        s = int(source) if source not in (None, "") else string
        string += 1
        data = ann["data"]
        if isinstance(data, dict):  # 옛 형식: 항목별로 묶여 있음
            rows = zip(data["time"], data["duration"], data["value"])
        else:
            rows = ((d["time"], d["duration"], d["value"]) for d in data)
        for time, duration, value in rows:
            notes.append((s, float(time), float(time) + float(duration), float(value)))
    return notes


def load_audio(wav_path: Path):
    sample_rate, audio = wavfile.read(wav_path)
    if audio.ndim > 1:
        audio = audio.mean(axis=1)
    if audio.dtype.kind == "i":
        audio = audio / np.iinfo(audio.dtype).max
    return sample_rate, audio.astype(np.float32)


# 바꾼 소리를 만들 때 고르는 음높이 이동(반음). 카포 1~7프렛과 반음·온음 내린 튜닝.
SHIFTS = (-2, -1, 1, 2, 3, 4, 5, 6, 7)
VARIANTS = 4  # 녹음마다 만드는 바꾼 소리의 수 (첫 번째는 음높이를 그대로 둬요)


def shift_pitch(audio: np.ndarray, semitones: int):
    """소리를 빨리(느리게) 감아서 음높이를 옮겨요. → (소리, 시간이 몇 배가 됐는지)"""
    if semitones == 0:
        return audio, 1.0
    ratio = Fraction(2 ** (-semitones / 12)).limit_denominator(250)
    out = signal.resample_poly(audio, ratio.numerator, ratio.denominator)
    return out.astype(np.float32), float(ratio)


SONG_POOL = 70  # GTZAN 장르마다 0~69번 곡만 학습용으로 섞어요 (70번부터는 stress.py 가 시험에만 써요)


def song_pool():
    """같이 틀어 놓은 노래로 쓸 음원들 (data/gtzan, 없으면 빈 목록)."""
    out = []
    for path in sorted((DATA / "gtzan" / "genres").rglob("*.wav")):
        number = path.stem.rsplit(".", 1)[-1]
        if number.isdigit() and int(number) < SONG_POOL:
            out.append(path)
    return out


def mix_song(audio: np.ndarray, sample_rate: float, rng: np.random.Generator, songs: list):
    """다른 노래를 신호보다 3~20dB 작게 섞어요 (원곡이나 TV를 틀어 놓고 칠 때)."""
    for _ in range(10):
        try:
            other_rate, other = load_audio(songs[int(rng.integers(len(songs)))])
            break
        except Exception:  # 깨진 파일이 몇 개 있어요
            other = None
    if other is None or len(other) == 0:
        return audio
    if other_rate != sample_rate:
        ratio = Fraction(int(sample_rate), int(other_rate)).limit_denominator(1000)
        other = signal.resample_poly(other, ratio.numerator, ratio.denominator)
    # 작은 스피커에서 나온 소리처럼 낮은 쪽을 깎아요.
    b, a = signal.butter(2, rng.uniform(120, 400), "highpass", fs=sample_rate)
    other = signal.lfilter(b, a, other)
    start = int(rng.integers(len(other)))
    other = np.tile(np.roll(other, -start), int(np.ceil(len(audio) / len(other))))[: len(audio)]
    level = np.sqrt((audio**2).mean()) or 1.0
    other_level = np.sqrt((other**2).mean()) or 1.0
    return audio + other * level * 10 ** (-rng.uniform(3, 20) / 20) / other_level


def change_sound(audio: np.ndarray, sample_rate: float, rng: np.random.Generator, songs: list | None = None):
    """음색·잡음·울림을 무작위로 바꿔요. songs 를 주면 절반은 다른 노래도 섞어요."""
    out = audio.astype(np.float64)
    # 낮은 소리가 약한 마이크 (휴대폰): 80~300Hz 아래를 깎아요.
    if rng.random() < 0.7:
        b, a = signal.butter(1, rng.uniform(80, 300), "highpass", fs=sample_rate)
        out = signal.lfilter(b, a, out)
    # 기타 통·마이크마다 다른 울림: 어느 한 대역을 키우거나 줄여요.
    for _ in range(int(rng.integers(0, 3))):
        b, a = signal.iirpeak(rng.uniform(100, 1800), rng.uniform(0.7, 3), fs=sample_rate)
        out = out + rng.uniform(-0.6, 1.5) * signal.lfilter(b, a, out)
    # 방 울림: 잦아드는 잡음을 겹쳐서 흉내 내요.
    if rng.random() < 0.4:
        seconds = rng.uniform(0.15, 0.6)
        t = np.arange(int(seconds * sample_rate)) / sample_rate
        tail = rng.standard_normal(len(t)) * np.exp(-6.9 * t / seconds)
        tail *= rng.uniform(0.1, 0.5) / np.sqrt((tail**2).sum())
        tail[0] = 1
        out = signal.fftconvolve(out, tail)[: len(out)]
    # 잡음: 낮은 쪽이 더 큰 잡음(방 안 소음)을 신호보다 15~40dB 작게.
    level = np.sqrt((out**2).mean()) or 1.0
    noise = rng.standard_normal(len(out))
    if rng.random() < 0.5:
        b, a = signal.butter(1, rng.uniform(200, 2000), "lowpass", fs=sample_rate)
        noise = signal.lfilter(b, a, noise)
    noise *= level * 10 ** (-rng.uniform(15, 40) / 20) / (np.sqrt((noise**2).mean()) or 1.0)
    out = out + noise
    if songs and rng.random() < 0.5:
        out = mix_song(out, sample_rate, rng, songs)
    peak = np.abs(out).max() or 1.0
    return (out / peak * rng.uniform(0.2, 0.9)).astype(np.float32)


def frames_and_labels(
    wav_path: Path,
    jams_path: Path,
    semitones: int = 0,
    rng: np.random.Generator | None = None,
    songs: list | None = None,
):
    """rng 를 주면 음색·잡음·울림을 바꾼 소리로 만들어요."""
    sample_rate, audio = load_audio(wav_path)
    audio, stretch = shift_pitch(audio, semitones)
    if rng is not None:
        audio = change_sound(audio, sample_rate, rng, songs)
    ends = np.arange(WINDOW, len(audio) + 1, HOP)
    if len(ends) == 0:
        return None
    frames = np.stack([audio[e - WINDOW : e] for e in ends])
    notes, strength, valid = note_spectrum(frames, sample_rate)

    centers = (ends - WINDOW / 2) / sample_rate
    labels = np.zeros((len(ends), OUT_SIZE), dtype=np.float32)
    strings = np.full((len(ends), 6), -1, dtype=np.int16)  # 줄마다 울리는 음 (없으면 -1)
    for s, start, end, value in read_notes(jams_path):
        start, end = start * stretch, end * stretch
        midi = int(round(value)) + semitones
        overlap = np.minimum(end, centers + LABEL_HALF) - np.maximum(
            start, centers - LABEL_HALF
        )
        active = overlap >= LABEL_MIN_OVERLAP
        strings[active, s] = midi
        if OUT_LOW_MIDI <= midi <= OUT_HIGH_MIDI:
            labels[active, midi - OUT_LOW_MIDI] = 1
    return notes[valid], labels[valid], strings[valid], strength[valid]


def build(limit: int | None = None, augment: bool = False, songs: bool = False):
    wavs = sorted((DATA / "audio").rglob("*_mic.wav"))
    if limit:
        wavs = wavs[:limit]
    if not wavs:
        sys.exit("data/audio 에 *_mic.wav 파일이 없어요. README 의 내려받기부터 해 주세요.")
    xs, ys, ss, players, files, kinds, variants, shifts = [], [], [], [], [], [], [], []
    rng = np.random.default_rng(0)
    pool = song_pool() if songs else None
    if songs and not pool:
        sys.exit("data/gtzan/genres 에 음원이 없어요 (--songs 를 빼고 돌려 주세요).")
    for i, wav in enumerate(wavs):
        stem = wav.name[: -len("_mic.wav")]
        jams = next((DATA / "annotation").rglob(f"{stem}.jams"), None)
        if jams is None:
            print("주석 없음, 건너뜀:", wav.name)
            continue
        # 0번은 원본. 1번은 음높이는 그대로 두고 음색만, 나머지는 음높이도 옮겨요.
        plan = [(0, 0)]
        if augment:
            plan += [(1, 0)] + [(v, int(rng.choice(SHIFTS))) for v in range(2, VARIANTS + 1)]
        for variant, semitones in plan:
            made = frames_and_labels(wav, jams, semitones, rng if variant else None, pool)
            if made is None:
                continue
            x, y, s, _ = made
            xs.append(x)
            ys.append(y)
            ss.append(s)
            players.append(np.full(len(x), int(stem[:2]), dtype=np.int8))
            files.append(np.full(len(x), i, dtype=np.int16))
            kinds.append(np.full(len(x), stem.endswith("_comp"), dtype=bool))
            variants.append(np.full(len(x), variant, dtype=np.int8))
            shifts.append(np.full(len(x), semitones, dtype=np.int8))
        if (i + 1) % 30 == 0 or i + 1 == len(wavs):
            print(f"{i + 1}/{len(wavs)} 파일", flush=True)
    name = ("features_aug_songs" if songs else "features_aug") if augment else "features"
    out = DATA / (f"{name}.npz" if not limit else f"{name}_{limit}.npz")
    np.savez_compressed(
        out,
        x=np.concatenate(xs),
        y=np.concatenate(ys),
        strings=np.concatenate(ss),
        player=np.concatenate(players),
        file_index=np.concatenate(files),
        comp=np.concatenate(kinds),
        variant=np.concatenate(variants),  # 0 = 원본, 1~ = 바꾼 소리
        shift=np.concatenate(shifts),  # 음높이를 옮긴 반음 수
    )
    total = sum(len(x) for x in xs)
    print(f"저장: {out} (조각 {total}개, 조각당 평균 {np.concatenate(ys).sum(1).mean():.2f}개 음)")
    return out


if __name__ == "__main__":
    numbers = [int(a) for a in sys.argv[1:] if a.isdigit()]
    build(
        numbers[0] if numbers else None,
        augment="--augment" in sys.argv or "--songs" in sys.argv,
        songs="--songs" in sys.argv,
    )
