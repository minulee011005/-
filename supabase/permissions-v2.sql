-- 여주린노 권한 바꾸기 (2026-12-18)
-- 새 곡 등록: 누구나 (로그인 없이)
-- 이미 있는 곡 고치기·삭제: 관리자만
-- Supabase 대시보드 > SQL Editor 에 붙여 넣고 Run. 여러 번 실행해도 안전해요.

drop policy if exists "관리자만 곡 추가" on public.songs;
drop policy if exists "누구나 새 곡 추가" on public.songs;
create policy "누구나 새 곡 추가" on public.songs
  for insert to anon, authenticated
  with check (
    data->>'id' = id
    and length(coalesce(data->>'title', '')) between 1 and 200
    and length(data::text) < 200000
  );

drop policy if exists "관리자만 곡 삭제" on public.songs;
create policy "관리자만 곡 삭제" on public.songs
  for delete to authenticated
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()));

grant insert on public.songs to anon, authenticated;
grant delete on public.songs to authenticated;
revoke update, delete on public.songs from anon;

-- 확인: 정책 4개(보기, 새 곡 추가, 수정, 삭제)가 보이면 성공
select policyname as 규칙, cmd as 종류 from pg_policies
where schemaname = 'public' and tablename = 'songs' order by cmd;
