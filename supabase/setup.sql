-- 여주린노: Supabase 처음 설정 (한 번만 실행)
-- Supabase 대시보드 > SQL Editor 에 통째로 붙여 넣고 Run 을 누르세요.
-- 여러 번 실행해도 안전해요 (이미 있는 곡은 덮어쓰지 않아요).
-- 가입은 꼭 막아 두세요: Authentication > Sign In / Providers > Allow new users to sign up 끄기

-- 1) 곡 표
create table if not exists public.songs (
  id text primary key,
  data jsonb not null,
  reviewed boolean not null default false,  -- 관리자가 확인했는지 (다른 사람이 등록한 곡은 false)
  updated_at timestamptz not null default now()
);

-- 2) 곡을 등록할 수 있는 사람(관리자) 목록
create table if not exists public.admins (
  user_id uuid primary key references auth.users (id) on delete cascade
);

-- 3) 권한: 곡 보기와 새 곡 등록은 누구나, 고치기·삭제는 관리자만
alter table public.songs enable row level security;
alter table public.admins enable row level security;

-- 관리자인지 확인하는 함수 (로그인 안 한 사람도 안전하게 쓸 수 있게)
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins a where a.user_id = auth.uid())
$$;
grant execute on function public.is_admin() to anon, authenticated;

drop policy if exists "누구나 곡 보기" on public.songs;
create policy "누구나 곡 보기" on public.songs
  for select to anon, authenticated using (true);

drop policy if exists "관리자만 곡 추가" on public.songs;
drop policy if exists "누구나 새 곡 추가" on public.songs;
create policy "누구나 새 곡 추가" on public.songs
  for insert to anon, authenticated
  with check (
    data->>'id' = id
    and length(coalesce(data->>'title', '')) between 1 and 200
    and length(data::text) < 200000
    and (reviewed = false or public.is_admin())
  );

drop policy if exists "관리자만 곡 삭제" on public.songs;
create policy "관리자만 곡 삭제" on public.songs
  for delete to authenticated
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()));

drop policy if exists "관리자만 곡 수정" on public.songs;
create policy "관리자만 곡 수정" on public.songs
  for update to authenticated
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()))
  with check (exists (select 1 from public.admins a where a.user_id = auth.uid()));

drop policy if exists "관리자 본인 확인" on public.admins;
create policy "관리자 본인 확인" on public.admins
  for select to authenticated using (user_id = auth.uid());

grant select, insert on public.songs to anon, authenticated;
grant update, delete on public.songs to authenticated;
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

-- 7) 곡 데이터는 저장소에 넣지 않아요 (가사 저작권 때문에 공개 저장소에 두지 않음).
--    처음 옮긴 곡은 프로젝트 파일의 SQL로 따로 넣었어요.

-- 확인: 아래 숫자가 저장된 곡 수예요.
select count(*) as 곡_수 from public.songs;
