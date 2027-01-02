"""연주자 한 명씩 빼고 학습해서(6번), 처음 듣는 사람의 연주로 평가해요.

    python crossval.py --name aug --data data/features_aug.npz --train
    python crossval.py --name aug --data data/features_aug.npz           # 평가만 다시

--name 이 aug 면 runs/aug-test0 … aug-test5 에 학습 결과가 있어야 해요 (--train 을 붙이면 없는 것만 학습).
--data 에 바꾼 소리(dataset.py --augment)가 들어 있으면 조건별로 따로 재요:
    원본 / 음색·잡음만 바꾼 것 / 음높이도 옮긴 것(카포·내린 튜닝 흉내)

재는 것
1. 음 맞히기 F1 (규칙 기준선과 모델)
2. 코드 확인: "이 코드를 쳤나?" — 맞게 친 것을 맞다고, 다른 코드를 아니라고 하는 비율의 평균(균형 정확도)
   - 규칙 / 모델(예전 기준값) / 모델(새 기준값) / 규칙+모델
3. 줄 진단: 울린 줄을 "울림"으로, 안 울린 줄을 "안 울림"으로, 다른 프렛을 "음이 높음·낮음"으로 가려내는 비율

판정 기준값은 **시험하는 연주자를 뺀 나머지 다섯 명의 결과로** 골라요 (시험 연주자로 고르면 점수가 부풀어요).
판정 규칙은 앱(lib/practice/string_check.dart, chord_judge.dart)과 같아야 해요.
"""

from __future__ import annotations

import argparse
import itertools
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
import torch

from dataset import OUT_LOW_MIDI, OUT_SIZE
from evaluate import chroma_of, APP_JUDGE, diagnose, model_verdict, note_scores, rule_verdict, spectrum_as_notes
from model import NoteModel, with_context

ROOT = Path(__file__).parent
OPEN_MIDI = [40, 45, 50, 55, 59, 64]  # 6번 줄 → 1번 줄
CONDITIONS = ("원본", "음색·잡음", "카포·튜닝")

# 앱이 지금까지 쓰던 기준값 (StringCheck)
OLD = {"ok": 0.5, "foreign": 0.5, "allow_from": 5}

# 견줘 볼 기준값들
GRID = [
    {"ok": ok, "foreign": foreign, "allow_from": allow_from}
    for ok, foreign, allow_from in itertools.product(
        (0.1, 0.15, 0.2, 0.3, 0.4, 0.5), (0.4, 0.5, 0.6, 0.7, 0.8, 0.9), (4, 5, 7)
    )
]


# "아슬아슬하게 틀린 것" 표에서 같이 견줘 볼 기준값 (느슨함 ↔ 엄격함)
NEAR_GRID = [
    {"ok": 0.15, "foreign": 0.8, "allow_from": 7},
    {"ok": 0.15, "foreign": 0.6, "allow_from": 4},
    {"ok": 0.15, "foreign": 0.5, "allow_from": 4},
    {"ok": 0.15, "foreign": 0.5, "allow_from": 5},
    {"ok": 0.15, "foreign": 0.5, "allow_from": 7},
    {"ok": 0.3, "foreign": 0.5, "allow_from": 5},
]


def fused_verdict(model: str, rules: str) -> str:
    """규칙과 모델을 같이 봐요: 한쪽이 "맞음"이고 다른 쪽도 "비슷" 이상이면 맞음."""
    rank = {"good": 2, "close": 1, "wrong": 0, "silent": 0, "unsure": 0}
    a, b = rank[model], rank[rules]
    if model == "silent" and rules == "silent":
        return "silent"
    if max(a, b) == 2 and min(a, b) >= 1:
        return "good"
    if a + b >= 2:
        return "close"
    return "wrong"


def find_segments(strings, file_index, variant, comp):
    """세 줄 이상이 같은 음으로 0.45초 넘게 이어지는 구간 = 코드를 한 번 친 것."""
    segments = []
    start = 0
    n = len(strings)
    for i in range(1, n + 1):
        same = (
            i < n
            and file_index[i] == file_index[start]
            and variant[i] == variant[start]
            and (strings[i] == strings[start]).all()
        )
        if same:
            continue
        if comp[start] and (strings[start] >= 0).sum() >= 3 and i - start >= 5:
            segments.append((start, i))
        start = i
    return segments


def heard_in(probs: np.ndarray) -> np.ndarray:
    """앱의 NoteAccumulator: 앞뒤 조각과 섞은 확률의, 구간 안 최댓값."""
    smooth = probs[0].copy()
    heard = smooth.copy()
    for row in probs[1:]:
        smooth = 0.5 * smooth + 0.5 * row
        heard = np.maximum(heard, smooth)
    return heard


def condition_of(variant: int) -> int:
    return 0 if variant == 0 else 1 if variant == 1 else 2


def collect(data, probs, test_mask, seed=0):
    """시험 연주자의 구간마다, 판정에 필요한 것을 미리 모아 둬요."""
    x = data["x"][test_mask]
    strings = data["strings"][test_mask]
    file_index = data["file_index"][test_mask]
    comp = data["comp"][test_mask]
    variant = data["variant"][test_mask] if "variant" in data.files else np.zeros(len(x), np.int8)
    shift = data["shift"][test_mask] if "shift" in data.files else np.zeros(len(x), np.int8)
    chroma = chroma_of(x)
    rng = np.random.default_rng(seed)
    items = []
    for a, b in find_segments(strings, file_index, variant, comp):
        per_string = [int(m) if m >= 0 else None for m in strings[a]]
        items.append(
            {
                "cond": condition_of(int(variant[a])),
                "variant": int(variant[a]),
                "shift": int(shift[a]),
                "strings": per_string,
                "own": [m for m in per_string if m is not None],
                "heard": heard_in(probs[a:b]),
                "chroma": chroma[a:b].mean(axis=0),
            }
        )
    # 틀린 코드: 같은 조건의 다른 구간 가운데 음이름 구성이 다른 것의 운지
    by_variant: dict[int, list[int]] = {}
    for k, it in enumerate(items):
        by_variant.setdefault(it["variant"], []).append(k)
    for it in items:
        pcs = {m % 12 for m in it["own"]}
        pool = by_variant[it["variant"]]
        it["other"] = None
        for _ in range(20):
            cand = items[pool[int(rng.integers(len(pool)))]]["own"]
            if {m % 12 for m in cand} != pcs:
                it["other"] = cand
                break
        # 줄 진단용: 안 울린 줄에 "원래 쳤어야 하는 음"을 하나 지어내요 (그 코드의 구성음 가운데).
        sounding = set(it["own"])
        it["ghost"] = None
        idle = [s for s in range(6) if it["strings"][s] is None]
        rng.shuffle(idle)
        for s in idle:
            low = OPEN_MIDI[s] + it["shift"]
            cands = [m for m in range(low, low + 6) if m % 12 in pcs and m not in sounding]
            if cands:
                it["ghost"] = (s, int(rng.choice(cands)))
                break
        # 줄 진단용: 울린 줄 하나를 "한두 프렛 다르게 눌렀다"고 쳐요.
        it["slip"] = None
        ringing = [s for s in range(6) if it["strings"][s] is not None]
        rng.shuffle(ringing)
        for s in ringing:
            d = int(rng.choice((-2, -1, 1, 2)))
            should = it["strings"][s] - d  # 쳤어야 하는 음. 실제로는 d만큼 높게 났어요.
            if should not in sounding:
                it["slip"] = (s, should, d)
                break
    return items


def chord_scores(items, verdict_of):
    """→ (맞게 친 것을 "맞음", 다른 코드를 "맞음" 아님, 한 줄 틀린 것을 "맞음" 아님, 균형 정확도)

    균형 정확도 = (맞게 친 것을 받아들인 비율 + 틀린 두 가지를 걸러낸 비율의 평균) / 2
    "한 줄 틀린 것"은 한 줄만 한두 프렛 다르게 누른 경우예요 (초보자가 흔히 하는 실수).
    """
    pos = pos_good = neg = neg_good = near = near_good = 0
    for it in items:
        pos += 1
        pos_good += verdict_of(it, it["own"]) == "good"
        if it["other"] is not None:
            neg += 1
            neg_good += verdict_of(it, it["other"]) == "good"
        if it["slip"] is not None:
            s, should, _ = it["slip"]
            expected = [should if k == s else m for k, m in enumerate(it["strings"]) if m is not None]
            # 음이름 구성이 달라지는 경우만 (같으면 틀렸다고 할 수 없어요)
            if {m % 12 for m in expected} != {m % 12 for m in it["own"]}:
                near += 1
                near_good += verdict_of(it, expected) == "good"
    accept = pos_good / max(1, pos)
    reject = 1 - neg_good / max(1, neg)
    reject_near = 1 - near_good / max(1, near)
    return accept, reject, reject_near, (accept + (reject + reject_near) / 2) / 2


def unsure_scores(items, verdict_of):
    """"판정 못 함"이 얼마나 나오는지.

    → (맞게 친 것 가운데, 다른 코드를 친 것 가운데, 한 줄 틀린 것 가운데)
    앱은 또렷한 음이 둘도 안 들리면 틀렸다고 하지 않고 "판정 못 함"으로 남겨요.
    진짜로 틀리게 친 것이 여기로 많이 빠지면 틀린 것을 놓치는 거예요.
    """
    pos = pos_u = neg = neg_u = near = near_u = 0
    for it in items:
        pos += 1
        pos_u += verdict_of(it, it["own"]) == "unsure"
        if it["other"] is not None:
            neg += 1
            neg_u += verdict_of(it, it["other"]) == "unsure"
        if it["slip"] is not None:
            s, should, _ = it["slip"]
            expected = [should if k == s else m for k, m in enumerate(it["strings"]) if m is not None]
            if {m % 12 for m in expected} != {m % 12 for m in it["own"]}:
                near += 1
                near_u += verdict_of(it, expected) == "unsure"
    return pos_u / max(1, pos), neg_u / max(1, neg), near_u / max(1, near)


def near_scores(items, verdict_of):
    """아슬아슬하게 틀린 것을 "맞음"이라고 하는 비율 (낮을수록 좋아요).

    같은 연주자의 다른 구간 가운데 음이름 구성이 딱 하나만 다른 코드를 "쳐야 하는 코드"로 놓고,
    실제로 친 소리를 판정해요. 소리는 진짜 연주 그대로예요 (기대값만 바꾸는 "한 줄 틀린 것"과 달라요).

    → (쳐야 하는 음 하나를 빼먹은 것, 코드에 없는 음 하나를 더 친 것, 음 하나를 바꿔 친 것,
       한 줄이 안 울린 것) 을 "맞음"이라고 한 비율
    예: Am7 자리에서 Am / Am 자리에서 Am7 / C 자리에서 Am.
    """
    voicing: dict[tuple[int, frozenset], list[int]] = {}
    for it in items:
        voicing.setdefault((it["variant"], frozenset(m % 12 for m in it["own"])), it["own"])
    count = [0, 0, 0, 0]
    good = [0, 0, 0, 0]
    for it in items:
        a = frozenset(m % 12 for m in it["own"])
        for (variant, b), expected in voicing.items():
            if variant != it["variant"] or a == b:
                continue
            if a < b and len(b - a) == 1:
                kind = 0
            elif b < a and len(a - b) == 1:
                kind = 1
            elif len(a - b) == 1 and len(b - a) == 1:
                kind = 2
            else:
                continue
            count[kind] += 1
            good[kind] += verdict_of(it, expected) == "good"
        if it["ghost"] is not None:
            s, midi = it["ghost"]
            expected = [midi if k == s else m for k, m in enumerate(it["strings"])]
            count[3] += 1
            good[3] += verdict_of(it, [m for m in expected if m is not None]) == "good"
    return tuple(g / max(1, c) for g, c in zip(good, count))


def string_scores(items, p):
    """줄 진단이 얼마나 맞는지.

    → (울린 줄을 "울림"·"약함"으로, 그 가운데 "약함",
       안 울린 줄을 "안 울림"으로, 안 울린 줄을 "약함"으로,
       다른 프렛을 누른 줄을 방향까지 맞게)
    """
    ok = weak = total = ghost_silent = ghost_weak = ghost = slip_hit = slip = 0
    for it in items:
        for reading in diagnose(it["heard"], it["strings"], p):
            if reading is None:
                continue
            total += 1
            ok += reading[0] in ("ok", "weak")
            weak += reading[0] == "weak"
        if it["ghost"] is not None:
            s, midi = it["ghost"]
            expected = list(it["strings"])
            expected[s] = midi
            ghost += 1
            state = diagnose(it["heard"], expected, p)[s][0]
            ghost_silent += state == "silent"
            ghost_weak += state == "weak"
        if it["slip"] is not None:
            s, should, d = it["slip"]
            expected = list(it["strings"])
            expected[s] = should
            slip += 1
            slip_hit += diagnose(it["heard"], expected, p)[s] == ("wrong", d)
    return (
        ok / max(1, total),
        weak / max(1, total),
        ghost_silent / max(1, ghost),
        ghost_weak / max(1, ghost),
        slip_hit / max(1, slip),
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--name", required=True)
    ap.add_argument("--data", default=str(ROOT / "data" / "features.npz"))
    ap.add_argument("--train", action="store_true", help="없는 학습 결과는 지금 학습해요")
    ap.add_argument("--epochs", type=int, default=24)
    ap.add_argument("--context", type=int, default=1, help="학습할 때: 2면 바로 앞 조각도 같이 넣는 모델")
    ap.add_argument("--fixed", action="store_true", help="기준값을 고르지 않고 앱에 넣은 값으로 재요")
    ap.add_argument("--seed", type=int, default=0, help="학습할 때: 무작위 씨앗 (결과가 얼마나 흔들리는지 볼 때)")
    ap.add_argument("--hidden", type=int, default=256, help="학습할 때: 가운데 층의 크기")
    args = ap.parse_args()

    data = np.load(args.data)
    player = data["player"]
    variant = data["variant"] if "variant" in data.files else np.zeros(len(player), np.int8)
    folds = []
    for t in range(6):
        run = ROOT / "runs" / f"{args.name}-test{t}"
        if not (run / "best.pt").exists():
            if not args.train:
                sys.exit(f"{run}/best.pt 가 없어요. --train 을 붙여 주세요.")
            subprocess.run(
                [sys.executable, str(ROOT / "train.py"), "--data", args.data, "--name", run.name,
                 "--val-player", str((t + 1) % 6), "--test-player", str(t), "--epochs", str(args.epochs),
                 "--context", str(args.context), "--seed", str(args.seed), "--hidden", str(args.hidden)],
                check=True,
            )
        ckpt = torch.load(run / "best.pt", map_location="cpu")
        context = ckpt["config"].get("context", 1)
        model = NoteModel(ckpt["config"]["hidden"], 0.0, context)
        model.load_state_dict(ckpt["model"])
        model.eval()
        test = player == t
        with torch.no_grad():
            probs = torch.sigmoid(model(torch.from_numpy(with_context(data, context)[test]))).numpy()

        # 음 맞히기 (조건별). 규칙의 문턱값은 학습 연주자의 원본 녹음에서 골라요.
        train = (player != t) & (player != (t + 1) % 6) & (variant == 0)
        base_train = spectrum_as_notes(data["x"][train])
        taus = np.linspace(0.02, 0.6, 30)
        tau = max(taus, key=lambda v: note_scores(base_train >= v, data["y"][train])["f1"])
        base = spectrum_as_notes(data["x"][test])
        y = data["y"][test]
        cond = np.array([condition_of(int(v)) for v in variant[test]])
        notes = {}
        for c in range(3):
            rows = cond == c
            if rows.any():
                notes[c] = (
                    note_scores(base[rows] >= tau, y[rows])["f1"],
                    note_scores(probs[rows] >= 0.5, y[rows])["f1"],
                )
        folds.append({"items": collect(data, probs, test), "notes": notes})
        print(f"연주자 {t}: 구간 {len(folds[-1]['items'])}개", flush=True)

    def per_fold(fn):
        return np.array([fn(f) for f in folds])

    def cond_items(f, c):
        return [it for it in f["items"] if it["cond"] == c]

    def rules_of(it, expected):
        return rule_verdict(it["chroma"], {m % 12 for m in expected})

    def model_of(p):
        return lambda it, expected: model_verdict(it["heard"], expected, p)

    def fused_of(p):
        return lambda it, expected: fused_verdict(model_verdict(it["heard"], expected, p), rules_of(it, expected))

    # 기준값 고르기: 시험 연주자를 뺀 다섯 명의 "원본" 균형 정확도 평균이 가장 높은 것
    table = np.array([[chord_scores(cond_items(f, 0), model_of(p))[3] for f in folds] for p in GRID])
    chosen = []
    for t in range(6):
        others = [j for j in range(6) if j != t]
        chosen.append(GRID[int(table[:, others].mean(axis=1).argmax())])
    overall = GRID[int(table.mean(axis=1).argmax())]
    if args.fixed:
        # 앱에 넣은 값 그대로 재요 (고르지 않아요).
        chosen = [APP_JUDGE] * 6

    order = table.mean(axis=1).argsort()[::-1][:8]
    print("\n기준값별 균형 정확도 (원본, 위에서 8개):")
    for k in order:
        print("  ", tuple(GRID[int(k)].values()), f"{table[k].mean():.3f}")

    def fmt(values):
        return f"{values.mean():.3f} ± {values.std():.3f}"

    report = {"name": args.name, "data": args.data, "chosen_per_fold": chosen, "chosen_overall": overall, "conditions": {}}
    present = [c for c in range(3) if all(c in f["notes"] for f in folds)]
    for c in present:
        print(f"\n## {CONDITIONS[c]}\n")
        r = {}
        rules_f1 = per_fold(lambda f: f["notes"][c][0])
        model_f1 = per_fold(lambda f: f["notes"][c][1])
        print(f"음 맞히기 F1: 규칙 {fmt(rules_f1)} → 모델 {fmt(model_f1)}")
        r["note_f1"] = {"rules": rules_f1.tolist(), "model": model_f1.tolist()}
        print("\n| 코드 확인 | 맞게 친 것을 '맞음' | 다른 코드를 '맞음' 아님 | 한 줄 틀린 것을 '맞음' 아님 | 균형 정확도 | 연주자별 |")
        print("| --- | --- | --- | --- | --- | --- |")
        rows = [
            ("규칙 (기준선)", lambda t: rules_of),
            ("모델, 예전 기준값", lambda t: model_of(OLD)),
            ("모델, 새 기준값", lambda t: model_of(chosen[t])),
            ("규칙+모델, 새 기준값", lambda t: fused_of(chosen[t])),
            ("모델, 앱에 넣은 값", lambda t: model_of(APP_JUDGE)),
        ]
        r["chord"] = {}
        for label, make in rows:
            scores = np.array([chord_scores(cond_items(f, c), make(t)) for t, f in enumerate(folds)])
            print(
                f"| {label} | {scores[:, 0].mean():.3f} | {scores[:, 1].mean():.3f} | {scores[:, 2].mean():.3f} "
                f"| {fmt(scores[:, 3])} | {' '.join(f'{v:.2f}' for v in scores[:, 3])} |"
            )
            r["chord"][label] = scores.tolist()
        unsure = np.array([unsure_scores(cond_items(f, c), model_of(APP_JUDGE)) for f in folds])
        print(
            "\n'판정 못 함'으로 빠지는 비율 (모델, 앱에 넣은 값): "
            f"맞게 친 것 {unsure[:, 0].mean():.3f}, 다른 코드 {unsure[:, 1].mean():.3f}, "
            f"한 줄 틀린 것 {unsure[:, 2].mean():.3f}"
        )
        r["unsure"] = unsure.tolist()
        # 아슬아슬하게 틀린 것: 기준값을 느슨하게 하면 "맞음"은 잘 나오지만 이쪽이 나빠져요.
        print("\n| 아슬아슬하게 틀린 것을 '맞음'이라고 한 비율 | 맞게 친 것을 '맞음' | 음 하나 빼먹음 | 음 하나 더 침 | 음 하나 바꿔 침 | 한 줄 안 울림 |")
        print("| --- | --- | --- | --- | --- | --- |")
        r["near"] = {}
        picks = [("규칙 (기준선)", rules_of), ("모델, 예전 기준값", model_of(OLD)), ("모델, 앱에 넣은 값", model_of(APP_JUDGE))]
        picks += [(f"모델 {tuple(p.values())}", model_of(p)) for p in NEAR_GRID]
        for label, verdict in picks:
            accept = np.array([chord_scores(cond_items(f, c), verdict)[0] for f in folds])
            near = np.array([near_scores(cond_items(f, c), verdict) for f in folds])
            print(f"| {label} | {accept.mean():.3f} | " + " | ".join(f"{near[:, k].mean():.3f}" for k in range(4)) + " |")
            r["near"][label] = {"accept": accept.tolist(), "near": near.tolist()}
        print("\n| 줄 진단 | 울린 줄을 '울림'·'약함' | (그중 '약함') | 안 울린 줄을 '안 울림' | 안 울린 줄을 '약함' | 다른 프렛을 방향까지 |")
        print("| --- | --- | --- | --- | --- | --- |")
        r["strings"] = {}
        for label, pick in (("예전 기준값", lambda t: OLD), ("새 기준값", lambda t: chosen[t])):
            scores = np.array([string_scores(cond_items(f, c), pick(t)) for t, f in enumerate(folds)])
            print(f"| {label} | " + " | ".join(fmt(scores[:, k]) for k in range(5)) + " |")
            r["strings"][label] = scores.tolist()
        report["conditions"][CONDITIONS[c]] = r

    print("\n연주자별로 고른 기준값:", [tuple(p.values()) for p in chosen])
    print("여섯 명 모두로 고른 기준값 (앱에 넣을 값):", overall)
    out = ROOT / "runs" / f"{args.name}-crossval.json"
    out.write_text(json.dumps(report, indent=2, ensure_ascii=False))
    print(f"저장: {out}")


if __name__ == "__main__":
    main()
