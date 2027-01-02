"""나쁜 조건에서 판정이 얼마나 버티는지 재요 (데이터셋 기준, 실제 휴대폰 녹음이 아니에요).

GuitarSet 의 반주 녹음을 조건마다 일부러 망가뜨린 다음, 그 연주자를 한 번도 못 본 모델
(crossval.py 가 만든 runs/<이름>-test0..5)과 앱의 판정 기준으로 다시 재요.

    python stress.py --name ctx                 → runs/ctx-stress.json, 표를 찍어요
    python stress.py --name ctx --only 조율      → 이름에 "조율"이 들어간 조건만

조건:
    조율이 틀어진 기타 (±10~40 센트)   학습 자료에는 반음 단위로 옮긴 것만 있어요
    낮은 소리가 약한 마이크, 높은 소리가 없는 마이크
    흰 잡음, 같이 틀어 놓은 노래 (GTZAN 음원을 섞어요. 원곡을 틀고 따라 칠 때)
    방 울림, 소리가 찢어짐(클리핑), 작게 들어온 소리

숫자가 떨어지는 조건은 "실제로도 여기서 깨질 수 있다"는 뜻이고,
안 떨어진다고 실제 휴대폰에서 괜찮다는 뜻은 아니에요.
"""

from __future__ import annotations

import argparse
import json
import time
from fractions import Fraction
from pathlib import Path

import numpy as np
import torch
from scipy import signal

from crossval import chord_scores, collect, near_scores, string_scores, unsure_scores
from dataset import (
    DATA,
    HOP,
    LABEL_HALF,
    LABEL_MIN_OVERLAP,
    OUT_HIGH_MIDI,
    OUT_LOW_MIDI,
    OUT_SIZE,
    load_audio,
    read_notes,
)
from evaluate import APP_JUDGE, model_verdict, note_scores, rule_verdict
from features import WINDOW, note_spectrum, running_tuning, tuning_of
from model import NoteModel, with_context

ROOT = Path(__file__).parent


class Table(dict):
    """np.load 가 돌려주는 것처럼 .files 가 있는 dict (crossval.collect 가 그렇게 써요)."""

    @property
    def files(self):
        return list(self.keys())


# ---- 소리를 망가뜨리는 방법들. 모두 (소리, 샘플레이트, rng) → (소리, 시간이 몇 배가 됐는지) ----


def clean(audio, sr, rng):
    return audio, 1.0


def detune(cents):
    def fn(audio, sr, rng):
        ratio = Fraction(2 ** (-cents / 1200)).limit_denominator(2000)
        out = signal.resample_poly(audio, ratio.numerator, ratio.denominator)
        return out, float(ratio)

    return fn


def highpass(hz):
    def fn(audio, sr, rng):
        sos = signal.butter(2, hz, "highpass", fs=sr, output="sos")
        return signal.sosfilt(sos, audio), 1.0

    return fn


def lowpass(hz):
    def fn(audio, sr, rng):
        sos = signal.butter(4, hz, "lowpass", fs=sr, output="sos")
        return signal.sosfilt(sos, audio), 1.0

    return fn


def rms(x):
    return float(np.sqrt((np.asarray(x, np.float64) ** 2).mean())) or 1.0


def white(snr_db):
    def fn(audio, sr, rng):
        noise = rng.standard_normal(len(audio))
        return audio + noise * rms(audio) * 10 ** (-snr_db / 20) / rms(noise), 1.0

    return fn


HELD_OUT_SONGS = 70
_songs: list[Path] | None = None


def song(snr_db):
    """다른 노래를 같이 틀어 놓은 것. 휴대폰 스피커처럼 낮은 소리를 조금 깎아서 섞어요."""

    def fn(audio, sr, rng):
        global _songs
        if _songs is None:
            # 장르마다 70번부터의 곡만 써요. 0~69번은 학습용 소리를 만들 때 쓰려고 남겨 둬요.
            _songs = [
                p
                for p in sorted((DATA / "gtzan" / "genres").rglob("*.wav"))
                if p.stem.rsplit(".", 1)[-1].isdigit() and int(p.stem.rsplit(".", 1)[-1]) >= HELD_OUT_SONGS
            ]
        if not _songs:
            raise SystemExit("data/gtzan/genres 에 음원이 없어요 (노래 섞기 조건을 빼고 돌려 주세요).")
        other = None
        for _ in range(10):
            path = _songs[int(rng.integers(len(_songs)))]
            try:
                other_sr, other = load_audio(path)
                break
            except Exception:  # 깨진 파일이 몇 개 있어요
                other = None
        if other is None:
            return audio, 1.0
        if other_sr != sr:
            ratio = Fraction(int(sr), int(other_sr)).limit_denominator(1000)
            other = signal.resample_poly(other, ratio.numerator, ratio.denominator)
        sos = signal.butter(2, 250, "highpass", fs=sr, output="sos")
        other = signal.sosfilt(sos, other)
        reps = int(np.ceil(len(audio) / len(other)))
        other = np.tile(other, reps)[: len(audio)]
        return audio + other * rms(audio) * 10 ** (-snr_db / 20) / rms(other), 1.0

    return fn


def reverb(seconds, wet):
    def fn(audio, sr, rng):
        t = np.arange(int(seconds * sr)) / sr
        tail = rng.standard_normal(len(t)) * np.exp(-6.9 * t / seconds)
        tail *= wet / np.sqrt((tail**2).sum())
        tail[0] = 1
        return signal.fftconvolve(audio, tail)[: len(audio)], 1.0

    return fn


def clip(share):
    """가장 큰 쪽 share 만큼의 샘플이 잘려 나가게 키워요."""

    def fn(audio, sr, rng):
        limit = np.quantile(np.abs(audio), 1 - share) or 1.0
        return np.clip(audio / limit, -1, 1), 1.0

    return fn


def quiet(peak):
    def fn(audio, sr, rng):
        return audio / (np.abs(audio).max() or 1.0) * peak, 1.0

    return fn


CONDITIONS = [
    ("원본", clean),
    ("조율 +10센트", detune(10)),
    ("조율 +20센트", detune(20)),
    ("조율 +30센트", detune(30)),
    ("조율 +40센트", detune(40)),
    ("조율 -20센트", detune(-20)),
    ("조율 -40센트", detune(-40)),
    ("낮은 소리 약함 150Hz", highpass(150)),
    ("낮은 소리 약함 300Hz", highpass(300)),
    ("낮은 소리 약함 500Hz", highpass(500)),
    ("높은 소리 없음 3kHz", lowpass(3000)),
    ("높은 소리 없음 1.5kHz", lowpass(1500)),
    ("흰 잡음 30dB", white(30)),
    ("흰 잡음 20dB", white(20)),
    ("흰 잡음 10dB", white(10)),
    ("흰 잡음 5dB", white(5)),
    ("노래 같이 틀기 20dB", song(20)),
    ("노래 같이 틀기 10dB", song(10)),
    ("노래 같이 틀기 5dB", song(5)),
    ("노래 같이 틀기 0dB", song(0)),
    ("방 울림 0.5초", reverb(0.5, 0.5)),
    ("방 울림 1.0초", reverb(1.0, 0.8)),
    ("찢어짐 2%", clip(0.02)),
    ("찢어짐 10%", clip(0.10)),
    ("작은 소리 (최대 0.05)", quiet(0.05)),
    ("작은 소리 (최대 0.02)", quiet(0.02)),
]


def frames_of(wav: Path, jams: Path, transform, rng, tune: str = ""):
    """dataset.frames_and_labels 와 같은 일을 하되, 소리를 transform 으로 바꾼 뒤에 해요."""
    sample_rate, audio = load_audio(wav)
    audio, stretch = transform(audio.astype(np.float64), sample_rate, rng)
    audio = np.asarray(audio, dtype=np.float32)
    ends = np.arange(WINDOW, len(audio) + 1, HOP)
    if len(ends) == 0:
        return None
    frames = np.stack([audio[e - WINDOW : e] for e in ends])
    # tune: 조율이 얼마나 틀어졌는지 어림해서 그만큼 되돌려요.
    #   "app"  앱처럼 조각을 차례로 들으면서 (처음 1초쯤은 아직 몰라요)
    #   "file" 녹음 전체를 다 듣고 (가장 잘 될 때)
    tuning = (
        running_tuning(frames, sample_rate)
        if tune == "app"
        else tuning_of(frames, sample_rate)
        if tune == "file"
        else 0.0
    )
    notes, _, valid = note_spectrum(frames, sample_rate, tuning)
    centers = (ends - WINDOW / 2) / sample_rate
    labels = np.zeros((len(ends), OUT_SIZE), dtype=np.float32)
    strings = np.full((len(ends), 6), -1, dtype=np.int16)
    for s, start, end, value in read_notes(jams):
        start, end = start * stretch, end * stretch
        midi = int(round(value))
        overlap = np.minimum(end, centers + LABEL_HALF) - np.maximum(start, centers - LABEL_HALF)
        active = overlap >= LABEL_MIN_OVERLAP
        strings[active, s] = midi
        if OUT_LOW_MIDI <= midi <= OUT_HIGH_MIDI:
            labels[active, midi - OUT_LOW_MIDI] = 1
    return notes[valid], labels[valid], strings[valid], float(valid.mean())


def build(player: int, transform, seed: int, limit: int = 0, tune: str = ""):
    wavs = sorted((DATA / "audio").rglob(f"{player:02d}_*_comp_mic.wav"))
    if limit:
        wavs = wavs[:limit]
    rng = np.random.default_rng(seed)
    xs, ys, ss, files, kept = [], [], [], [], []
    for i, wav in enumerate(wavs):
        stem = wav.name[: -len("_mic.wav")]
        jams = next((DATA / "annotation").rglob(f"{stem}.jams"), None)
        if jams is None:
            continue
        made = frames_of(wav, jams, transform, rng, tune)
        if made is None:
            continue
        x, y, s, share = made
        xs.append(x)
        ys.append(y)
        ss.append(s)
        files.append(np.full(len(x), i, dtype=np.int16))
        kept.append(share)
    n = sum(len(x) for x in xs)
    data = Table(
        x=np.concatenate(xs),
        y=np.concatenate(ys),
        strings=np.concatenate(ss),
        file_index=np.concatenate(files),
        comp=np.ones(n, bool),
        variant=np.zeros(n, np.int8),
        shift=np.zeros(n, np.int8),
    )
    return data, float(np.mean(kept))


def load_model(run: Path):
    ckpt = torch.load(run / "best.pt", map_location="cpu")
    context = ckpt["config"].get("context", 1)
    model = NoteModel(ckpt["config"]["hidden"], 0.0, context)
    model.load_state_dict(ckpt["model"])
    model.eval()
    return model, context


def measure(model, context, data):
    with torch.no_grad():
        probs = torch.sigmoid(model(torch.from_numpy(with_context(data, context)))).numpy()
    items = collect(data, probs, np.ones(len(probs), bool))

    def by_model(it, expected):
        return model_verdict(it["heard"], expected, APP_JUDGE)

    def by_rules(it, expected):
        return rule_verdict(it["chroma"], {m % 12 for m in expected})

    accept, reject, reject_slip, _ = chord_scores(items, by_model)
    r_accept, r_reject, _, _ = chord_scores(items, by_rules)
    drop, add, sub, ghost = near_scores(items, by_model)
    ring, _, silent, _, slip = string_scores(items, APP_JUDGE)
    unsure = unsure_scores(items, by_model)[0]
    return {
        "segments": len(items),
        "note_f1": note_scores(probs >= 0.5, data["y"])["f1"],
        "accept": accept,
        "reject": reject,
        "near_drop": drop,
        "near_add": add,
        "ghost_good": ghost,
        "unsure": unsure,
        "ring_ok": ring,
        "silent_found": silent,
        "slip_found": slip,
        "rules_accept": r_accept,
        "rules_reject": r_reject,
    }


COLUMNS = [
    ("note_f1", "음 맞히기 F1"),
    ("accept", "맞게 친 것을 '맞음'"),
    ("reject", "다른 코드를 걸러냄"),
    ("near_drop", "음 하나 빠진 코드를 '맞음' (낮을수록 좋음)"),
    ("unsure", "'판정 못 함'"),
    ("ring_ok", "울린 줄을 울렸다고"),
    ("silent_found", "안 울린 줄을 짚음"),
    ("rules_accept", "규칙: '맞음'"),
    ("rules_reject", "규칙: 걸러냄"),
    ("kept", "분석된 조각"),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--name", default="ctx")
    ap.add_argument("--only", default="", help="이름에 이 글자가 들어간 조건만 (원본은 늘 재요)")
    ap.add_argument("--limit", type=int, default=0, help="시험용: 연주자마다 녹음을 이만큼만")
    ap.add_argument("--tune", default="", choices=["", "app", "file"], help="조율이 틀어진 만큼을 어림해서 되돌린 뒤에 재요")
    ap.add_argument("--out", default="")
    args = ap.parse_args()

    models = [load_model(ROOT / "runs" / f"{args.name}-test{t}") for t in range(6)]
    conditions = [c for c in CONDITIONS if c[0] == "원본" or args.only in c[0]]
    report = {"name": args.name, "conditions": {}}
    out = Path(args.out) if args.out else ROOT / "runs" / f"{args.name}-stress{'-tune-' + args.tune if args.tune else ''}.json"
    began = time.time()
    for k, (label, transform) in enumerate(conditions):
        rows = []
        for t in range(6):
            data, kept = build(t, transform, seed=1000 + t, limit=args.limit, tune=args.tune)
            row = measure(*models[t], data)
            row["kept"] = kept
            rows.append(row)
        mean = {key: float(np.mean([r[key] for r in rows])) for key in rows[0]}
        std = {key: float(np.std([r[key] for r in rows])) for key in rows[0]}
        report["conditions"][label] = {"mean": mean, "std": std, "players": rows}
        out.write_text(json.dumps(report, ensure_ascii=False, indent=1))
        print(
            f"[{k + 1}/{len(conditions)}] {label}: F1 {mean['note_f1']:.3f}, 맞음 {mean['accept']:.3f}, "
            f"걸러냄 {mean['reject']:.3f}, 안 울린 줄 {mean['silent_found']:.3f} "
            f"({time.time() - began:.0f}초)",
            flush=True,
        )

    print("\n| 조건 | " + " | ".join(title for _, title in COLUMNS) + " |")
    print("| --- |" + " --- |" * len(COLUMNS))
    for label, r in report["conditions"].items():
        print(f"| {label} | " + " | ".join(f"{r['mean'][key]:.3f}" for key, _ in COLUMNS) + " |")
    print(f"\n저장: {out}")


if __name__ == "__main__":
    main()
