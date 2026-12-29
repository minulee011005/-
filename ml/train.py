"""음 인식 모델 학습.

    python train.py                       # 전체 학습
    python train.py --epochs 2 --name smoke --max-frames 20000   # 짧게 시험

학습 과정(loss, 정확도, learning rate, GPU 사용량)은 trackio 로 기록해요.
기록은 이 컴퓨터의 runs/trackio 에만 저장되고, 밖으로 올라가지 않아요.
그래프 보기:  TRACKIO_DIR=runs/trackio trackio show --project yeojurinno-note-model
"""

from __future__ import annotations

import argparse
import json
import math
import os
import time
from pathlib import Path

ROOT = Path(__file__).parent
os.environ.setdefault("TRACKIO_DIR", str(ROOT / "runs" / "trackio"))

import numpy as np  # noqa: E402
import torch  # noqa: E402
import trackio  # noqa: E402
from torch import nn  # noqa: E402

from features import SIZE  # noqa: E402
from model import NoteModel, with_context  # noqa: E402
from sysmon import gpu_stats  # noqa: E402

PROJECT = "yeojurinno-note-model"


def counts(logits: torch.Tensor, y: torch.Tensor, threshold: float = 0.5):
    """맞힌 음, 잘못 짚은 음, 놓친 음의 개수."""
    pred = torch.sigmoid(logits) >= threshold
    truth = y >= 0.5
    tp = (pred & truth).sum().item()
    fp = (pred & ~truth).sum().item()
    fn = (~pred & truth).sum().item()
    return tp, fp, fn


def scores(tp: float, fp: float, fn: float) -> dict[str, float]:
    precision = tp / (tp + fp) if tp + fp else 0.0
    recall = tp / (tp + fn) if tp + fn else 0.0
    f1 = 2 * precision * recall / (precision + recall) if precision + recall else 0.0
    # 여러 음을 동시에 맞히는 문제에서 흔히 쓰는 정확도: 맞힌 음 / (맞힌 + 잘못 짚은 + 놓친)
    accuracy = tp / (tp + fp + fn) if tp + fp + fn else 0.0
    return {"precision": precision, "recall": recall, "f1": f1, "accuracy": accuracy}


@torch.no_grad()
def evaluate(model: nn.Module, x: torch.Tensor, y: torch.Tensor, loss_fn) -> dict[str, float]:
    model.eval()
    tp = fp = fn = 0
    loss = 0.0
    for i in range(0, len(x), 4096):
        logits = model(x[i : i + 4096])
        loss += loss_fn(logits, y[i : i + 4096]).item() * len(logits)
        a, b, c = counts(logits, y[i : i + 4096])
        tp, fp, fn = tp + a, fp + b, fn + c
    return {"loss": loss / max(1, len(x)), **scores(tp, fp, fn)}


def augment(x: torch.Tensor, amount: float) -> torch.Tensor:
    """기타·마이크마다 음색이 다른 것을 흉내 내려고, 칸마다 세기를 조금씩 흔들어요."""
    if amount <= 0:
        return x
    x = x * torch.exp(torch.randn_like(x) * amount)
    return x / x.sum(dim=1, keepdim=True).clamp_min(1e-9)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--data", default=str(ROOT / "data" / "features.npz"))
    p.add_argument("--name", default=time.strftime("run-%m%d-%H%M"))
    p.add_argument("--epochs", type=int, default=60)
    p.add_argument("--batch", type=int, default=512)
    p.add_argument("--lr", type=float, default=2e-3)
    p.add_argument("--weight-decay", type=float, default=1e-4)
    p.add_argument("--hidden", type=int, default=256)
    p.add_argument("--dropout", type=float, default=0.1)
    p.add_argument("--augment", type=float, default=0.3)
    p.add_argument("--val-player", type=int, default=4)
    p.add_argument("--test-player", type=int, default=5)
    p.add_argument("--context", type=int, default=1, help="2면 바로 앞 조각도 같이 넣어요")
    p.add_argument("--max-frames", type=int, default=0, help="시험용: 학습 조각 수를 줄여요")
    p.add_argument("--log-every", type=int, default=20)
    p.add_argument("--seed", type=int, default=0)
    p.add_argument("--device", default="auto")
    args = p.parse_args()

    torch.manual_seed(args.seed)
    np.random.seed(args.seed)
    device = (
        ("cuda" if torch.cuda.is_available() else "mps" if torch.backends.mps.is_available() else "cpu")
        if args.device == "auto"
        else args.device
    )

    # 연주자 6명 가운데 한 명은 검증, 한 명은 최종 시험에만 써요 (처음 듣는 사람의 연주로 평가).
    data = np.load(args.data)
    player = data["player"]
    train_mask = (player != args.val_player) & (player != args.test_player)
    val_mask = player == args.val_player
    if "variant" in data.files:
        # 바꾼 소리(dataset.py --augment)는 학습에만 써요. 검증은 원본 녹음으로만 해요.
        val_mask &= data["variant"] == 0
    inputs = with_context(data, args.context)
    x_train = torch.from_numpy(inputs[train_mask])
    y_train = torch.from_numpy(data["y"][train_mask])
    if args.max_frames:
        keep = torch.randperm(len(x_train))[: args.max_frames]
        x_train, y_train = x_train[keep], y_train[keep]
    x_train, y_train = x_train.to(device), y_train.to(device)
    x_val = torch.from_numpy(inputs[val_mask]).to(device)
    y_val = torch.from_numpy(data["y"][val_mask]).to(device)

    model = NoteModel(args.hidden, args.dropout, args.context).to(device)
    loss_fn = nn.BCEWithLogitsLoss()
    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=args.weight_decay)
    steps_per_epoch = math.ceil(len(x_train) / args.batch)
    total_steps = args.epochs * steps_per_epoch
    warmup = min(200, total_steps // 10)
    scheduler = torch.optim.lr_scheduler.LambdaLR(
        optimizer,
        lambda s: (s + 1) / warmup
        if s < warmup
        else 0.5 * (1 + math.cos(math.pi * (s - warmup) / max(1, total_steps - warmup))),
    )

    out_dir = ROOT / "runs" / args.name
    out_dir.mkdir(parents=True, exist_ok=True)
    config = {
        **vars(args),
        "device": device,
        "train_frames": len(x_train),
        "val_frames": len(x_val),
        "parameters": sum(p.numel() for p in model.parameters()),
    }
    trackio.init(project=PROJECT, name=args.name, config=config, auto_log_gpu=True, gpu_log_interval=2.0)
    print(f"학습 조각 {len(x_train)}개, 검증 조각 {len(x_val)}개, 장치 {device}, 총 {total_steps}걸음")

    step = 0
    best = {"f1": -1.0}
    for epoch in range(args.epochs):
        model.train()
        order = torch.randperm(len(x_train), device=device)
        tp = fp = fn = 0
        running = 0.0
        seen = 0
        for i in range(0, len(order), args.batch):
            idx = order[i : i + args.batch]
            # 조각마다 따로 흔들어요 (이어 붙인 앞 조각과 지금 조각을 각각).
            x = torch.cat([augment(part, args.augment) for part in x_train[idx].split(SIZE, dim=1)], dim=1)
            y = y_train[idx]
            logits = model(x)
            loss = loss_fn(logits, y)
            optimizer.zero_grad(set_to_none=True)
            loss.backward()
            optimizer.step()
            scheduler.step()
            step += 1

            a, b, c = counts(logits.detach(), y)
            tp, fp, fn = tp + a, fp + b, fn + c
            running += loss.item()
            seen += 1
            if step % args.log_every == 0:
                train = scores(tp, fp, fn)
                trackio.log(
                    {
                        "train/loss": running / seen,
                        "train/accuracy": train["accuracy"],
                        "train/f1": train["f1"],
                        "train/learning_rate": scheduler.get_last_lr()[0],
                        "epoch": epoch + i / len(order),
                        **gpu_stats(),
                    },
                    step=step,
                )
                tp = fp = fn = 0
                running = 0.0
                seen = 0

        val = evaluate(model, x_val, y_val, loss_fn)
        trackio.log({f"val/{k}": v for k, v in val.items()} | {"epoch": epoch + 1}, step=step)
        marker = ""
        if val["f1"] > best["f1"]:
            best = {**val, "epoch": epoch + 1}
            torch.save({"model": model.state_dict(), "config": config, "val": val}, out_dir / "best.pt")
            marker = "  ← 가장 좋음"
        print(
            f"{epoch + 1:3d}/{args.epochs}  val loss {val['loss']:.4f}  "
            f"정확도 {val['accuracy']:.3f}  F1 {val['f1']:.3f}{marker}",
            flush=True,
        )

    (out_dir / "metrics.json").write_text(json.dumps({"best_val": best, "config": config}, indent=2, default=str))
    trackio.finish()
    print(f"끝. 가장 좋은 검증 F1 {best['f1']:.3f} ({best['epoch']}번째). 저장: {out_dir / 'best.pt'}")


if __name__ == "__main__":
    main()
