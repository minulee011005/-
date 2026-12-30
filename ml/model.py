"""지금 울리는 음들을 맞히는 작은 모델.

입력: 음별 세기 57칸 (features.note_spectrum). context 가 2면 바로 앞 조각(0.09초 전)의
      57칸을 앞에 이어 붙인 114칸을 받아요 (소리가 어떻게 변하는지도 같이 보려고).
출력: 기타 음 45개(E2~C6) 각각이 지금 울리고 있을 확률

앱에서는 이 모델을 Dart로 직접 계산해요 (lib/practice/model/note_model.dart).
층을 바꾸면 export.py 와 그 Dart 코드도 같이 바꿔야 해요.
"""

import torch
from torch import nn

from dataset import OUT_SIZE
from features import SIZE


class NoteModel(nn.Module):
    def __init__(self, hidden: int = 256, dropout: float = 0.1, context: int = 1):
        super().__init__()
        self.context = context
        self.net = nn.Sequential(
            nn.Linear(SIZE * context, hidden),
            nn.ReLU(),
            nn.Dropout(dropout),
            nn.Linear(hidden, hidden),
            nn.ReLU(),
            nn.Dropout(dropout),
            nn.Linear(hidden, OUT_SIZE),
        )

    def forward(self, notes: torch.Tensor) -> torch.Tensor:
        # 작은 값도 잘 보이게 제곱근을 씌워서 넣어요. 돌려주는 값은 확률이 되기 전의 점수예요.
        return self.net(torch.sqrt(notes))


def with_context(data, context: int = 1):
    """모델에 넣을 입력을 만들어요. context 가 2면 [바로 앞 조각, 지금 조각]을 이어 붙여요.

    data: dataset.py 가 만든 것 (x, file_index, 있으면 variant). 조각은 녹음 순서대로 들어 있어요.
    녹음의 첫 조각처럼 앞 조각이 없으면 지금 조각을 한 번 더 넣어요 (앱도 그렇게 해요).
    """
    import numpy as np

    x = data["x"]
    if context <= 1:
        return x
    if context != 2:
        raise ValueError("context 는 1 또는 2 만 돼요")
    files = data["file_index"]
    variant = data["variant"] if "variant" in getattr(data, "files", data) else np.zeros(len(x), np.int8)
    same = np.zeros(len(x), bool)
    same[1:] = (files[1:] == files[:-1]) & (variant[1:] == variant[:-1])
    prev = np.where(same[:, None], np.roll(x, 1, axis=0), x)
    return np.concatenate([prev, x], axis=1)
