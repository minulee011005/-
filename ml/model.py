"""지금 울리는 음들을 맞히는 작은 모델.

입력: 음별 세기 57칸 (features.note_spectrum)
출력: 기타 음 45개(E2~C6) 각각이 지금 울리고 있을 확률

앱에서는 이 모델을 Dart로 직접 계산해요 (lib/practice/model/note_model.dart).
층을 바꾸면 export.py 와 그 Dart 코드도 같이 바꿔야 해요.
"""

import torch
from torch import nn

from dataset import OUT_SIZE
from features import SIZE


class NoteModel(nn.Module):
    def __init__(self, hidden: int = 256, dropout: float = 0.1):
        super().__init__()
        self.net = nn.Sequential(
            nn.Linear(SIZE, hidden),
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
