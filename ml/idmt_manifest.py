"""공개 자료 IDMT-SMT-Guitar 의 코드 반주 녹음으로, tool/eval_segments.dart 가 읽는 목록을 만들어요.

이 자료는 GuitarSet 과 다른 사람이 다른 기타로 녹음한 거예요. 학습에는 쓰지 않고 시험에만 써요.
    https://zenodo.org/records/7544110 (CC BY-NC-ND 4.0: 비상업, 고쳐서 다시 나누면 안 돼요)
    data/idmt/unpacked/IDMT-SMT-GUITAR_V2/dataset4/<기타>/<slow|fast>/<장르>/audio/*.wav
                                                   .../annotation/chords/*.csv   "시각,마디.박[:코드]"

    python idmt_manifest.py > data/idmt/segments.csv
    cd .. && dart run tool/eval_segments.dart ml/data/idmt/segments.csv

기타 네 가지: acoustic_mic (통기타를 마이크로), acoustic_pickup (통기타의 픽업으로),
            Career SG, Ibanez 2820 (전기 기타).
장조·단조·7·m7·maj7 코드와 그 자리바꿈만 넣어요 (앱의 악보에 나오는 코드들).
"13", "79" 처럼 뜻이 분명하지 않은 표기와 파워 코드(5)는 빼요.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).parent / "data" / "idmt" / "unpacked" / "IDMT-SMT-GUITAR_V2" / "dataset4"
GROUPS = {
    "acoustic_mic": "통기타 (마이크)",
    "acoustic_pickup": "통기타 (픽업)",
    "Career SG": "전기 기타 1",
    "Ibanez 2820": "전기 기타 2",
}
QUALITY = {"": "", "min": "m", "7": "7", "min7": "m7", "maj7": "maj7"}
SHARP = {"Db": "C#", "Gb": "F#"}  # 앱의 운지 사전이 쓰는 이름으로


def app_name(label: str) -> str | None:
    """IDMT 의 코드 이름 → 앱의 코드 이름. 다루지 않는 코드는 None."""
    m = re.fullmatch(r"([A-G][b#]?)([a-z0-9]*)(?:/([A-G][b#]?))?", label)
    if not m or m[2] not in QUALITY:
        return None
    root, bass = SHARP.get(m[1], m[1]), m[3]
    name = root + QUALITY[m[2]]
    return f"{name}/{SHARP.get(bass, bass)}" if bass else name


def main():
    if not ROOT.exists():
        sys.exit(f"{ROOT} 가 없어요. 맨 위 설명의 자료를 받아서 풀어 주세요.")
    kept = skipped = 0
    for csv in sorted(ROOT.rglob("annotation/chords/*.csv")):
        guitar = csv.relative_to(ROOT).parts[0]
        wav = csv.parents[2] / "audio" / (csv.stem + ".wav")
        if guitar not in GROUPS or not wav.exists():
            continue
        rows = []
        for line in csv.read_text(errors="replace").splitlines():
            time, _, rest = line.strip().partition(",")
            if not rest:
                continue
            _, _, label = rest.partition(":")
            rows.append((float(time), label.strip()))
        # 코드가 적힌 박부터, 다음에 코드(또는 NC)가 적힌 박까지가 한 구간이에요.
        marks = [(t, label) for t, label in rows if label]
        for (start, label), (end, _) in zip(marks, marks[1:]):
            if label == "NC":
                continue
            name = app_name(label)
            if name is None:
                skipped += 1
                continue
            kept += 1
            print(f"{GROUPS[guitar]},{wav},{start:.3f},{end:.3f},{name}")
    print(f"구간 {kept}개, 뺀 것 {skipped}개", file=sys.stderr)


if __name__ == "__main__":
    main()
