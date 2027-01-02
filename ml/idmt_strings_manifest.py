"""공개 자료 IDMT-SMT-Guitar 가운데 "어느 줄 몇 프렛을 쳤는지"까지 적힌 녹음으로,
tool/eval_strings.dart 가 읽는 목록을 만들어요. 시험에만 쓰고 학습에는 안 써요.

    dataset1/<기타>/            줄 하나, 프렛 하나씩 (전기 기타 4가지 설정 × 78음)
    dataset1/<기타> Chords/     바레 코드 (E·A 모양의 장조·단조, 0~10프렛), 줄마다 음이 적혀 있음
    dataset2/*_fret_0-20.wav   한 줄을 0~20프렛까지 차례로 (기타 3대)
    dataset2/*_muted5.wav      손바닥으로 줄을 누르고 친 소리 (팜 뮤트)

    python idmt_strings_manifest.py > data/idmt/strings.csv
    cd .. && dart run tool/eval_strings.dart ml/data/idmt/strings.csv

한 줄:
    note;기타;소리 파일;시작;끝;음(MIDI);줄(6=가장 굵은 줄);치는 법(PK 보통, MU 팜 뮤트)
    chord;기타;소리 파일;시작;끝;줄마다의 음 6개(6번 줄부터, 안 치는 줄은 -1);이름
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).parent / "data" / "idmt" / "unpacked" / "IDMT-SMT-GUITAR_V2"


def events(xml: Path):
    text = xml.read_text(errors="replace")
    out = []
    for block in re.findall(r"<event>(.*?)</event>", text, re.S):
        get = lambda tag: re.search(rf"<{tag}>\s*([^<]*?)\s*</{tag}>", block)  # noqa: E731
        out.append(
            {
                "pitch": int(float(get("pitch")[1])),
                "onset": float(get("onsetSec")[1]),
                "offset": float(get("offsetSec")[1]),
                "string": 7 - int(get("stringNumber")[1]),  # 자료는 1이 가장 굵은 줄, 앱은 6
                "style": get("excitationStyle")[1],
            }
        )
    return sorted(out, key=lambda e: e["onset"])


def main():
    if not ROOT.exists():
        sys.exit(f"{ROOT} 가 없어요.")
    for folder in sorted((ROOT / "dataset1").iterdir()):
        if not folder.is_dir():
            continue
        for xml in sorted((folder / "annotation").glob("*.xml")):
            wav = folder / "audio" / (xml.stem + ".wav")
            notes = events(xml)
            if not wav.exists() or not notes:
                continue
            if folder.name.endswith("Chords"):
                frets = [-1] * 6
                for e in notes:
                    frets[6 - e["string"]] = e["pitch"]
                start, end = notes[0]["onset"], max(e["offset"] for e in notes)
                group = folder.name.removesuffix(" Chords")
                print(f"chord;{group};{wav};{start:.3f};{end:.3f};{' '.join(map(str, frets))};{xml.stem}")
            else:
                e = notes[0]
                print(f"note;{folder.name};{wav};{e['onset']:.3f};{e['offset']:.3f};{e['pitch']};{e['string']};{e['style']}")
    names = {"AR": "Aristides 010", "FS": "Fender Strat", "LP": "Les Paul"}
    for xml in sorted((ROOT / "dataset2" / "annotation").glob("*.xml")):
        if not (xml.stem.endswith("fret_0-20") or xml.stem.endswith("muted5")):
            continue
        wav = ROOT / "dataset2" / "audio" / (xml.stem + ".wav")
        notes = events(xml)
        for e, after in zip(notes, notes[1:] + [None]):
            end = min(e["offset"], after["onset"]) if after else e["offset"]
            group = names.get(xml.stem[:2], xml.stem[:2])
            print(f"note;{group};{wav};{e['onset']:.3f};{end:.3f};{e['pitch']};{e['string']};{e['style']}")


if __name__ == "__main__":
    main()
