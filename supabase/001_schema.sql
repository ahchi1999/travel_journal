-- 旅行手帳：資料表、權限（RLS）、觸發器
-- id 用文字（沿用測試版的 id，前端離線時也能自己產生）

create or replace function public.touch_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin new.updated_at := now(); return new; end $$;

create table public.trips (
  id text primary key default gen_random_uuid()::text,
  owner_id uuid references auth.users(id) on delete set null default auth.uid(),
  name text not null,
  status text not null default 'planning' check (status in ('idea','planning','traveling','done')),
  start_date date, end_date date,
  destination text, companions text,
  local_currency text default 'KRW',
  budget_twd numeric, fx jsonb not null default '{}'::jsonb,
  map_url text, note text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.trip_members (
  trip_id text not null references public.trips(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'editor' check (role in ('owner','editor','viewer')),
  created_at timestamptz not null default now(),
  primary key (trip_id, user_id)
);
create index on public.trip_members (user_id);

-- 還沒登入過的人先放這裡，第一次用這個 Email 登入時自動加入旅程
create table public.trip_invites (
  trip_id text not null references public.trips(id) on delete cascade,
  email text not null,
  role text not null default 'editor' check (role in ('owner','editor','viewer')),
  created_at timestamptz not null default now(),
  primary key (trip_id, email)
);
create index on public.trip_invites (lower(email));

create table public.transports (
  id text primary key default gen_random_uuid()::text,
  trip_id text not null references public.trips(id) on delete cascade,
  code text, mode text default 'plane' check (mode in ('plane','hsr','shinkansen','train','bus','ferry','car')),
  depart_at timestamp, arrive_at timestamp,
  origin text, destination text, booking_ref text, seat text, terminal text, note text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.places (
  id text primary key default gen_random_uuid()::text,
  trip_id text not null references public.trips(id) on delete cascade,
  name text not null,
  type text default 'food' check (type in ('food','cafe','sight','shopping','stay')),
  area text, rating smallint check (rating between 1 and 3),
  maps_url text, hours text, must text,
  status text default 'want' check (status in ('want','visited')),
  note text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.plan_items (
  id text primary key default gen_random_uuid()::text,
  trip_id text not null references public.trips(id) on delete cascade,
  date date, slot text default 'morning' check (slot in ('morning','noon','afternoon','evening')),
  type text default 'sight' check (type in ('sight','food','transport','shopping','stay','other')),
  title text not null, note text,
  place_id text references public.places(id) on delete set null,
  transport_id text references public.transports(id) on delete set null,
  done boolean not null default false, sort_order integer not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.shop_items (
  id text primary key default gen_random_uuid()::text,
  trip_id text not null references public.trips(id) on delete cascade,
  title text not null,
  category text default 'other' check (category in ('beauty','drugstore','snack','gift','clothing','daily','other')),
  where_to_buy text, place_id text references public.places(id) on delete set null,
  for_whom text, qty integer default 1, est_price numeric, currency text default 'KRW',
  bought boolean not null default false, note text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.expenses (
  id text primary key default gen_random_uuid()::text,
  trip_id text not null references public.trips(id) on delete cascade,
  title text not null, amount numeric not null, currency text not null default 'KRW', fx_rate numeric,
  date date,
  category text default 'other' check (category in ('food','transport','stay','ticket','activity','shopping','other')),
  pay_method text check (pay_method in ('cash','card','transit_card','e_pay')),
  note text, created_by uuid references auth.users(id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.journal_entries (
  id text primary key default gen_random_uuid()::text,
  trip_id text not null references public.trips(id) on delete cascade,
  date date, title text, mood text check (mood in ('great','good','relaxed','tired')),
  one_line text, note text, photo_paths text[] not null default '{}',
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.milestones (
  id text primary key default gen_random_uuid()::text,
  trip_id text not null references public.trips(id) on delete cascade,
  date date, title text not null,
  type text check (type in ('departure','first','food','scenery','people','mishap','milestone')),
  note text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

-- 行李清單跟著人走，不屬於某趟旅程
create table public.packing_items (
  id text primary key default gen_random_uuid()::text,
  owner_id uuid references auth.users(id) on delete cascade default auth.uid(),
  claim_email text,
  category text, name text not null, qty integer default 1,
  essential boolean not null default false, packed boolean not null default false,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

-- 外鍵索引
create index on public.trips (owner_id);
create index on public.transports (trip_id);
create index on public.places (trip_id);
create index on public.plan_items (trip_id);
create index on public.plan_items (place_id);
create index on public.plan_items (transport_id);
create index on public.shop_items (trip_id);
create index on public.shop_items (place_id);
create index on public.expenses (trip_id);
create index on public.expenses (created_by);
create index on public.journal_entries (trip_id);
create index on public.milestones (trip_id);
create index on public.packing_items (owner_id);

do $$ declare t text; begin
  foreach t in array array['trips','transports','places','plan_items','shop_items','expenses','journal_entries','milestones','packing_items'] loop
    execute format('create trigger touch before update on public.%I for each row execute function public.touch_updated_at()', t);
  end loop;
end $$;

-- 權限判斷
create or replace function public.is_member(t text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.trip_members m where m.trip_id = t and m.user_id = (select auth.uid()));
$$;
create or replace function public.can_edit(t text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.trip_members m where m.trip_id = t and m.user_id = (select auth.uid()) and m.role in ('owner','editor'));
$$;
create or replace function public.is_owner(t text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.trip_members m where m.trip_id = t and m.user_id = (select auth.uid()) and m.role = 'owner');
$$;

-- 建旅程的人自動成為擁有者
create or replace function public.add_owner() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.owner_id is not null then
    insert into public.trip_members (trip_id, user_id, role) values (new.id, new.owner_id, 'owner')
    on conflict (trip_id, user_id) do update set role = 'owner';
  end if;
  return new;
end $$;
create trigger add_owner after insert or update of owner_id on public.trips for each row execute function public.add_owner();

-- 登入後領取：依登入 Email 把邀請變成成員，並認領舊資料
create or replace function public.claim_for(uid uuid, mail text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if uid is null or mail is null then return; end if;
  insert into public.trip_members (trip_id, user_id, role)
    select i.trip_id, uid, i.role from public.trip_invites i where lower(i.email) = lower(mail)
    on conflict (trip_id, user_id) do nothing;
  update public.trips t set owner_id = uid
    from public.trip_invites i where i.trip_id = t.id and lower(i.email) = lower(mail) and i.role = 'owner' and t.owner_id is null;
  delete from public.trip_invites i where lower(i.email) = lower(mail);
  update public.packing_items set owner_id = uid, claim_email = null where owner_id is null and lower(claim_email) = lower(mail);
end $$;

create or replace function public.claim_invites() returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.claim_for((select auth.uid()), (select auth.jwt() ->> 'email'));
end $$;

create or replace function public.on_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform public.claim_for(new.id, new.email);
  return new;
end $$;
create trigger on_new_user after insert on auth.users for each row execute function public.on_new_user();

revoke execute on function public.claim_for(uuid, text) from public, anon, authenticated;
revoke execute on function public.on_new_user() from public, anon, authenticated;
revoke execute on function public.add_owner() from public, anon, authenticated;
revoke execute on function public.claim_invites() from public, anon;
grant execute on function public.claim_invites() to authenticated;
revoke execute on function public.is_member(text), public.can_edit(text), public.is_owner(text) from public, anon;
grant execute on function public.is_member(text), public.can_edit(text), public.is_owner(text) to authenticated;

-- RLS
alter table public.trips enable row level security;
alter table public.trip_members enable row level security;
alter table public.trip_invites enable row level security;
alter table public.packing_items enable row level security;

create policy "members read trips" on public.trips for select to authenticated using (public.is_member(id) or owner_id = (select auth.uid()));
create policy "create own trip" on public.trips for insert to authenticated with check (owner_id = (select auth.uid()));
create policy "editors update trip" on public.trips for update to authenticated using (public.can_edit(id)) with check (public.can_edit(id));
create policy "owner deletes trip" on public.trips for delete to authenticated using (public.is_owner(id));

create policy "members see members" on public.trip_members for select to authenticated using (public.is_member(trip_id));
create policy "owner adds members" on public.trip_members for insert to authenticated with check (public.is_owner(trip_id));
create policy "owner changes members" on public.trip_members for update to authenticated using (public.is_owner(trip_id)) with check (public.is_owner(trip_id));
create policy "owner removes members" on public.trip_members for delete to authenticated using (public.is_owner(trip_id) or user_id = (select auth.uid()));

create policy "owner sees invites" on public.trip_invites for select to authenticated using (public.is_owner(trip_id));
create policy "owner invites" on public.trip_invites for insert to authenticated with check (public.is_owner(trip_id));
create policy "owner cancels invites" on public.trip_invites for delete to authenticated using (public.is_owner(trip_id));

do $$ declare t text; begin
  foreach t in array array['transports','places','plan_items','shop_items','expenses','journal_entries','milestones'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy "members read" on public.%I for select to authenticated using (public.is_member(trip_id))', t);
    execute format('create policy "editors add" on public.%I for insert to authenticated with check (public.can_edit(trip_id))', t);
    execute format('create policy "editors change" on public.%I for update to authenticated using (public.can_edit(trip_id)) with check (public.can_edit(trip_id))', t);
    execute format('create policy "editors delete" on public.%I for delete to authenticated using (public.can_edit(trip_id))', t);
  end loop;
end $$;

create policy "own packing" on public.packing_items for all to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));

-- 即時同步
alter publication supabase_realtime add table public.trips, public.trip_members, public.transports, public.places, public.plan_items, public.shop_items, public.expenses, public.journal_entries, public.milestones, public.packing_items;
