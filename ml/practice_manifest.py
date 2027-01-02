"""실제 녹음을 앱의 연습 화면 코드에 통째로 흘려 넣어 볼 때 쓰는 목록을 만들어요.
(tool/eval_practice.dart 가 읽어요. 녹음마다 박 시각과 "어떤 코드를 몇 박" 목록.)

    python practice_manifest.py > data/practice.csv
    cd .. && PRACTICE_LIST=ml/data/practice.csv flutter test tool/eval_practice.dart

두 자료:
    guitarset  GuitarSet 반주 녹음 (통기타, 마이크). 앱의 모델이 이 연주자들로 학습했으니
               코드 판정 숫자는 후하게 나와요. 박자·코드 바꾸기·코치가 어떻게 말하는지 보는 용도.
    idmt       IDMT-SMT-Guitar dataset4 (다른 사람, 다른 기타 4대). 모델이 한 번도 못 본 소리.
               박 시각은 사람이 찍은 것이라 박자 판정은 믿기 어려워요. 코드 판정을 보는 용도.

한 줄:  자료;묶음1;묶음2;소리 파일;빠르기;박 시각들;칸들
    칸:  코드이름:박수  (띄어쓰기로 나눔). 앱이 다루지 않는 코드와 쉬는 곳은 N.C. 로 적어요.
"""

from __future__ import annotations

import json
import re
import sys

from dataset import DATA
from idmt_manifest import GROUPS, ROOT as IDMT_ROOT, app_name
from onset_manifest import STYLES

GS_QUALITY = {"maj": "", "min": "m", "7": "7", "hdim7": "m7b5"}


def guitarset():
    for jams in sorted((DATA / "annotation").glob("*_comp.jams")):
        wav = DATA / "audio" / f"{jams.stem}_mic.wav"
        if not wav.exists():
            continue
        doc = json.loads(jams.read_text())
        anns = doc["annotations"]
        beats = [float(d["time"]) for a in anns if a["namespace"] == "beat_position" for d in a["data"]]
        tempo = next(float(d["value"]) for a in anns if a["namespace"] == "tempo" for d in a["data"])
        chords = next(a["data"] for a in anns if a["namespace"] == "chord")
        steps = []
        for c in chords:
            root, _, quality = c["value"].partition(":")
            name = root + GS_QUALITY[quality] if quality in GS_QUALITY else "N.C."
            steps.append(f"{name}:{round(c['duration'] * tempo / 60)}")
        player, rest = jams.stem.split("_")[0], jams.stem.split("_")[1]
        style = STYLES.get(rest.split("-")[0].rstrip("0123456789"), rest)
        yield ["guitarset", f"연주자 {player}", style, str(wav), f"{tempo:g}", beats, steps]


def idmt():
    for csv in sorted(IDMT_ROOT.rglob("annotation/chords/*.csv")):
        parts = csv.relative_to(IDMT_ROOT).parts
        guitar, genre = parts[0], parts[2]
        wav = csv.parents[2] / "audio" / (csv.stem + ".wav")
        tempo = re.search(r"_(\d+)BPM", csv.stem)
        if guitar not in GROUPS or not wav.exists() or not tempo:
            continue
        rows = []
        for line in csv.read_text(errors="replace").splitlines():
            time, _, rest = line.strip().partition(",")
            # 맨 끝에는 박이 아닌 줄(마디 수, 박자표)이 붙어 있어요. 시각이 줄어들면 거기서 끝.
            if not re.fullmatch(r"\d+\.\d+(:.*)?", rest) or (rows and float(time) <= rows[-1][0]):
                break
            rows.append((float(time), rest.partition(":")[2].strip()))
        if len(rows) < 4:
            continue
        steps, label, count = [], "N.C.", 0
        for _, mark in rows:
            if mark:
                if count:
                    steps.append(f"{label}:{count}")
                label, count = ("N.C." if mark == "NC" else (app_name(mark) or "N.C.")), 0
            count += 1
        steps.append(f"{label}:{count}")
        yield ["idmt", GROUPS[guitar], genre, str(wav), tempo[1], [t for t, _ in rows], steps]


def main():
    which = sys.argv[1:] or ["guitarset", "idmt"]
    for source in which:
        for row in {"guitarset": guitarset, "idmt": idmt}[source]():
            row[5] = " ".join(f"{t:.4f}" for t in row[5])
            row[6] = " ".join(row[6])
            print(";".join(row))


if __name__ == "__main__":
    main()
