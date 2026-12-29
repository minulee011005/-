"""학습한 모델을 규칙 방식(기준선)과 견줘 봐요. 학습에 쓰지 않은 연주자의 녹음으로만 평가해요.

    python evaluate.py runs/<이름>/best.pt

세 가지를 재요.
1. 음 맞히기: 조각마다 울리는 음들을 얼마나 정확히 짚는지
2. 줄별 재현율: 줄마다, 실제로 울린 음을 놓치지 않는 비율
3. 코드 확인: "이 코드를 쳤나?"를 맞게 가려내는지
   - 맞게 친 경우: 그 순간 실제로 친 음들을 정답 운지로 주고 → "맞음"이 나와야 해요
   - 틀리게 친 경우: 다른 순간의 운지를 정답으로 주고 → "맞음"이 나오면 안 돼요

코드 확인의 판정 규칙은 앱과 같아요 (lib/practice/chord_judge.dart, string_check.dart).
앱의 규칙을 바꾸면 여기도 같이 바꿔야 해요.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
import torch

from dataset import OUT_LOW_MIDI, OUT_SIZE
from features import LOW_MIDI
from model import NoteModel

ROOT = Path(__file__).parent
THRESHOLD = 0.5

# 앱의 ChordJudge 기준값
GOOD_RATIO = 0.72
CLOSE_RATIO = 0.55
PRESENCE = 0.12


def prf(tp, fp, fn):
    p = tp / (tp + fp) if tp + fp else 0.0
    r = tp / (tp + fn) if tp + fn else 0.0
    f = 2 * p * r / (p + r) if p + r else 0.0
    return {"precision": p, "recall": r, "f1": f, "accuracy": tp / (tp + fp + fn) if tp + fp + fn else 0.0}


def note_scores(pred: np.ndarray, truth: np.ndarray):
    truth = truth >= 0.5
    return prf((pred & truth).sum(), (pred & ~truth).sum(), (~pred & truth).sum())


def spectrum_as_notes(x: np.ndarray) -> np.ndarray:
    """기준선: 음별 세기 그대로를 '그 음이 울린다'는 점수로 써요 (가장 센 칸 대비)."""
    out = x[:, OUT_LOW_MIDI - LOW_MIDI : OUT_LOW_MIDI - LOW_MIDI + OUT_SIZE]
    return out / np.maximum(x.max(axis=1, keepdims=True), 1e-9)


def chroma_of(x: np.ndarray) -> np.ndarray:
    chroma = np.zeros((len(x), 12))
    for i in range(x.shape[1]):
        chroma[:, (LOW_MIDI + i) % 12] += x[:, i]
    return chroma


def rule_verdict(chroma: np.ndarray, pcs: set[int]) -> str:
    """앱의 ChordJudge.judge 와 같은 규칙."""
    total = chroma.sum()
    if total <= 0:
        return "silent"
    ratio = sum(chroma[pc] for pc in pcs) / total
    peak = chroma.max()
    missing = sum(1 for pc in pcs if chroma[pc] < peak * PRESENCE)
    if ratio >= GOOD_RATIO and missing == 0:
        return "good"
    if ratio >= CLOSE_RATIO and missing <= 1:
        return "close"
    return "wrong"


def model_verdict(heard: np.ndarray, expected: list[int]) -> str:
    """앱의 StringCheck.judge 와 같은 규칙. expected: 줄마다 나야 하는 음 (MIDI)."""
    pcs = {m % 12 for m in expected}
    active = np.nonzero(heard >= THRESHOLD)[0] + OUT_LOW_MIDI
    if len(active) == 0:
        return "silent"
    active_pcs = {int(m) % 12 for m in active}
    foreign = active_pcs - pcs
    missing = pcs - active_pcs
    ok = sum(1 for m in expected if OUT_LOW_MIDI <= m < OUT_LOW_MIDI + OUT_SIZE and heard[m - OUT_LOW_MIDI] >= THRESHOLD)
    total = len(expected)
    bad = total - ok
    allowance = 1 if total >= 5 else 0
    if bad <= allowance and not foreign and not missing:
        return "good"
    if ok * 2 > total and len(foreign) <= 1 and len(missing) <= 1:
        return "close"
    return "wrong"


def main():
    ckpt = torch.load(sys.argv[1], map_location="cpu")
    config = ckpt["config"]
    data = np.load(config["data"])
    player = data["player"]
    train = (player != config["val_player"]) & (player != config["test_player"])
    test = player == config["test_player"]
    x, y, strings = data["x"][test], data["y"][test], data["strings"][test]
    comp = data["comp"][test]

    model = NoteModel(config["hidden"], 0.0)
    model.load_state_dict(ckpt["model"])
    model.eval()
    with torch.no_grad():
        probs = torch.sigmoid(model(torch.from_numpy(x))).numpy()

    # 1. 음 맞히기 — 기준선의 문턱값은 학습용 데이터에서 가장 좋은 값을 골라요.
    base_train = spectrum_as_notes(data["x"][train])
    y_train = data["y"][train]
    taus = np.linspace(0.02, 0.6, 30)
    tau = max(taus, key=lambda t: note_scores(base_train >= t, y_train)["f1"])
    base = spectrum_as_notes(x)
    report = {
        "test_player": int(config["test_player"]),
        "test_frames": int(len(x)),
        "notes": {
            "rules": note_scores(base >= tau, y) | {"threshold": float(tau)},
            "model": note_scores(probs >= THRESHOLD, y),
        },
    }

    # 2. 줄별 재현율
    per_string = {}
    for s in range(6):
        midi = strings[:, s]
        rows = np.nonzero((midi >= OUT_LOW_MIDI) & (midi < OUT_LOW_MIDI + OUT_SIZE))[0]
        cols = midi[rows] - OUT_LOW_MIDI
        per_string[f"{6 - s}번 줄"] = {
            "count": int(len(rows)),
            "rules": float((base[rows, cols] >= tau).mean()) if len(rows) else None,
            "model": float((probs[rows, cols] >= THRESHOLD).mean()) if len(rows) else None,
        }
    report["string_recall"] = per_string

    # 3. 코드 확인 — 앱처럼 한 코드를 치는 동안(0.5초 이상) 들은 것을 모아서 판정해요.
    #    반주(코드 스트럼) 녹음에서, 세 줄 이상이 같은 음으로 이어지는 구간을 한 번의 "코드 치기"로 봐요.
    file_index = data["file_index"][test]
    segments = []  # (조각 번호들, 줄마다 나야 하는 음)
    start = 0
    for i in range(1, len(x) + 1):
        same = (
            i < len(x)
            and file_index[i] == file_index[start]
            and (strings[i] == strings[start]).all()
        )
        if same:
            continue
        notes = [int(m) for m in strings[start] if m >= 0]
        if comp[start] and len(notes) >= 3 and i - start >= 5:
            segments.append((np.arange(start, i), notes))
        start = i

    chroma = chroma_of(x)

    def heard_by_model(rows):
        # 앱의 NoteAccumulator: 앞뒤 조각과 섞은 확률의, 구간 안 최댓값
        smooth = probs[rows[0]].copy()
        heard = smooth.copy()
        for r in rows[1:]:
            smooth = 0.5 * smooth + 0.5 * probs[r]
            heard = np.maximum(heard, smooth)
        return heard

    rng = np.random.default_rng(0)
    tally = {k: {"pos_good": 0, "pos_ok": 0, "pos": 0, "neg_good": 0, "neg_ok": 0, "neg": 0} for k in ("rules", "model")}
    for rows, own in segments:
        own_pcs = {m % 12 for m in own}
        mean_chroma = chroma[rows].mean(axis=0)
        heard = heard_by_model(rows)
        # 다른 코드: 음이름 구성이 다른 구간을 하나 골라 그 운지를 정답으로 줘요.
        other = None
        for _ in range(20):
            cand = segments[int(rng.integers(len(segments)))][1]
            if {m % 12 for m in cand} != own_pcs:
                other = cand
                break
        for kind, expected in (("pos", own), ("neg", other)):
            if expected is None:
                continue
            pcs = {m % 12 for m in expected}
            for name, verdict in (
                ("rules", rule_verdict(mean_chroma, pcs)),
                ("model", model_verdict(heard, expected)),
            ):
                tally[name][kind] += 1
                tally[name][f"{kind}_good"] += verdict == "good"
                tally[name][f"{kind}_ok"] += verdict in ("good", "close")
    report["chord_check"] = {"segments": len(segments)}
    for name, t in tally.items():
        accept = t["pos_good"] / max(1, t["pos"])
        reject = 1 - t["neg_good"] / max(1, t["neg"])
        report["chord_check"][name] = {
            "right_chord_good": accept,
            "right_chord_good_or_close": t["pos_ok"] / max(1, t["pos"]),
            "wrong_chord_not_good": reject,
            "wrong_chord_not_good_or_close": 1 - t["neg_ok"] / max(1, t["neg"]),
            "balanced_accuracy": (accept + reject) / 2,
        }

    out = Path(sys.argv[1]).parent / "evaluation.json"
    out.write_text(json.dumps(report, indent=2, ensure_ascii=False))

    n = report["notes"]
    print(f"\n시험 연주자 {report['test_player']}번, 조각 {report['test_frames']}개\n")
    print("| 음 맞히기 | 정밀도 | 재현율 | F1 | 정확도 |")
    print("| --- | --- | --- | --- | --- |")
    for label, key in (("규칙 (기준선)", "rules"), ("학습 모델", "model")):
        m = n[key]
        print(f"| {label} | {m['precision']:.3f} | {m['recall']:.3f} | {m['f1']:.3f} | {m['accuracy']:.3f} |")
    print("\n| 줄별 재현율 | 조각 수 | 규칙 | 모델 |")
    print("| --- | --- | --- | --- |")
    for name, m in per_string.items():
        print(f"| {name} | {m['count']} | {m['rules']:.3f} | {m['model']:.3f} |")
    print(f"\n코드 확인 (코드를 친 구간 {report['chord_check']['segments']}개)\n")
    print("| 코드 확인 | 맞게 친 것을 '맞음' | 맞게 친 것을 '맞음·비슷' | 틀리게 친 것을 '맞음' 아님 | 균형 정확도 |")
    print("| --- | --- | --- | --- | --- |")
    for label, key in (("규칙 (기준선)", "rules"), ("학습 모델", "model")):
        m = report["chord_check"][key]
        print(
            f"| {label} | {m['right_chord_good']:.3f} | {m['right_chord_good_or_close']:.3f} "
            f"| {m['wrong_chord_not_good']:.3f} | {m['balanced_accuracy']:.3f} |"
        )
    print(f"\n저장: {out}")


if __name__ == "__main__":
    main()
