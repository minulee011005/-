"""스트로크 모델 (친 순간 + 방향)을 연주자별로 나눠 학습하고 재요.

    python strum_data.py                      # 먼저 자료 만들기
    python strum_train.py                     # 여섯 번 나눠서 (연주자 하나씩 시험용으로 빼고)
    python strum_train.py --folds 0 --epochs 3   # 짧게 돌려 보기

한 번에: 연주자 넷으로 학습, 하나로 멈출 때와 기준값 고르기, 남은 하나로 시험.
결과는 runs/strum-이름.json 에 남겨요.

재는 것 (tool/eval_onsets.dart 와 같은 방식):
- 실제로 친 것을 얼마나 찾는지 (±0.07초 안, 전체 가운데값만큼 늦는 것은 빼고)
- 찾은 것 가운데 실제로 친 것이 얼마인지
- 방향을 아는 스트로크에서 다운/업을 맞힌 비율
"""

from __future__ import annotations

import argparse
import json
import time
from pathlib import Path

import numpy as np
import torch
from torch import nn

from strum_data import BANDS, DATA, STYLES

ROOT = Path(__file__).parent
PAST, FUTURE = 16, 8  # 앞 0.08초, 뒤 0.04초를 같이 봐요
CONTEXT = PAST + FUTURE + 1
FLOOR_DB = 50.0
MATCH = 0.07
REFRACTORY = 0.09
LOG_TO_DB = 10 / np.log(10)


class StrumModel(nn.Module):
    """kind: mlp (조각을 한 줄로 펴서), cnn (시간 쪽으로 훑는 작은 합성곱)."""

    def __init__(self, hidden: int = 128, kind: str = "mlp", bands: int = BANDS, channels: int = 32):
        super().__init__()
        self.kind, self.bands = kind, bands
        if kind == "cnn":
            self.conv = nn.Sequential(
                nn.Conv1d(bands, channels, 5, padding=2),
                nn.ReLU(),
                nn.Conv1d(channels, channels, 5, padding=2),
                nn.ReLU(),
            )
            first = channels * CONTEXT + 1
        else:
            first = CONTEXT * bands + 1
        self.body = nn.Sequential(
            nn.Linear(first, hidden),
            nn.ReLU(),
            nn.Linear(hidden, hidden // 2),
            nn.ReLU(),
        )
        self.onset = nn.Linear(hidden // 2, 1)
        self.direction = nn.Linear(hidden // 2, 1)

    def forward(self, x):
        if self.kind == "cnn":
            shape, level = x[:, :-1], x[:, -1:]
            grid = shape.reshape(len(x), CONTEXT, self.bands).transpose(1, 2)
            x = torch.cat([self.conv(grid).flatten(1), level], dim=1)
        h = self.body(x)
        return self.onset(h).squeeze(-1), self.direction(h).squeeze(-1)


def windows(energy: torch.Tensor, index: torch.Tensor) -> torch.Tensor:
    """[index]번 구간을 가운데로 하는 조각들. 가장 큰 값을 0으로 맞춰 크기와 무관하게 해요."""
    offsets = torch.arange(-PAST, FUTURE + 1, device=energy.device)
    rows = (index[:, None] + offsets[None, :]).clamp(0, len(energy) - 1)
    w = energy[rows] * LOG_TO_DB  # [n, CONTEXT, BANDS] dB
    top = w.amax(dim=(1, 2), keepdim=True)
    shape = ((w - top).clamp(min=-FLOOR_DB) / FLOOR_DB + 1).flatten(1)
    level = ((top.flatten(1) + 80) / 80).clamp(0, 1)
    return torch.cat([shape, level], dim=1)


def load(name: str = "strum.npz"):
    d = np.load(DATA / name)
    starts = np.concatenate([[0], np.cumsum(d["lengths"])])
    onset_starts = np.concatenate([[0], np.cumsum(d["counts"])])
    recordings = []
    for i in range(len(d["names"])):
        onsets = d["onsets"][onset_starts[i] : onset_starts[i + 1]]
        recordings.append(
            dict(
                name=str(d["names"][i]),
                player=int(d["players"][i]),
                style=str(d["styles"][i]),
                hop=float(d["hops"][i]),
                start=int(starts[i]),
                length=int(d["lengths"][i]),
                onsets=onsets,
            )
        )
    return d["energy"], recordings


def targets(recordings, total: int):
    """구간마다: 친 순간인지(가운데와 양옆 구간), 방향(1 다운, 0 업, -1 모름)."""
    onset = np.zeros(total, dtype=np.float32)
    direction = np.full(total, -1, dtype=np.int8)
    near = np.zeros(total, dtype=bool)
    for r in recordings:
        for at, _, way in r["onsets"]:
            k = int(round(at / r["hop"]))
            if not 0 <= k < r["length"]:
                continue
            g = r["start"] + k
            # 구간 길이가 달라도 같은 시간만큼: 친 순간은 ±0.005초, 둘레는 ±0.04초.
            wide, around = max(1, round(0.005 / r["hop"])), round(0.04 / r["hop"])
            lo, hi = max(r["start"], g - wide), min(r["start"] + r["length"] - 1, g + wide)
            onset[lo : hi + 1] = 1
            near[max(r["start"], g - around) : min(r["start"] + r["length"], g + around + 1)] = True
            if way != 0:
                direction[lo : hi + 1] = 1 if way > 0 else 0
    return onset, direction, near


def pick(prob: np.ndarray, hop: float, threshold: float) -> np.ndarray:
    """확률이 기준을 넘는 봉우리를 친 순간으로 골라요 (0.09초 안에 다시 잡지 않아요)."""
    out = []
    gap = int(round(REFRACTORY / hop))
    i = 1
    while i < len(prob) - 1:
        if prob[i] >= threshold and prob[i] >= prob[i - 1] and prob[i] >= prob[i + 1]:
            j = i + int(np.argmax(prob[i : i + 3]))
            out.append(j)
            i = j + gap
        else:
            i += 1
    return np.array(out, dtype=int)


def match(truth: np.ndarray, found: np.ndarray, delay: float):
    """→ truth마다 맞은 found의 자리 (없으면 -1). 가까운 것부터 하나씩 짝지어요."""
    out = np.full(len(truth), -1, dtype=int)
    if len(truth) == 0 or len(found) == 0:
        return out
    gap = np.abs(found[None, :] - delay - truth[:, None])
    pairs = np.argwhere(gap <= MATCH)
    order = np.argsort(gap[pairs[:, 0], pairs[:, 1]])
    used = set()
    for i, j in pairs[order]:
        if out[i] >= 0 or j in used:
            continue
        out[i] = j
        used.add(int(j))
    return out


def delay_of(recordings, found_by_recording) -> float:
    gaps = []
    for r, found in zip(recordings, found_by_recording):
        truth = r["onsets"][:, 0]
        for t in found:
            if len(truth):
                d = t - truth[np.argmin(np.abs(truth - t))]
                if abs(d) <= 0.1:
                    gaps.append(d)
    return float(np.median(gaps)) if gaps else 0.0


def score(recordings, probs, ways, threshold: float):
    """찾은 비율, 정확도, 방향 맞힌 비율을 갈래별·줄 수별로."""
    found_all = []
    for r, prob in zip(recordings, probs):
        found_all.append(pick(prob, r["hop"], threshold) * r["hop"])
    delay = delay_of(recordings, found_all)
    total = dict(truth=0, hit=0, found=0, within30=0, within50=0)
    by_size = {k: [0, 0] for k in ("1줄", "2줄", "3줄 넘게")}
    by_style: dict[str, list[int]] = {}
    way_all = [0, 0]
    way_by_style: dict[str, list[int]] = {}
    way_true = [0, 0]
    for r, found, way in zip(recordings, found_all, ways):
        truth = r["onsets"]
        pairs = match(truth[:, 0], found, delay)
        total["truth"] += len(truth)
        total["found"] += len(found)
        total["hit"] += int((pairs >= 0).sum())
        style = by_style.setdefault(r["style"], [0, 0, 0])
        style[0] += len(truth)
        style[1] += int((pairs >= 0).sum())
        style[2] += len(found)
        for (at, size, direction), j in zip(truth, pairs):
            key = "1줄" if size < 2 else ("2줄" if size < 3 else "3줄 넘게")
            by_size[key][0] += 1
            if direction != 0:
                # 실제 친 순간의 자리에서 본 방향 (찾기와 따로 보는 값).
                k = min(len(way) - 1, max(0, int(round((at + delay) / r["hop"]))))
                way_true[0] += 1
                way_true[1] += int((way[k] > 0) == (direction > 0))
            if j < 0:
                continue
            by_size[key][1] += 1
            error = abs(found[j] - delay - at)
            total["within30"] += int(error <= 0.03)
            total["within50"] += int(error <= 0.05)
            if direction != 0:
                k = min(len(way) - 1, int(round(found[j] / r["hop"])))
                right = int((way[k] > 0) == (direction > 0))
                way_all[0] += 1
                way_all[1] += right
                ws = way_by_style.setdefault(r["style"], [0, 0])
                ws[0] += 1
                ws[1] += right
    ratio = lambda a, b: round(a / b, 4) if b else None  # noqa: E731
    return dict(
        threshold=threshold,
        delay=round(delay, 4),
        recall=ratio(total["hit"], total["truth"]),
        precision=ratio(total["hit"], total["found"]),
        within30=ratio(total["within30"], total["hit"]),
        within50=ratio(total["within50"], total["hit"]),
        recall_by_size={k: ratio(v[1], v[0]) for k, v in by_size.items()},
        by_style={
            STYLES.get(k, k): dict(recall=ratio(v[1], v[0]), precision=ratio(v[1], v[2]))
            for k, v in sorted(by_style.items())
        },
        direction=ratio(way_all[1], way_all[0]),
        direction_count=way_all[0],
        direction_at_truth=ratio(way_true[1], way_true[0]),
        direction_by_style={STYLES.get(k, k): ratio(v[1], v[0]) for k, v in sorted(way_by_style.items())},
    )


def f1(s) -> float:
    if not s["recall"] or not s["precision"]:
        return 0.0
    return 2 * s["recall"] * s["precision"] / (s["recall"] + s["precision"])


@torch.no_grad()
def predict(model, energy, recordings, device):
    model.eval()
    probs, ways = [], []
    for r in recordings:
        index = torch.arange(r["start"], r["start"] + r["length"], device=device)
        on, way = [], []
        for part in index.split(65536):
            # 조각이 녹음 밖으로 나가지 않게 이 녹음 안에서만 잘라요.
            x = windows(energy[r["start"] : r["start"] + r["length"]], part - r["start"])
            a, b = model(x)
            on.append(torch.sigmoid(a))
            way.append(b)
        probs.append(torch.cat(on).cpu().numpy())
        ways.append(torch.cat(way).cpu().numpy())
    return probs, ways


def run_fold(fold, energy_np, recordings, args, device):
    test_player = fold
    valid_player = (fold + 1) % 6
    train = [r for r in recordings if r["player"] not in (test_player, valid_player)]
    valid = [r for r in recordings if r["player"] == valid_player]
    test = [r for r in recordings if r["player"] == test_player]
    onset, direction, near = targets(recordings, len(energy_np))
    energy = torch.from_numpy(energy_np).to(device)
    onset_t = torch.from_numpy(onset).to(device)
    direction_t = torch.from_numpy(direction.astype(np.int64)).to(device)

    # 녹음 경계를 넘지 않게, 녹음마다의 구간 번호를 모아요.
    def frames(rs):
        return np.concatenate([np.arange(r["start"] + PAST, r["start"] + r["length"] - FUTURE) for r in rs])

    train_frames = frames(train)
    positive = train_frames[onset[train_frames] > 0]
    close = train_frames[(onset[train_frames] == 0) & near[train_frames]]
    far = train_frames[(onset[train_frames] == 0) & ~near[train_frames]]
    torch.manual_seed(args.seed + fold)
    rng = np.random.default_rng(args.seed + fold)
    model = StrumModel(args.hidden, args.model, energy_np.shape[1]).to(device)
    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=1e-4)
    bce = nn.BCEWithLogitsLoss()
    best, best_state, best_threshold, since = -1.0, None, 0.5, 0
    for epoch in range(args.epochs):
        model.train()
        # 친 순간은 전부, 그 둘레는 전부, 먼 곳은 그만큼만 골라요.
        chosen = np.concatenate([positive, close, rng.choice(far, size=min(len(far), len(close)), replace=False)])
        rng.shuffle(chosen)
        losses = []
        for batch in np.array_split(chosen, max(1, len(chosen) // args.batch)):
            index = torch.from_numpy(batch).to(device)
            x = windows(energy, index)
            if args.noise > 0:
                x = x + args.noise * torch.randn_like(x)
            a, b = model(x)
            loss = bce(a, onset_t[index])
            known = direction_t[index] >= 0
            if known.any():
                loss = loss + args.way_weight * bce(b[known], direction_t[index][known].float())
            optimizer.zero_grad()
            loss.backward()
            optimizer.step()
            losses.append(loss.item())
        probs, ways = predict(model, energy, valid, device)
        scored = max((score(valid, probs, ways, t) for t in (0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.5, 0.6, 0.7, 0.8)), key=f1)
        now = f1(scored)
        print(
            f"  fold {fold} epoch {epoch + 1}: loss {np.mean(losses):.4f} "
            f"valid F1 {now:.4f} (기준 {scored['threshold']}, 찾음 {scored['recall']}, 정확 {scored['precision']}, 방향 {scored['direction']})",
            flush=True,
        )
        if now > best:
            best, best_threshold, since = now, scored["threshold"], 0
            best_state = {k: v.detach().clone() for k, v in model.state_dict().items()}
        else:
            since += 1
            if since >= args.patience:
                break
    model.load_state_dict(best_state)
    probs, ways = predict(model, energy, test, device)
    result = score(test, probs, ways, best_threshold)
    result["fold"] = fold
    result["valid_f1"] = round(best, 4)
    if args.save:
        torch.save(best_state, ROOT / "runs" / f"strum-{args.name}-fold{fold}.pt")
    return result


def main():
    global PAST, FUTURE, CONTEXT
    p = argparse.ArgumentParser()
    p.add_argument("--name", default="base")
    p.add_argument("--folds", default="0,1,2,3,4,5")
    p.add_argument("--epochs", type=int, default=30)
    p.add_argument("--patience", type=int, default=5)
    p.add_argument("--hidden", type=int, default=128)
    p.add_argument("--batch", type=int, default=2048)
    p.add_argument("--lr", type=float, default=1e-3)
    p.add_argument("--noise", type=float, default=0.02)
    p.add_argument("--way-weight", type=float, default=0.5)
    p.add_argument("--seed", type=int, default=0)
    p.add_argument("--save", action="store_true")
    p.add_argument("--model", default="mlp", choices=("mlp", "cnn"))
    p.add_argument("--past", type=int, default=PAST)
    p.add_argument("--future", type=int, default=FUTURE)
    p.add_argument("--data", default="strum.npz")
    p.add_argument("--device", default="mps" if torch.backends.mps.is_available() else "cpu")
    args = p.parse_args()
    device = torch.device(args.device)
    PAST, FUTURE = args.past, args.future
    CONTEXT = PAST + FUTURE + 1
    energy, recordings = load(args.data)
    started = time.time()
    results = []
    for fold in (int(f) for f in args.folds.split(",")):
        result = run_fold(fold, energy, recordings, args, device)
        results.append(result)
        print(json.dumps(result, ensure_ascii=False), flush=True)
    mean = lambda key: round(float(np.mean([r[key] for r in results if r[key] is not None])), 4)  # noqa: E731
    summary = dict(
        name=args.name,
        args=vars(args),
        seconds=round(time.time() - started),
        recall=mean("recall"),
        precision=mean("precision"),
        within30=mean("within30"),
        direction=mean("direction"),
        direction_at_truth=mean("direction_at_truth"),
        folds=results,
    )
    (ROOT / "runs" / f"strum-{args.name}.json").write_text(json.dumps(summary, ensure_ascii=False, indent=1))
    print(
        f"평균: 찾음 {summary['recall']}, 정확 {summary['precision']}, ±30ms {summary['within30']}, "
        f"방향 {summary['direction']} (실제 친 자리에서 {summary['direction_at_truth']}), {summary['seconds']}초"
    )
    f1s = [f1(r) for r in results]
    print(
        f"F1 평균 {np.mean(f1s):.4f} (가장 낮은 연주자 {min(f1s):.4f}, 가장 높은 {max(f1s):.4f}), "
        f"3줄 넘게 찾음 {np.mean([r['recall_by_size']['3줄 넘게'] for r in results]):.4f}"
    )


if __name__ == "__main__":
    main()
