-- 여주린노: 다른 사람이 등록한 곡에 '확인 전' 표시 (2026-12-18)
-- Supabase 대시보드 > SQL Editor 에 붙여 넣고 Run. 여러 번 실행해도 안전해요.

-- 1) '확인함' 칸 추가. 처음 만들 때만, 지금 있는 곡은 모두 '확인함'으로.
do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'songs' and column_name = 'reviewed'
  ) then
    alter table public.songs add column reviewed boolean not null default false;
    update public.songs set reviewed = true;
  end if;
end $$;

-- 관리자인지 확인하는 함수 (로그인 안 한 사람도 안전하게 쓸 수 있게)
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins a where a.user_id = auth.uid())
$$;
grant execute on function public.is_admin() to anon, authenticated;

-- 2) 일반 사용자는 '확인 전'으로만 등록할 수 있어요. 관리자는 바로 '확인함'도 가능.
drop policy if exists "누구나 새 곡 추가" on public.songs;
create policy "누구나 새 곡 추가" on public.songs
  for insert to anon, authenticated
  with check (
    data->>'id' = id
    and length(coalesce(data->>'title', '')) between 1 and 200
    and length(data::text) < 200000
    and (reviewed = false or public.is_admin())
  );

-- 확인: 확인 전 곡 수 (처음엔 0)
select count(*) filter (where not reviewed) as 확인_전, count(*) as 전체 from public.songs;
