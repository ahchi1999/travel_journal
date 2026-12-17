-- 一鍵排程：網頁送出排程需求，由 Claude 在對話裡讀取、排好後寫回 plan_items
create table if not exists public.plan_requests (
  id text primary key,
  trip_id text not null references public.trips(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  note text,
  days text[],
  status text not null default 'pending' check (status in ('pending','done','cancelled')),
  result_note text,
  result_ids text[],
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  done_at timestamptz
);
create index if not exists plan_requests_trip_idx on public.plan_requests(trip_id);
alter table public.plan_requests enable row level security;
create policy "members read" on public.plan_requests for select to authenticated using (private.is_member(trip_id));
create policy "editors add" on public.plan_requests for insert to authenticated with check (private.can_edit(trip_id));
create policy "editors change" on public.plan_requests for update to authenticated using (private.can_edit(trip_id)) with check (private.can_edit(trip_id));
create policy "editors delete" on public.plan_requests for delete to authenticated using (private.can_edit(trip_id));
drop trigger if exists plan_requests_touch on public.plan_requests;
create trigger plan_requests_touch before update on public.plan_requests for each row execute function private.touch_updated_at();
alter publication supabase_realtime add table public.plan_requests;
