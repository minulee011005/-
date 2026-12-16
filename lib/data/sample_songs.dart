import '../models/song.dart';

/// 테스트용 예시 곡들. 모두 저작권이 없는 전통 민요/찬송가예요.
/// 실제 곡은 나중에 관리자 화면에서 직접 등록하게 돼요.
const sampleSongs = <Song>[
  Song(
    id: 'arirang',
    title: '아리랑',
    artist: '전통 민요',
    originalKey: 'G',
    note: '3박자 (쿵짝짝) 느낌으로 천천히 쳐 보세요.',
    sheet: '''
# 전주
[G] [C] [D7] [G]

# 1절
[G]아리랑 [G]아리랑 [C]아라리[G]요
[G]아리랑 [Em]고개로 [Am]넘어[D7]간[G]다
[G]나를 [Em]버리고 [C]가시는 [G]님은
[G]십리도 [Em]못가서 [Am]발병[D7]난[G]다

# 2절
[G]청천 [Em]하늘엔 [C]잔별도 [G]많고
[G]우리네 [Em]가슴엔 [Am]희망도 [D7]많[G]다
''',
  ),
  Song(
    id: 'doraji',
    title: '도라지 타령',
    artist: '전통 민요',
    originalKey: 'C',
    sheet: '''
# 1절
[C]도라지 [C]도라지 [F]백도라[C]지
[C]심심 [Am]산천에 [G7]백도라[C]지
[C]한두 뿌[F]리만 [C]캐어도
[Am]대바구[Dm]니로 [G7]반실만 되누[C]나

# 후렴
[F]에헤요 [C]에헤요 [G7]에헤[C]야
[C]어여라 [F]난다 [C]지화자 [G7]좋[C]다
[C]저기 저 [Am]산 밑에 [Dm]도라지가 [G7]한들한[C]들
''',
  ),
  Song(
    id: 'paranse',
    title: '새야 새야 파랑새야',
    artist: '전통 민요',
    originalKey: 'Am',
    sheet: '''
# 1절
[Am]새야 새야 [Dm]파랑새[Am]야
[Am]녹두밭에 [E7]앉지 마[Am]라
[C]녹두꽃이 [Dm]떨어지[Am]면
[Dm]청포장수 [E7]울고 간[Am]다
''',
  ),
  Song(
    id: 'amazing-grace',
    title: 'Amazing Grace',
    artist: 'John Newton (찬송가)',
    originalKey: 'G',
    sheet: '''
# Verse 1
[G]Amazing [G7]grace, how [C]sweet the [G]sound
That saved a [Em]wretch like [D]me
I [G]once was [G7]lost, but [C]now am [G]found
Was [Em]blind but [D7]now I [G]see

# Verse 2
'Twas [G]grace that [G7]taught my [C]heart to [G]fear
And grace my [Em]fears re[D]lieved
How [G]precious [G7]did that [C]grace ap[G]pear
The [Em]hour I [D7]first be[G]lieved
''',
  ),
];
