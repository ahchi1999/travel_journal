-- 後來的調整：權限判斷函式搬到不對外開放的 private schema
create schema if not exists private;
grant usage on schema private to authenticated;
alter function public.is_member(text) set schema private;
alter function public.can_edit(text) set schema private;
alter function public.is_owner(text) set schema private;
alter function public.claim_for(uuid, text) set schema private;
alter function public.on_new_user() set schema private;
alter function public.add_owner() set schema private;
alter function public.touch_updated_at() set schema private;
create or replace function public.claim_invites() returns void
language plpgsql security definer set search_path = '' as $$
begin perform private.claim_for((select auth.uid()), (select auth.jwt() ->> 'email')); end $$;
create or replace function private.on_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin perform private.claim_for(new.id, new.email); return new; end $$;
