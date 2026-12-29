"""GuitarSet(공개 기타 녹음 데이터)에서 학습용 입력과 정답을 만들어요.

입력: 0.37초짜리 소리 조각의 음별 세기 (features.note_spectrum)
정답: 그 순간 실제로 울리고 있던 음들 (줄마다 따로 적힌 주석에서 가져와요)

데이터: https://zenodo.org/records/3371780 (CC BY 4.0)
    data/audio/*_mic.wav      마이크로 녹음한 통기타 소리
    data/annotation/*.jams    줄마다 어떤 음을 언제 쳤는지

    python dataset.py         → data/features.npz 를 만들어요
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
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


def frames_and_labels(wav_path: Path, jams_path: Path):
    sample_rate, audio = load_audio(wav_path)
    ends = np.arange(WINDOW, len(audio) + 1, HOP)
    if len(ends) == 0:
        return None
    frames = np.stack([audio[e - WINDOW : e] for e in ends])
    notes, strength, valid = note_spectrum(frames, sample_rate)

    centers = (ends - WINDOW / 2) / sample_rate
    labels = np.zeros((len(ends), OUT_SIZE), dtype=np.float32)
    strings = np.full((len(ends), 6), -1, dtype=np.int16)  # 줄마다 울리는 음 (없으면 -1)
    for s, start, end, value in read_notes(jams_path):
        midi = int(round(value))
        overlap = np.minimum(end, centers + LABEL_HALF) - np.maximum(
            start, centers - LABEL_HALF
        )
        active = overlap >= LABEL_MIN_OVERLAP
        strings[active, s] = midi
        if OUT_LOW_MIDI <= midi <= OUT_HIGH_MIDI:
            labels[active, midi - OUT_LOW_MIDI] = 1
    return notes[valid], labels[valid], strings[valid], strength[valid]


def build(limit: int | None = None):
    wavs = sorted((DATA / "audio").rglob("*_mic.wav"))
    if limit:
        wavs = wavs[:limit]
    if not wavs:
        sys.exit("data/audio 에 *_mic.wav 파일이 없어요. README 의 내려받기부터 해 주세요.")
    xs, ys, ss, players, files, kinds = [], [], [], [], [], []
    for i, wav in enumerate(wavs):
        stem = wav.name[: -len("_mic.wav")]
        jams = next((DATA / "annotation").rglob(f"{stem}.jams"), None)
        if jams is None:
            print("주석 없음, 건너뜀:", wav.name)
            continue
        made = frames_and_labels(wav, jams)
        if made is None:
            continue
        x, y, s, _ = made
        xs.append(x)
        ys.append(y)
        ss.append(s)
        players.append(np.full(len(x), int(stem[:2]), dtype=np.int8))
        files.append(np.full(len(x), i, dtype=np.int16))
        kinds.append(np.full(len(x), stem.endswith("_comp"), dtype=bool))
        if (i + 1) % 30 == 0 or i + 1 == len(wavs):
            print(f"{i + 1}/{len(wavs)} 파일", flush=True)
    out = DATA / ("features.npz" if not limit else f"features_{limit}.npz")
    np.savez_compressed(
        out,
        x=np.concatenate(xs),
        y=np.concatenate(ys),
        strings=np.concatenate(ss),
        player=np.concatenate(players),
        file_index=np.concatenate(files),
        comp=np.concatenate(kinds),
    )
    total = sum(len(x) for x in xs)
    print(f"저장: {out} (조각 {total}개, 조각당 평균 {np.concatenate(ys).sum(1).mean():.2f}개 음)")
    return out


if __name__ == "__main__":
    build(int(sys.argv[1]) if len(sys.argv) > 1 else None)
