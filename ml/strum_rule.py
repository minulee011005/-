"""지금 앱의 규칙 방식(OnsetDetector)이 찾은 시각을, 학습 모델과 똑같은 방법으로 채점해요.

    dart run tool/eval_onsets.dart ml/data/onsets.csv --dump=찾은것.csv   # 저장소 맨 위에서
    python strum_rule.py 찾은것.csv

연주자마다 따로 재서 strum_train.py 의 결과(연주자 하나씩 시험)와 나란히 볼 수 있어요.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

from strum_train import delay_of, f1, load, match


def main():
    found = {}
    for line in Path(sys.argv[1]).read_text().splitlines():
        path, times = line.split(";")
        found[Path(path).stem.removesuffix("_mic")] = np.array([float(v) for v in times.split()])
    _, recordings = load()
    rows = []
    for player in range(6):
        rs = [r for r in recordings if r["player"] == player]
        fs = [found[r["name"]] for r in rs]
        delay = delay_of(rs, fs)
        truth = hit = count = big = big_hit = 0
        for r, f in zip(rs, fs):
            pairs = match(r["onsets"][:, 0], f, delay)
            truth += len(pairs)
            hit += int((pairs >= 0).sum())
            count += len(f)
            wide = r["onsets"][:, 1] >= 3
            big += int(wide.sum())
            big_hit += int((pairs[wide] >= 0).sum())
        s = dict(recall=hit / truth, precision=hit / count)
        rows.append((player, s["recall"], s["precision"], f1(s), big_hit / big))
        print(f"연주자 {player}: 찾음 {s['recall']:.4f}, 정확 {s['precision']:.4f}, F1 {f1(s):.4f}, 3줄 넘게 {big_hit / big:.4f}")
    a = np.array(rows)
    print(
        f"평균: 찾음 {a[:, 1].mean():.4f}, 정확 {a[:, 2].mean():.4f}, "
        f"F1 {a[:, 3].mean():.4f} (가장 낮은 연주자 {a[:, 3].min():.4f}, 가장 높은 {a[:, 3].max():.4f}), 3줄 넘게 {a[:, 4].mean():.4f}"
    )


if __name__ == "__main__":
    main()
