# 여주린노 🎸

한국판 기타 코드 악보 서비스예요. 가사 위에 코드, 모든 코드 밑에 운지표가 나오고, 키와 카포를 버튼 하나로 바꿀 수 있어요.

👉 **https://yeojurinno.com** (로그인 없이 누구나)

📄 지금까지 한 일과 앞으로의 개발 방향: **[docs/ROADMAP.md](docs/ROADMAP.md)**

## 지금 되는 것

- 곡 목록 + 검색 (초성 검색 지원: `ㅇㄹㄹ` → 아리랑)
- 코드 악보 보기 (코드는 위, 가사는 아래, 화면 폭에 맞춰 흐름)
- 모든 코드 밑에 운지표 (너트가 왼쪽), 코드를 누르면 크게 보기
- 키 바꾸기(트랜스포즈), 카포, 글자 크기, 자동 스크롤
- 새 곡 등록: 누구나 가능. 글자를 눌러 코드 붙이기, 줄 복사, 키 자동 분석
- 관리자 로그인 시 곡 고치기·삭제
- 곡은 Supabase에 저장돼서 웹·폰 어디서나 똑같이 보여요

## 기술 스택

- Flutter (웹 / 안드로이드 / iOS 같은 코드)
- Supabase (곡 저장, 관리자 로그인, RLS 권한)
- GitHub Pages + GitHub Actions (main에 합치면 자동 배포)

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
| `lib/screens/` | 화면 (곡 목록, 악보 보기, 곡 등록·편집) |
| `lib/chord/` | 코드 옮기기, 악보 해석, 키 분석, 운지 사전 |
| `lib/widgets/` | 운지표, 악보 표시 |
| `lib/data/` | Supabase 연결, 관리자 로그인 |
| `supabase/` | 데이터베이스 설정 SQL |
| `test/` | 자동 테스트 |
| `.github/workflows/` | 웹사이트 자동 배포 |

## 내 컴퓨터에서 실행하기

1. [Flutter 설치](https://docs.flutter.dev/get-started/install)
2. 이 폴더에서 `flutter pub get`
3. `flutter run -d chrome` (웹) 또는 휴대폰 연결 후 `flutter run`
4. 고친 뒤 `flutter test`로 확인하고 Pull Request를 올려요. main에 합쳐지면 몇 분 뒤 사이트에 반영돼요.

글꼴: [Pretendard](https://github.com/orioncactus/pretendard) (SIL Open Font License)
