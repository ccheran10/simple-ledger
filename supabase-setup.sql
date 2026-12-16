-- Simple Ledger — Supabase setup
-- Run once in Supabase Dashboard > SQL Editor (project khpzuqlrqvxcukcokhmr).
-- Safe to re-run: tables/policies/functions are created or replaced idempotently
-- (policies are dropped first if they exist).

create extension if not exists pgcrypto;

-- ============ Owner shop data (one JSON document per owner) ============
create table if not exists public.shop_data (
  owner_id   uuid primary key references auth.users(id) on delete cascade,
  data       jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.shop_data enable row level security;

drop policy if exists "owner select own shop" on public.shop_data;
drop policy if exists "owner insert own shop" on public.shop_data;
drop policy if exists "owner update own shop" on public.shop_data;
drop policy if exists "owner delete own shop" on public.shop_data;
create policy "owner select own shop" on public.shop_data
  for select to authenticated using (auth.uid() = owner_id);
create policy "owner insert own shop" on public.shop_data
  for insert to authenticated with check (auth.uid() = owner_id);
create policy "owner update own shop" on public.shop_data
  for update to authenticated using (auth.uid() = owner_id) with check (auth.uid() = owner_id);
create policy "owner delete own shop" on public.shop_data
  for delete to authenticated using (auth.uid() = owner_id);

-- ============ Staff credentials + sessions (no direct table access) ============
-- Passwords are bcrypt-hashed server-side (pgcrypto). RLS is on and there are
-- NO policies, so anon/authenticated clients cannot read these tables at all;
-- only the SECURITY DEFINER functions below touch them.
create table if not exists public.staff_credentials (
  owner_id    uuid not null references auth.users(id) on delete cascade,
  staff_id    text not null,
  email       text not null,
  pass_hash   text not null,
  name        text not null default '',
  role        text not null default 'staff',
  salary      numeric not null default 0,
  permissions jsonb not null default '{}'::jsonb,
  primary key (owner_id, staff_id),
  unique (owner_id, email)
);
alter table public.staff_credentials enable row level security;

create table if not exists public.staff_sessions (
  token      uuid primary key default gen_random_uuid(),
  owner_id   uuid not null references auth.users(id) on delete cascade,
  staff_id   text not null,
  expires_at timestamptz not null default now() + interval '30 days'
);
alter table public.staff_sessions enable row level security;

-- Owner (authenticated) sets/resets a staff member's online password.
create or replace function public.set_staff_credential(
  p_staff_id text, p_email text, p_password text, p_name text,
  p_role text, p_salary numeric, p_permissions jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if length(coalesce(p_password,'')) < 6 then raise exception 'password too short'; end if;
  insert into public.staff_credentials(owner_id, staff_id, email, pass_hash, name, role, salary, permissions)
  values (auth.uid(), p_staff_id, lower(trim(p_email)),
          extensions.crypt(p_password, extensions.gen_salt('bf')), coalesce(p_name,''),
          coalesce(p_role,'staff'), coalesce(p_salary,0), coalesce(p_permissions,'{}'::jsonb))
  on conflict (owner_id, staff_id) do update
    set email = excluded.email, pass_hash = excluded.pass_hash, name = excluded.name,
        role = excluded.role, salary = excluded.salary, permissions = excluded.permissions;
  -- Changing a password kills that staff member's existing sessions.
  delete from public.staff_sessions
   where owner_id = auth.uid() and staff_id = p_staff_id;
end $$;
revoke all on function public.set_staff_credential(text,text,text,text,text,numeric,jsonb) from public, anon;
grant execute on function public.set_staff_credential(text,text,text,text,text,numeric,jsonb) to authenticated;

-- Filtered shop view for a staff member: own attendance/punches/visits/tasks/
-- advances only; bills/purchases/expenses only with the matching permission;
-- other users (and all password hashes) are stripped.
create or replace function public.staff_filtered_data(p_owner uuid, p_staff text, p_perm jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare d jsonb;
begin
  select data into d from public.shop_data where owner_id = p_owner;
  if d is null then d := '{}'::jsonb; end if;
  return jsonb_build_object(
    'shop', coalesce(d->'shop','{}'::jsonb),
    'users', coalesce((select jsonb_agg(u - 'pass') from jsonb_array_elements(coalesce(d->'users','[]'::jsonb)) u
                        where u->>'id' = p_staff), '[]'::jsonb),
    'items', case when coalesce((p_perm->>'billing')::boolean,false)
                    or coalesce((p_perm->>'purchase')::boolean,false)
                  then coalesce(d->'items','[]'::jsonb) else '[]'::jsonb end,
    'parties', case when coalesce((p_perm->>'billing')::boolean,false)
                      or coalesce((p_perm->>'purchase')::boolean,false)
                    then coalesce(d->'parties','[]'::jsonb) else '[]'::jsonb end,
    'bills', case when coalesce((p_perm->>'billing')::boolean,false)
                  then coalesce(d->'bills','[]'::jsonb) else '[]'::jsonb end,
    'payments', case when coalesce((p_perm->>'billing')::boolean,false)
                     then coalesce(d->'payments','[]'::jsonb) else '[]'::jsonb end,
    'purchases', case when coalesce((p_perm->>'purchase')::boolean,false)
                      then coalesce(d->'purchases','[]'::jsonb) else '[]'::jsonb end,
    'expenses', case when coalesce((p_perm->>'expense')::boolean,false)
                     then coalesce(d->'expenses','[]'::jsonb) else '[]'::jsonb end,
    'attendance', coalesce((select jsonb_agg(a) from jsonb_array_elements(coalesce(d->'attendance','[]'::jsonb)) a
                             where a->>'userId' = p_staff), '[]'::jsonb),
    'punches', coalesce((select jsonb_agg(a) from jsonb_array_elements(coalesce(d->'punches','[]'::jsonb)) a
                          where a->>'userId' = p_staff), '[]'::jsonb),
    'visits', coalesce((select jsonb_agg(a) from jsonb_array_elements(coalesce(d->'visits','[]'::jsonb)) a
                         where a->>'userId' = p_staff), '[]'::jsonb),
    'tasks', coalesce((select jsonb_agg(a) from jsonb_array_elements(coalesce(d->'tasks','[]'::jsonb)) a
                        where a->>'userId' = p_staff), '[]'::jsonb),
    'advances', coalesce((select jsonb_agg(a) from jsonb_array_elements(coalesce(d->'advances','[]'::jsonb)) a
                           where a->>'userId' = p_staff), '[]'::jsonb)
  );
end $$;
revoke all on function public.staff_filtered_data(uuid,text,jsonb) from public, anon, authenticated;

-- Staff login: owner email + staff email + password -> session token + filtered data.
create or replace function public.staff_login(p_owner_email text, p_staff_email text, p_password text)
returns table(token uuid, staff_id text, name text, role text, salary numeric, permissions jsonb, data jsonb)
language plpgsql security definer set search_path = public as $$
declare v_owner uuid; c public.staff_credentials%rowtype; v_token uuid;
begin
  if coalesce(trim(p_owner_email),'') <> '' then
    select id into v_owner from auth.users where lower(email) = lower(trim(p_owner_email));
    if v_owner is null then raise exception 'shop not found'; end if;
    select * into c from public.staff_credentials
     where owner_id = v_owner and email = lower(trim(p_staff_email));
  else
    select * into c from public.staff_credentials
     where email = lower(trim(p_staff_email)) limit 1;
    v_owner := c.owner_id;
  end if;
  if not found or c.pass_hash <> extensions.crypt(p_password, c.pass_hash) then
    raise exception 'wrong staff email or password';
  end if;
  insert into public.staff_sessions(owner_id, staff_id) values (v_owner, c.staff_id)
  returning staff_sessions.token into v_token;
  return query select v_token, c.staff_id, c.name, c.role, c.salary, c.permissions,
                      public.staff_filtered_data(v_owner, c.staff_id, c.permissions);
end $$;
revoke all on function public.staff_login(text,text,text) from public;
grant execute on function public.staff_login(text,text,text) to anon, authenticated;

-- Staff append-only write: one new record into an allowed collection.
-- Bills decrement stock and purchases increment stock server-side, atomically.
create or replace function public.staff_append(p_token uuid, p_collection text, p_record jsonb)
returns timestamptz language plpgsql security definer set search_path = public as $$
declare s public.staff_sessions%rowtype; c public.staff_credentials%rowtype;
        d jsonb; line jsonb; v_updated timestamptz;
begin
  select * into s from public.staff_sessions where token = p_token and expires_at > now();
  if not found then raise exception 'staff session expired, login again'; end if;
  select * into c from public.staff_credentials where owner_id = s.owner_id and staff_id = s.staff_id;
  if not found then raise exception 'staff access removed'; end if;
  if p_collection not in ('punches','visits','tasks','bills','expenses','purchases','payments') then
    raise exception 'collection not allowed for staff';
  end if;
  if p_collection = 'bills' and not coalesce((c.permissions->>'billing')::boolean,false) then raise exception 'no billing permission'; end if;
  if p_collection = 'payments' and not coalesce((c.permissions->>'billing')::boolean,false) then raise exception 'no billing permission'; end if;
  if p_collection = 'purchases' and not coalesce((c.permissions->>'purchase')::boolean,false) then raise exception 'no purchase permission'; end if;
  if p_collection = 'expenses' and not coalesce((c.permissions->>'expense')::boolean,false) then raise exception 'no expense permission'; end if;
  if p_collection in ('punches','visits','tasks') and coalesce(p_record->>'userId','') <> s.staff_id then
    raise exception 'record must belong to you';
  end if;
  if coalesce(p_record->>'id','') = '' then raise exception 'record id missing'; end if;

  select data into d from public.shop_data where owner_id = s.owner_id for update;
  if d is null then raise exception 'shop data not found'; end if;
  -- Idempotent: same record id already present -> no double append / stock change.
  if exists (select 1 from jsonb_array_elements(coalesce(d->p_collection,'[]'::jsonb)) x
              where x->>'id' = p_record->>'id') then
    return now();
  end if;
  d := jsonb_set(d, array[p_collection],
                 coalesce(d->p_collection,'[]'::jsonb) || jsonb_build_array(p_record));
  if p_collection in ('bills','purchases') then
    for line in select * from jsonb_array_elements(coalesce(p_record->'lines','[]'::jsonb)) loop
      d := jsonb_set(d, array['items'], coalesce((
        select jsonb_agg(case when i->>'id' = line->>'itemId'
          then jsonb_set(i, array['stock'], to_jsonb(
                 coalesce((i->>'stock')::numeric,0)
                 + (case when p_collection='purchases' then 1 else -1 end)
                   * coalesce((line->>'qty')::numeric,0)))
          else i end)
        from jsonb_array_elements(coalesce(d->'items','[]'::jsonb)) i), '[]'::jsonb));
    end loop;
  end if;
  update public.shop_data set data = d, updated_at = now()
   where owner_id = s.owner_id returning updated_at into v_updated;
  return v_updated;
end $$;
revoke all on function public.staff_append(uuid,text,jsonb) from public;
grant execute on function public.staff_append(uuid,text,jsonb) to anon, authenticated;

-- Staff may accept / complete only their own next-visit tasks.
create or replace function public.staff_update_task(p_token uuid, p_task_id text, p_status text)
returns void language plpgsql security definer set search_path = public as $$
declare s public.staff_sessions%rowtype; d jsonb;
begin
  select * into s from public.staff_sessions where token = p_token and expires_at > now();
  if not found then raise exception 'staff session expired, login again'; end if;
  if p_status not in ('accepted','done') then raise exception 'status not allowed'; end if;
  select data into d from public.shop_data where owner_id = s.owner_id for update;
  if d is null then raise exception 'shop data not found'; end if;
  d := jsonb_set(d, array['tasks'], coalesce((
    select jsonb_agg(case when t->>'id' = p_task_id and t->>'userId' = s.staff_id
                          then jsonb_set(t, array['status'], to_jsonb(p_status)) else t end)
    from jsonb_array_elements(coalesce(d->'tasks','[]'::jsonb)) t), '[]'::jsonb));
  update public.shop_data set data = d, updated_at = now() where owner_id = s.owner_id;
end $$;
revoke all on function public.staff_update_task(uuid,text,text) from public;
grant execute on function public.staff_update_task(uuid,text,text) to anon, authenticated;

grant select, insert, update, delete on public.shop_data to authenticated;
grant execute on function public.set_staff_credential(text,text,text,text,text,numeric,jsonb) to authenticated;
grant execute on function public.staff_login(text,text,text) to anon, authenticated;
grant execute on function public.staff_append(uuid,text,jsonb) to anon, authenticated;
grant execute on function public.staff_update_task(uuid,text,text) to anon, authenticated;

create or replace function public.delete_staff_credential(p_staff_id text)
returns void language plpgsql security definer set search_path=public as $$
begin
 delete from public.staff_sessions where owner_id=auth.uid() and staff_id=p_staff_id;
 delete from public.staff_credentials where owner_id=auth.uid() and staff_id=p_staff_id;
end $$;
revoke all on function public.delete_staff_credential(text) from public;
grant execute on function public.delete_staff_credential(text) to authenticated;

create or replace function public.staff_login_geo(p_staff_email text, p_password text, p_lat double precision, p_lng double precision)
returns table(token uuid, staff_id text, name text, role text, salary numeric, permissions jsonb, data jsonb)
language plpgsql security definer set search_path = public as $$
declare c public.staff_credentials%rowtype; v_token uuid; shop jsonb; slat double precision; slng double precision; rad double precision; d double precision;
begin
  select * into c from public.staff_credentials where email = lower(trim(p_staff_email)) limit 1;
  if not found or c.pass_hash <> extensions.crypt(p_password, c.pass_hash) then
    raise exception 'wrong staff email or password';
  end if;
  if c.role <> 'sales_marketing' then
    select sd.data->'shop' into shop from public.shop_data sd where sd.owner_id=c.owner_id;
    slat := nullif(shop->>'lat','')::double precision;
    slng := nullif(shop->>'lng','')::double precision;
    rad := coalesce(nullif(shop->>'radius','')::double precision,500);
    if slat is null or slng is null then raise exception 'Owner must set shop location first'; end if;
    if p_lat is null or p_lng is null then raise exception 'Turn on location. Staff can login only at shop location'; end if;
    d := 6371000*2*asin(sqrt(sin(radians(p_lat-slat)/2)^2+cos(radians(slat))*cos(radians(p_lat))*sin(radians(p_lng-slng)/2)^2));
    if d > rad then raise exception 'Outside shop location (% m). Staff login allowed only at shop', round(d); end if;
  end if;
  insert into public.staff_sessions(owner_id, staff_id) values (c.owner_id, c.staff_id)
  returning staff_sessions.token into v_token;
  return query select v_token, c.staff_id, c.name, c.role, c.salary, c.permissions,
                      public.staff_filtered_data(c.owner_id, c.staff_id, c.permissions);
end $$;
revoke all on function public.staff_login_geo(text,text,double precision,double precision) from public;
grant execute on function public.staff_login_geo(text,text,double precision,double precision) to anon, authenticated;
