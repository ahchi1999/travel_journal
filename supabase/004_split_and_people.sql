-- 分帳與同行者名單
alter table public.trip_members add column if not exists nickname text;
alter table public.trip_invites add column if not exists nickname text;

-- 支出：誰付的（Email）、分給哪些人（Email 陣列）；還款用 category = 'settle'
alter table public.expenses add column if not exists paid_by text;
alter table public.expenses add column if not exists split_with text[];
alter table public.expenses drop constraint if exists expenses_category_check;
alter table public.expenses add constraint expenses_category_check
  check (category in ('food','transport','stay','ticket','activity','shopping','other','settle'));

-- 擁有者可以改尚未加入者的稱呼
drop policy if exists "owner updates invites" on public.trip_invites;
create policy "owner updates invites" on public.trip_invites for update to authenticated
  using (private.is_owner(trip_id)) with check (private.is_owner(trip_id));

-- 登入時把邀請變成成員，稱呼一併帶過去
create or replace function private.claim_for(uid uuid, mail text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if uid is null or mail is null then return; end if;
  insert into public.trip_members (trip_id, user_id, role, nickname)
    select i.trip_id, uid, i.role, i.nickname from public.trip_invites i where lower(i.email) = lower(mail)
    on conflict (trip_id, user_id) do nothing;
  update public.trips t set owner_id = uid
    from public.trip_invites i where i.trip_id = t.id and lower(i.email) = lower(mail) and i.role = 'owner' and t.owner_id is null;
  delete from public.trip_invites i where lower(i.email) = lower(mail);
  update public.packing_items set owner_id = uid, claim_email = null where owner_id is null and lower(claim_email) = lower(mail);
end $$;
revoke execute on function private.claim_for(uuid, text) from public, anon, authenticated;

-- 這趟旅程的人：已加入的成員＋還沒登入的邀請。只有旅程成員查得到。
create or replace function public.trip_people(p_trip text)
returns table (email text, nickname text, role text, joined boolean, user_id uuid)
language sql stable security definer set search_path = '' as $$
  select lower(u.email), m.nickname, m.role, true, m.user_id
    from public.trip_members m join auth.users u on u.id = m.user_id
   where m.trip_id = p_trip and private.is_member(p_trip)
  union all
  select lower(i.email), i.nickname, i.role, false, null::uuid
    from public.trip_invites i
   where i.trip_id = p_trip and private.is_member(p_trip)
$$;
revoke execute on function public.trip_people(text) from public, anon;
grant execute on function public.trip_people(text) to authenticated;

-- 擁有者改稱呼（成員或邀請都可以）
create or replace function public.set_nickname(p_trip text, p_email text, p_nick text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_owner(p_trip) then raise exception 'not owner' using errcode = '42501'; end if;
  update public.trip_members m set nickname = nullif(trim(p_nick), '')
    from auth.users u where u.id = m.user_id and m.trip_id = p_trip and lower(u.email) = lower(p_email);
  update public.trip_invites i set nickname = nullif(trim(p_nick), '')
    where i.trip_id = p_trip and lower(i.email) = lower(p_email);
end $$;
revoke execute on function public.set_nickname(text, text, text) from public, anon;
grant execute on function public.set_nickname(text, text, text) to authenticated;

alter publication supabase_realtime add table public.trip_invites;
