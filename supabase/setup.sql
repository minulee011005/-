-- 여주린노: Supabase 처음 설정 (한 번만 실행)
-- Supabase 대시보드 > SQL Editor 에 통째로 붙여 넣고 Run 을 누르세요.
-- 여러 번 실행해도 안전해요 (이미 있는 곡은 덮어쓰지 않아요).
-- 가입은 꼭 막아 두세요: Authentication > Sign In / Providers > Allow new users to sign up 끄기

-- 1) 곡 표
create table if not exists public.songs (
  id text primary key,
  data jsonb not null,
  updated_at timestamptz not null default now()
);

-- 2) 곡을 등록할 수 있는 사람(관리자) 목록
create table if not exists public.admins (
  user_id uuid primary key references auth.users (id) on delete cascade
);

-- 3) 권한: 곡 보기는 누구나, 등록·수정은 관리자만
alter table public.songs enable row level security;
alter table public.admins enable row level security;

drop policy if exists "누구나 곡 보기" on public.songs;
create policy "누구나 곡 보기" on public.songs
  for select to anon, authenticated using (true);

drop policy if exists "관리자만 곡 추가" on public.songs;
create policy "관리자만 곡 추가" on public.songs
  for insert to authenticated
  with check (exists (select 1 from public.admins a where a.user_id = auth.uid()));

drop policy if exists "관리자만 곡 수정" on public.songs;
create policy "관리자만 곡 수정" on public.songs
  for update to authenticated
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()))
  with check (exists (select 1 from public.admins a where a.user_id = auth.uid()));

drop policy if exists "관리자 본인 확인" on public.admins;
create policy "관리자 본인 확인" on public.admins
  for select to authenticated using (user_id = auth.uid());

grant select on public.songs to anon, authenticated;
grant insert, update on public.songs to authenticated;
grant select on public.admins to authenticated;

-- 4) 수정한 시각 자동 기록
create or replace function public.songs_touch() returns trigger
language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists songs_touch on public.songs;
create trigger songs_touch before update on public.songs
  for each row execute function public.songs_touch();

-- 5) 다른 기기에서 저장하면 바로 목록에 나오게 (실시간)
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'songs'
  ) then
    alter publication supabase_realtime add table public.songs;
  end if;
end $$;

-- 6) Supabase 대시보드에서 만든 계정은 모두 관리자(곡 등록 가능)
--    가입은 막아 두고, 같이 할 친구는 Authentication > Users > Add user 로 추가해요.
insert into public.admins (user_id)
select id from auth.users
on conflict do nothing;

create or replace function public.add_new_user_as_admin() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.admins (user_id) values (new.id) on conflict do nothing;
  return new;
end $$;
drop trigger if exists add_new_user_as_admin on auth.users;
create trigger add_new_user_as_admin after insert on auth.users
  for each row execute function public.add_new_user_as_admin();

-- 7) 웹 미리보기에 저장돼 있던 곡 옮기기 (2026-12-17 백업)
insert into public.songs (id, data) values ('gobaek', $song${"artist": "뜨거운 감자", "capo": 0, "id": "gobaek", "note": null, "originalKey": "A", "sheet": "[A] 달이 차[C#m]고[Em] 내 마[D]음도 차고[Bm] 이대로 담[BmM7]아두기엔\n[Bm7] 너무 [E]안타까워[G] 너를 [D]향해 가는[E]데\n[A] 달은 [C#m]나에게[Em] 오라 손[D]짓하고[Bm] 귓속에 얘[BmM7]길하네\n[Bm7] 지금 이[E] 순간이[G] 바로 그[D] 순간이야[E]\n\n[A] 제일 맘에[Dm] 드는 옷을 입고[A] 노란 꽃 한[Dm]송이를 손에 들고\n[C#m] 널 바라[F#m7]보다 그만 [Bm]나도 모르게 웃[E]어버렸네\n\n[A]이게 아닌데[E] 내 맘은 [F#m7]이게 아닌데[C#m]\n널 위해[D] 준비한[A] 오백[Bm]가지 멋진 말이 [E]남았는데\n[A]사랑한다는[E] 그 흔한 [F#m7]말이 아니[C#m]야\n그보다[D] 더욱더[A] 로맨틱[Bm]하고 달콤한 [E]말을 준비했단말야\n\n[A] [Dm] [A] [Dm]\n[C#m] [F#m7] [Bm] [E]\n\n[A] 숨이 차[C#m]고[Em] 밤 공[D]기도 차고[Bm] 두 눈을 [BmM7]감아야만\n[Bm7] 니 모[E]습이 보여[G] 걸을 [D]수가 없는데[E]\n[A] 구름 위를[Dm] 걷는 다는 말이[A] 과장이 아[Dm]니란 걸 알게 됐어\n[C#m] 널 알게 된[F#m7] 후 부터 [Bm]나의 모든 건 다 [E]달라졌어\n\n[A]이게 아닌[E]데 내 맘은 [F#m7]이게 아닌데[C#m]\n널 위해[D] 준비한[A] 오백[Bm]가지 멋진 말이 [E]남았는데\n[A]사랑한다[E]는 그 흔한 [F#m7]말이 아니야[C#m]\n그보다[D] 더욱더[A] 로맨[Bm]틱하고 달콤한 [E]말을 준비했단말야\n\n[A] 나를 봐줘요[E] 내 말을 [F#m7]들어 봐줘요[C#m]\n아무리[D] 생각을[A] 하고 또[Bm] 해도 믿어지[E]지 않을만큼 사랑해\n\n[A] [Dm] [A] [Dm]\n[C#m] [F#m7] [Bm] [E] [A]\n", "title": "고백", "tuning": 0}$song$::jsonb)
on conflict (id) do nothing;
insert into public.songs (id, data) values ('noraebang', $song${"artist": "장범준", "capo": 3, "id": "noraebang", "note": null, "originalKey": "G", "sheet": "[G]나는 사랑이 어떻게 [D]이뤄지는 지 연구 [Em]했지\n여러 가[Dm7]지 상황의[G] 수를 [CM7]계산 해 [Bm7]봤지[Em7]\n그땐 [Am]내가 좀 못 생겨서 [D]흑흑\n\n[G]니가 좋아하는 노랠 [D]알아내는 것은 필[Em]수\n가성이 [Dm7]많이 들[G]어가서 [CM7]마이크 조절[Bm7]이[Em7]\n굉장[Am]히 조심스러[D]웠었지\n\n그렇게 [C]노래방으[D]로 가서 그녀가 [Bm7]좋아하는 [Em]노랠해\n무심한 [Am]척 준비안한 [Dsus4]척 노[D]랠 불렀[G]네 [Dm7]어 [G]어\n그렇게 [C]내가 노랠 [D]부른뒤 그녀의 [Bm7]반응을 상[Em]상하고\n좀더 잘 [Am]불러볼걸 노[Dsus4]랠 흥얼[D]거렸[G]네[Dm7] [G]\n\n[CM7] [Bm7] [Am7] [D2]\n\n[G]사랑때문에 노랠 [D]연습하는 건 자연의[Em] 이치\n날으는 [Dm7]새들도 [G]모두 사[CM7]랑노래 부르[Bm7]는 [Em7]게\n뭔가 [Am]가능성만 열어 준[D]다면\n\n[G]근데 그년 남자친구[D]가 있었지 그것은 내 [Em]실수\n그 후로 [Dm7]혼자 노[G]래방에서 [CM7]복잡한 맘을 [Bm7]달랬[Em7]네\n몇 달[Am]을 혼자 노래방에 [D]갔는지\n\n그렇게 [C]노래방이 취미[D]가 되고 그녀가 [Bm7]좋아하는 [Em]노랠해\n괜찮은 [Am]척 안슬픈 [Dsus4]척 노[D]랠 불렀[G]네 [Dm7]어[G]어\n그렇게 [C]내가 노랠 [D]부른 뒤 우연히 [Bm7]집에 가려 [Em]하는데\n갑자기 [Am]그녀가 노[Dsus4]래방에 [D]가자 [G]하네[Dm7] [G]\n\n그렇게 [C]나는 그녀[D]를 따라 걸어보지만\n[B7]괜찮은 척 사실 난 [Em]너무 많이 떨려[Am]요\n그녀 [D]아무렇지 않아도 [Em]나는 아무렇지 [D]않지 않아요\n\n[C]근데 그녀는 [D]나를 바라보고는 [B7]자기도\n지금 아무[Em]렇지 않지 않대[Am]요\n무슨 말[D]이 냐고 물어보[G]네[Dm7] [G]\n\n그렇게 [C]노래방을 [D]나오고 그녀를 [Bm7]집에 데려[Em]다 준뒤\n무슨 일 [Am]인가 괜찮은 [Dsus4]건가 멍[D]해 버렸[G]네 [Dm7]어[G]어\n핸드폰[C]도 없는 늦[D]은 새벽 집에서 [Bm7]계속 잠은 [Em]안오고\n그녀가 [Am]좋아하던 노[Dsus4]랠 흥얼 [D]거렸[G]네.[Dm7] [G]\n그녀가 [Am]좋아하던 노[Dsus4]랠 흥얼 [D]거렸[G]네.\n", "title": "노래방에서", "tuning": 0}$song$::jsonb)
on conflict (id) do nothing;
insert into public.songs (id, data) values ('user-1797486875531', $song${"artist": "로이킴", "capo": 0, "id": "user-1797486875531", "note": null, "originalKey": "D", "sheet": "[D]오늘도 그대는 [F#m7]웃네요\n나 [Bm]멀리서 그댈 따라[G]서 [A]웃죠\n[D]어쩌면 한번쯤[F#m7]은 날 보며 [G]그대가 꼭 웃어 [Gm]줄 것만 같아\n[Bm7]실 바[F#m]람 타고 그[G]대의 [A]향기[Bm7]가\n코 [F#m]끝에 스치[G]네 나의 곁[Gm]에 오~\n그[D]대의 눈빛을[F#m7] 보면 떨려오[G]네 먼 [Gm]훗날\n언젠[D]가는 기억될 [F#m7]내 사[G]랑 소[Gm]중한 그대[D]여\n[Bm7] [G] [Gm]\n[D]오늘은 그대가 [F#m7]우네요\n난[Bm] 뒤에서 그댈 따라[G]서 [A]울죠\n[D]어쩌면 한번쯤[F#m7]은 그대의 [G]두 눈에 눈물을 [Gm]닦아주고파\n[Bm7]밤 바[F#m]람이 많이 [G]차요 내게[A]로 오~ [Bm7]\n[F#m]안아줄게[G]요 나의 곁[Gm]에 오~\n그대[D]의 눈빛을 [F#m7]보면 떨려오[G]네 먼 [Gm]훗날\n언젠[D]가는 기억될 [F#m7]내 [G]사랑 소[Gm]중한 사람\n[D]그대만이 [F#m7]운명이죠 [G]우리언젠가 [Gm]함께할 그날[D]을 우후[F#m7]후~\n그대만[G]을 I [Gm]love you[D]\n", "title": "피노키오", "tuning": 0}$song$::jsonb)
on conflict (id) do nothing;
insert into public.songs (id, data) values ('user-1797488071350', $song${"artist": "자전거 탄 풍경", "capo": 0, "id": "user-1797488071350", "note": null, "originalKey": "G", "sheet": "[G] [D] [Em] [Bm] [C] [G] [Am] [D7]\n[G] [D] [Em] [Bm] [C] [G] [Am] [D7]\n[G]너에게 [D]난 해질[Em]녘 노을처[Bm]럼 [C]한 편의 [G]아름다운 [Am]추억이 되[D7]고\n[G]소중했[D]던 우리 [Em]푸르던 날을[Bm] 기억 하며[C] 우~ [G]후회없이 [Am]그림처럼 남[D7]아주기를\n[G]나에게 [D]넌[Em] 내 외롭던 [Bm]지난 시간[C]을 환하게 [G]비춰주던 [Am]햇살이 되[D7]고\n[G]조그맣[D]던[Em] 너의 [Bm]하얀 손 위[C]에 빛나는 [G]보석처럼 [Am]영원의 약[D7]속이 되어\n[G]너에게 [D]난 해질[Em]녘 노을처[Bm]럼 [C]한 편의 [G]아름다운 [Am]추억이 되[D7]고\n[G]소중했[D]던 우리 [Em]푸르던 날을[Bm] 기억 하며[C] 우~ [G]후회없이 [Am]그림처럼 남[D7]아주기를\n[G] [D] [Em] [Bm] [C] [G] [Am] [D7]\n[G] [D] [Em] [Bm] [C] [G] [Am] [D7]\n[G]나에게 [D]넌[Em] 초록의 [Bm]슬픈 노래[C]로 내 작은 [G]가슴속에 [Am]이렇게 남아[D7]\n[G]반짝이[D]던[Em] 너의 예[Bm]쁜 눈망울[C]에 수많은 [G]별이 되어 [Am]영원토록 빛[D7]나고 싶어\n[G]너에게 [D]난 해질[Em]녘 노을처[Bm]럼 [C]한 편의 [G]아름다운 [Am]추억이 되[D7]고\n[G]소중했[D]던 우리 [Em]푸르던 날을[Bm] 기억 하며[C] 우~ [G]후회없이 [Am]그림처럼 남[D7]아주기를\n[G]너에게 [D]난 해질[Em]녘 노을처[Bm]럼 [C]한 편의 [G]아름다운 [Am]추억이 되[D7]고\n[G]소중했[D]던 우리 [Em]푸르던 날을[Bm] 기억 하며[C] 우~ [G]후회없이 [Am]그림처럼 남[D7]아주기를\n[C] [Bm] [Am] [G] [D] [G]\n", "title": "너에게 난 나에게 넌", "tuning": 0}$song$::jsonb)
on conflict (id) do nothing;
insert into public.songs (id, data) values ('user-1797499225457', $song${"artist": "버스커버스커", "capo": 0, "id": "user-1797499225457", "note": null, "originalKey": "E", "sheet": "[E9] [G#m7] [A9] [Esus2]\n여수 밤바[E9]다 이 조명에 담[G#m7]긴 아름다운 [A9]얘기가 있어 네게 [Esus2]들려주고파\n전활 걸[E9]어 뭐하고 있냐[G#m7]고 나는 지금 [A9]여수 밤바다 [Esus2]여수 밤바다\n[A9]아~  [G#m7]아~  [F#m11]아~  \n[A9]아~  [G#m7]아~  [C#7sus4]어~ [C#7]어~ \n[F#m11]너~와 함[G#m7]께 걷고 [A9]싶다\n이 바다를 [F#m11]너~와 함[G#m7]께 걷고 [A9]싶어\n이 거리를 [F#m11]너~와 함[G#m7]께 걷고 [A9]싶다\n이 바다를 [F#m11]너~와 함[G#m7]께 걷고 [A9]싶어 [A9] \n여수 밤바[E9]다[G#m7] [A9] [Esus2]\n여수 밤바[E9]다 이 바람에 걸[G#m7]린 알 수 없는 [A9]향기가 있어 네게 [Esus2]전해주고파\n전활 걸[E9]어 뭐하고 있냐[G#m7]고 나는 지금 [A9]여수 밤바다 [Esus2]여수 밤바다\n[A9]아~  [G#m7]아~  [F#m11]아~  \n[A9]아~  [G#m7]아~  [C#7sus4]어~ [C#7]어~ \n[F#m11]너~와 함[G#m7]께 걷고 [A9]싶다\n이 바다를 [F#m11]너~와 함[G#m7]께 걷고 [A9]싶어\n이 거리를 [F#m11]너~와 함[G#m7]께 걷고 [A9]싶다\n이 바다를 [F#m11]너~와 함[G#m7]께 너와 함[C#7sus4]께~ [C#7]오~\n바[A9]다 이 조명에 담[G#m7]긴 아름다운 [F#m11]얘기가 있어 네게 [E9]들려주고파\n전활 걸[A9]어 뭐하고 있냐[G#m7]고 나는 지금 [F#m11]여수 밤바다 [E9]여수밤바다\n아 바다 [A9]아아아 하[G#m7]아아아 하아오오 [F#m11]하 아아아 [E9]허오 아아아아\n[A9] [G#m7] [F#m11] [E9]\n[A9] [G#m7] [F#m11] [E9]\n[A9] 뭐하고 있냐[G#m7]고 나는 지금 [F#m11]여수 밤바다[E9]\n", "title": "여수밤바다", "tuning": 0}$song$::jsonb)
on conflict (id) do nothing;

-- 확인: 아래 숫자가 옮긴 곡 수예요.
select count(*) as 곡_수 from public.songs;
