# 여주린노 🎸

한국판 기타 코드 악보 앱 (iOS + Android). Flutter로 만들어요.

## 지금 되는 것 (MVP 1단계)

- 곡 목록 + 검색 (초성 검색 지원: `ㅇㄹㄹ` → 아리랑)
- 코드 악보 보기 (코드는 위, 가사는 아래)
- 키 바꾸기(트랜스포즈), 카포, 글자 크기, 자동 스크롤
- 예시 곡 4개 (저작권 없는 전통 민요/찬송가)

## 악보 입력 형식

```
# 1절
[G]아리랑 [G]아리랑 [C]아라리[G]요
[G]아리랑 [Em]고개로 [Am]넘어[D7]간[G]다
```

- 코드는 가사 바로 앞에 `[ ]`로 적어요.
- `#`으로 시작하는 줄은 구간 이름(1절, 후렴 등)이에요.
- 빈 줄은 문단 사이 간격이에요.

## 폴더 안내

| 위치 | 내용 |
| --- | --- |
| `lib/screens/` | 화면 (곡 목록, 악보 보기) |
| `lib/chord/` | 코드 옮기기, 악보 해석 |
| `lib/data/` | 곡 데이터 (지금은 예시 곡, 나중에 Supabase) |
| `test/` | 자동 테스트 |

## 내 컴퓨터에서 실행하기

1. [Flutter 설치](https://docs.flutter.dev/get-started/install)
2. 이 폴더에서 `flutter pub get`
3. `flutter run -d chrome` (웹) 또는 휴대폰 연결 후 `flutter run`

## 다음 단계

- Supabase 연결 (곡을 온라인에 저장)
- 관리자 화면 (직접 악보 등록)
- 코드 운지 그림, 즐겨찾기

글꼴: [Pretendard](https://github.com/orioncactus/pretendard) (SIL Open Font License)
