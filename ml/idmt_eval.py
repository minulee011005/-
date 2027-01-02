"""다른 기타 자료(IDMT-SMT-Guitar)로 모델 여러 개를 빠르게 견줘요. 시험에만 쓰고 학습에는 안 써요.

앱의 판정을 그대로 재는 것은 tool/eval_segments.dart 예요 (그쪽이 기준).
여기는 같은 계산을 Python 으로 흉내 내서, 앱에 넣기 전의 모델들을 서로 견주는 용도예요.
(앱은 "코드에 없는 음"을 세 조각 넘게 이어졌을 때만 세는데, 여기는 한 번만 또렷해도 세요.
그래서 "맞음"이 앱보다 0.02쯤 낮게 나와요. 모델끼리 견주는 데는 상관없어요.)
소리 조각은 한 번만 계산해서 data/idmt/spans.npz 에 넣어 두니까, 모델 하나에 몇 초면 돼요.

    python idmt_manifest.py > data/idmt/segments.csv
    python idmt_eval.py --cache                       소리 조각 계산 (몇 분)
    python idmt_eval.py runs/ctx-final/best.pt        모델 하나
    python idmt_eval.py runs/ctx-test*/best.pt        여러 개면 평균과 가장 낮은~높은 값
    python idmt_eval.py runs/ctx-final/best.pt --detail   장르·길이·코드 종류별, 까닭별

data/idmt/tones.csv: 코드 이름마다 앱이 기대하는 음 (코드;나도 되는 음이름;꼭 들려야 하는 음이름;운지).
앱의 ChordTones.expected / StringCheck.expectedNotes 를 그대로 뽑은 값이에요.
"""

from __future__ import annotations

import argparse
import json
import re
from collections import defaultdict
from pathlib import Path

import numpy as np
import torch

from dataset import OUT_LOW_MIDI, OUT_SIZE, load_audio
from features import WINDOW, note_spectrum, running_tuning
from model import NoteModel

ROOT = Path(__file__).parent
IDMT = ROOT / "data" / "idmt"

# tool/eval_recordings.dart 와 같은 값
SETTLE, EVERY, MAX_RING, MIN_FRAMES = 0.3, 0.09, 2.5, 2
GAP = 4096 / 44100  # 앞 조각과의 간격 (noteModelContextGap)

# lib/practice/string_check.dart 와 같은 값
OK, FOREIGN, CLEAR, MIN_CLEAR = 0.15, 0.8, 0.5, 2

NAMES = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
BASE = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
PCS = (np.arange(OUT_SIZE) + OUT_LOW_MIDI) % 12


def windows(audio: np.ndarray, sr: float, times: list[float]) -> np.ndarray:
    out = np.zeros((len(times), WINDOW), np.float32)
    for i, t in enumerate(times):
        end = int(round(t * sr))
        lo, hi = max(0, end - WINDOW), min(len(audio), end)
        if hi > lo:
            out[i, lo - (end - WINDOW) : hi - (end - WINDOW)] = audio[lo:hi]
    return out


def steps(start: float, stop: float) -> list[float]:
    out, t = [], start
    while t <= stop:
        out.append(t)
        t += EVERY
    return out


def build_cache(manifest: Path, out: Path, change=None, seed: int = 0):
    """change: 소리를 일부러 바꾸는 함수 (소리, 샘플레이트, rng) → 소리. 없으면 그대로."""
    by_file: dict[str, list] = defaultdict(list)
    for line in manifest.read_text().splitlines():
        p = line.split(",")
        if len(p) >= 5:
            by_file[p[1]].append((p[0], float(p[2]), float(p[3]), p[4].strip()))
    rng = np.random.default_rng(seed)
    xs, valids, owner, times, meta = [], [], [], [], []
    for n, (path, spans) in enumerate(by_file.items()):
        sr, audio = load_audio(Path(path))
        if change is not None:
            audio = change(audio, sr, rng).astype(np.float32)
        sweep = windows(audio, sr, steps(WINDOW / sr, len(audio) / sr))
        tuning = float(running_tuning(sweep, sr)[-1]) if len(sweep) else 0.0
        for group, start, end, chord in spans:
            stop = end if end < start + MAX_RING else start + MAX_RING
            if stop - (start + SETTLE) < EVERY:
                continue
            ts = steps(start + SETTLE, stop)
            x, _, valid = note_spectrum(windows(audio, sr, ts), sr, tuning)
            xs.append(x)
            valids.append(valid)
            owner.append(np.full(len(ts), len(meta)))
            times.append(np.asarray(ts))
            meta.append({"group": group, "path": path, "start": start, "end": end, "chord": chord, "cents": round(tuning * 100)})
        if n % 40 == 0:
            print(f"  {n}/{len(by_file)} 녹음", flush=True)
    np.savez_compressed(
        out,
        x=np.concatenate(xs),
        valid=np.concatenate(valids),
        owner=np.concatenate(owner),
        time=np.concatenate(times),
        meta=json.dumps(meta, ensure_ascii=False),
    )
    print(f"저장: {out} (구간 {len(meta)}개, 조각 {sum(len(x) for x in xs)}개)")


def load_tones() -> dict[str, tuple[set[int], set[int]]]:
    out = {}
    for line in (IDMT / "tones.csv").read_text().splitlines():
        chord, allowed, required, _ = line.split(";")
        out[chord] = ({int(v) for v in allowed.split()}, {int(v) for v in required.split()})
    return out


def split_chord(chord: str):
    m = re.match(r"^([A-G])([#b]?)(.*)$", chord.split("/")[0])
    root = (BASE[m[1]] + (1 if m[2] == "#" else 11 if m[2] == "b" else 0)) % 12
    return root, m[3]


def confusions(chord: str) -> dict[str, set[int]]:
    """헷갈리기 쉬운 다른 코드의 구성음 (3화음). 장조·단조 코드만."""
    root, quality = split_chord(chord)
    if "/" in chord or quality not in ("", "m"):
        return {}
    major = lambda r: {r % 12, (r + 4) % 12, (r + 7) % 12}  # noqa: E731
    minor = lambda r: {r % 12, (r + 3) % 12, (r + 7) % 12}  # noqa: E731
    if quality == "":
        return {"장조↔단조": minor(root), "나란한조": minor(root + 9), "5도 위": major(root + 7)}
    return {"장조↔단조": major(root), "나란한조": major(root + 3), "5도 위": minor(root + 7)}


def verdict(heard: np.ndarray | None, frames: int, allowed: set[int], required: set[int], p=None):
    """앱의 StringCheck.judge (운지를 모를 때) 와 같은 규칙. → (판정, 빠진 음이름, 코드에 없는 음이름)"""
    ok, foreign_at = (OK, FOREIGN) if p is None else p
    if heard is None:
        return "silent", set(), set()
    if 0 < frames < MIN_FRAMES:
        return "unsure", set(), set()
    in_chord = np.isin(PCS, list(allowed))
    present = {int(v) for v in PCS[in_chord & (heard >= ok)]}
    foreign = {int(v) for v in PCS[~in_chord & (heard >= foreign_at)]}
    if not present and not foreign:
        return "silent", set(), set()
    missing = required - present
    if not missing and not foreign:
        return "good", missing, foreign
    if int((heard >= CLEAR).sum()) < MIN_CLEAR:
        return "unsure", missing, foreign
    if len(missing) <= 1 and len(foreign) <= 1:
        return "close", missing, foreign
    return "wrong", missing, foreign


def load_model(path: Path):
    ckpt = torch.load(path, map_location="cpu")
    config = ckpt["config"]
    model = NoteModel(config["hidden"], 0.0, config.get("context", 1))
    model.load_state_dict(ckpt["model"])
    return model.eval()


def hear(model, data) -> list[tuple[np.ndarray | None, int]]:
    """구간마다 (음마다 가장 또렷하게 들린 확률, 들은 조각 수). 앱의 NoteListener + NoteAccumulator 와 같은 식."""
    x, valid, owner, time = data["x"], data["valid"], data["owner"], data["time"]
    n = len(x)
    prev = np.arange(n)
    for i in range(n):
        if not valid[i]:
            continue
        best = None
        for j in range(i - 1, max(-1, i - 4), -1):
            if owner[j] != owner[i]:
                break
            age = time[i] - time[j]
            if age > GAP * 3:
                break
            if valid[j] and age >= GAP * 0.5 and (best is None or abs(age - GAP) < best[0]):
                best = (abs(age - GAP), j)
        if best is not None:
            prev[i] = best[1]
    inputs = np.concatenate([x[prev], x], axis=1) if model.context == 2 else x
    with torch.no_grad():
        probs = torch.sigmoid(model(torch.from_numpy(inputs))).numpy().astype(np.float64)
    spans = int(owner.max()) + 1
    out: list[tuple[np.ndarray | None, int]] = [(None, 0)] * spans
    starts = np.flatnonzero(np.r_[True, owner[1:] != owner[:-1]])
    ends = np.r_[starts[1:], n]
    for a, b in zip(starts, ends):
        smooth = heard = None
        frames = 0
        for i in range(a, b):
            if not valid[i]:
                continue
            smooth = probs[i].copy() if frames == 0 else 0.5 * smooth + 0.5 * probs[i]
            heard = smooth.copy() if heard is None else np.maximum(heard, smooth)
            frames += 1
        out[int(owner[a])] = (heard, frames)
    return out


def length_name(seconds: float) -> str:
    return "0.6초 미만" if seconds < 0.6 else "0.6~1.2초" if seconds < 1.2 else "1.2~2.4초" if seconds < 2.4 else "2.4초 이상"


def kind_name(chord: str) -> str:
    if "/" in chord:
        return "자리바꿈"
    return "장조·단조" if split_chord(chord)[1] in ("", "m") else "7 계열"


def score(model, data, meta, tones, p=None):
    """→ (전체 숫자 dict, 구간마다의 결과 목록)"""
    rows = []
    wrong = defaultdict(lambda: [0, 0])
    for (heard, frames), m in zip(hear(model, data), meta):
        if m["chord"] not in tones:
            continue
        allowed, required = tones[m["chord"]]
        v, missing, foreign = verdict(heard, frames, allowed, required, p)
        rows.append({**m, "verdict": v, "missing": missing, "foreign": foreign, "frames": frames})
        for kind, pcs in confusions(m["chord"]).items():
            wrong[kind][1] += 1
            wrong[kind][0] += verdict(heard, frames, pcs, pcs, p)[0] == "good"
    total = len(rows)
    out = {
        "spans": total,
        "accept": sum(r["verdict"] == "good" for r in rows) / total,
        "none": sum(r["verdict"] in ("unsure", "silent") for r in rows) / total,
    }
    for kind, (hit, of) in wrong.items():
        out[kind] = hit / of
    return out, rows


def breakdown(rows, key, title):
    groups = defaultdict(list)
    for r in rows:
        groups[key(r)].append(r)
    print(f"\n| {title} | 구간 | 맞음 | 비슷 | 다름 | 판정 못 함·소리 없음 | 음이 빠짐만 | 없는 음만 | 둘 다 |")
    print("| --- | --- | --- | --- | --- | --- | --- | --- | --- |")
    for name in sorted(groups):
        g = groups[name]
        n = len(g)
        bad = [r for r in g if r["verdict"] in ("close", "wrong")]
        rate = lambda items: f"{len(items) / n:.3f}"  # noqa: E731
        print(
            f"| {name} | {n} | {rate([r for r in g if r['verdict'] == 'good'])} "
            f"| {rate([r for r in g if r['verdict'] == 'close'])} | {rate([r for r in g if r['verdict'] == 'wrong'])} "
            f"| {rate([r for r in g if r['verdict'] in ('unsure', 'silent')])} "
            f"| {rate([r for r in bad if r['missing'] and not r['foreign']])} "
            f"| {rate([r for r in bad if r['foreign'] and not r['missing']])} "
            f"| {rate([r for r in bad if r['foreign'] and r['missing']])} |"
        )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("models", nargs="*", type=Path)
    ap.add_argument("--cache", action="store_true", help="소리 조각을 다시 계산해요")
    ap.add_argument("--data", type=Path, default=IDMT / "spans.npz")
    ap.add_argument("--manifest", type=Path, default=IDMT / "segments.csv")
    ap.add_argument("--detail", action="store_true")
    args = ap.parse_args()
    if args.cache:
        build_cache(args.manifest, args.data)
    if not args.models:
        return
    data = np.load(args.data)
    meta = json.loads(str(data["meta"]))
    tones = load_tones()
    results = []
    for path in args.models:
        out, rows = score(load_model(path), data, meta, tones)
        results.append(out)
        print(path, {k: round(v, 3) for k, v in out.items()})
        if args.detail:
            breakdown(rows, lambda r: r["group"], "기타")
            breakdown(rows, lambda r: Path(r["path"]).parts[-3], "장르")
            breakdown(rows, lambda r: Path(r["path"]).parts[-4], "빠르기")
            breakdown(rows, lambda r: length_name(r["end"] - r["start"]), "구간 길이")
            breakdown(rows, lambda r: kind_name(r["chord"]), "코드 종류")
    if len(results) > 1:
        print("\n평균 (가장 낮은 ~ 가장 높은)")
        for k in results[0]:
            v = [r[k] for r in results]
            print(f"  {k}: {np.mean(v):.3f} ({min(v):.3f} ~ {max(v):.3f})")


if __name__ == "__main__":
    main()
