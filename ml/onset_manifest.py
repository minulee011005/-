"""GuitarSet 반주 녹음에서 "친 순간"과 박자 시각을 뽑아서, tool/eval_onsets.dart 가 읽는 목록을 만들어요.

GuitarSet 은 메트로놈(반주)에 맞춰 녹음했고, 줄마다 음이 시작한 시각과 박의 시각이 적혀 있어요.
그래서 앱의 "친 순간 찾기"와 박자 판정을 실제 기타 녹음으로 잴 수 있어요.

    python onset_manifest.py > data/onsets.csv
    cd .. && dart run tool/eval_onsets.dart ml/data/onsets.csv

한 줄:  묶음(연주 방식);소리 파일;빠르기;박 시각들;친 순간들;친 순간마다 울린 줄 수;코드가 바뀌는 시각들
       (여러 값은 띄어쓰기로 나눠요)
친 순간: 여러 줄을 쓸어내리면 줄마다 시작 시각이 조금씩 달라요. 0.05초 안에 이어진 음들은
한 번 친 것으로 묶고, 그 가운데 가장 이른 시각을 써요.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

from dataset import DATA, read_notes

STRUM_GAP = 0.05
STYLES = {"BN": "보사노바", "Funk": "펑크", "Jazz": "재즈", "Rock": "록", "SS": "싱어송라이터"}


def strums(notes) -> list[tuple[float, int]]:
    """→ [(친 순간, 그때 같이 시작한 음의 수)]"""
    out: list[list[float]] = []
    for start in sorted(n[1] for n in notes):
        if out and start - out[-1][-1] <= STRUM_GAP:
            out[-1].append(start)
        else:
            out.append([start])
    return [(group[0], len(group)) for group in out]


def main():
    kind = sys.argv[1] if len(sys.argv) > 1 else "comp"
    for jams in sorted((DATA / "annotation").glob(f"*_{kind}.jams")):
        wav = DATA / "audio" / f"{jams.stem}_mic.wav"
        if not wav.exists():
            continue
        doc = json.loads(jams.read_text())
        beats = [
            float(d["time"])
            for ann in doc["annotations"]
            if ann["namespace"] == "beat_position"
            for d in ann["data"]
        ]
        tempo = next(
            float(d["value"]) for ann in doc["annotations"] if ann["namespace"] == "tempo" for d in ann["data"]
        )
        chords = next(ann["data"] for ann in doc["annotations"] if ann["namespace"] == "chord")
        changes = [
            float(now["time"]) for before, now in zip(chords, chords[1:]) if now["value"] != before["value"]
        ]
        style = jams.stem.split("_")[1].split("-")[0].rstrip("0123456789")
        hits = strums(read_notes(jams))
        print(
            ";".join(
                [
                    STYLES.get(style, style),
                    str(wav),
                    f"{tempo:g}",
                    " ".join(f"{b:.4f}" for b in beats),
                    " ".join(f"{t:.4f}" for t, _ in hits),
                    " ".join(str(n) for _, n in hits),
                    " ".join(f"{t:.4f}" for t in changes),
                ]
            )
        )


if __name__ == "__main__":
    main()
