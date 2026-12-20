-- OpenDart: schemat bazy, zasady dostępu (RLS) i funkcje
-- Gracze i kluby mają kody P-XXXXXX / K-XXXXXX jak w aplikacji. Konto logowania (auth.users)
-- zakłada tylko funkcja serwerowa "account" – bez maili, logowanie samym kodem.

create extension if not exists pgcrypto with schema extensions;
create schema if not exists private;

-- ---------- tabele ----------
create table public.profiles(
  id text primary key check (id ~ '^P-[A-Z0-9]{6}$'),
  nick text not null check (char_length(btrim(nick)) between 1 and 20),
  prefs jsonb not null default '{}'::jsonb,
  auth_uid uuid unique references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table public.clubs(
  id text primary key check (id ~ '^K-[A-Z0-9]{6}$'),
  name text not null check (char_length(btrim(name)) between 1 and 40),
  join_code text not null unique check (join_code ~ '^[A-Z0-9]{4}-[A-Z0-9]{4}$'),
  defaults jsonb not null default '{"record":"approve","addPlayers":"no","tournaments":"no"}'::jsonb,
  created_at timestamptz not null default now()
);

create table public.club_members(
  club_id text not null references public.clubs(id) on delete cascade,
  profile_id text not null references public.profiles(id) on delete cascade,
  role text check (role in ('owner','mod')),
  perms jsonb,
  "out" boolean not null default false,
  added timestamptz not null default now(),
  primary key (club_id, profile_id)
);
create unique index club_members_one_owner on public.club_members(club_id) where role = 'owner';
create index club_members_profile on public.club_members(profile_id);

-- legi, turnieje, treningi i legi czekające na akceptację – dane w formacie aplikacji
create table public.items(
  club_id text not null references public.clubs(id) on delete cascade,
  kind text not null check (kind in ('leg','tour','drill','pend')),
  id text not null check (char_length(id) between 1 and 64),
  data jsonb not null,
  by_profile text,
  updated_at timestamptz not null default now(),
  primary key (club_id, kind, id)
);

-- ---------- funkcje pomocnicze (poza API) ----------
create or replace function private.rnd(n int) returns text language sql volatile set search_path = '' as $$
  select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (get_byte(b, i) % 32) + 1, 1), '' order by i)
  from (select extensions.gen_random_bytes(n) as b) x, generate_series(0, n - 1) i
$$;

create or replace function private.my_pid() returns text language sql stable security definer set search_path = '' as $$
  select id from public.profiles where auth_uid = auth.uid()
$$;

-- rola w klubie: owner / mod / member, null = nie jest (aktywnym) członkiem
create or replace function private.member_role(c text) returns text language sql stable security definer set search_path = '' as $$
  select coalesce(m.role, 'member') from public.club_members m
  where m.club_id = c and m.profile_id = private.my_pid() and not m."out"
$$;

create or replace function private.is_mod(c text) returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.member_role(c) in ('owner','mod'), false)
$$;

-- uprawnienie członka: yes / approve / no (założyciel i moderator zawsze yes)
create or replace function private.can(c text, perm text) returns text language sql stable security definer set search_path = '' as $$
  select case private.member_role(c)
    when 'owner' then 'yes' when 'mod' then 'yes'
    when 'member' then coalesce(
      (select m.perms ->> perm from public.club_members m where m.club_id = c and m.profile_id = private.my_pid()),
      (select cl.defaults ->> perm from public.clubs cl where cl.id = c), 'no')
    else 'no' end
$$;

create or replace function private.shares_club(pid text) returns boolean language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.club_members a join public.club_members b on a.club_id = b.club_id
                where a.profile_id = private.my_pid() and not a."out" and b.profile_id = pid)
$$;

-- zmiany zastrzeżone dla funkcji serwera (RPC / funkcja "account")
create or replace function private.is_user_call() returns boolean language sql stable set search_path = '' as $$
  select coalesce(auth.jwt() ->> 'role', '') in ('authenticated','anon')
     and coalesce(current_setting('app.bypass', true), '') <> 'on'
$$;

grant usage on schema private to authenticated;
grant execute on all functions in schema private to authenticated;

-- ---------- strażnicy zmian ----------
create or replace function private.guard_profiles() returns trigger language plpgsql set search_path = '' as $$
begin
  if private.is_user_call() then
    if tg_op = 'UPDATE' and (new.id <> old.id or new.auth_uid is distinct from old.auth_uid) then
      raise exception 'Nie można zmienić kodu ani właściciela profilu';
    end if;
    if tg_op = 'INSERT' and new.auth_uid is not null then
      raise exception 'Konto zakłada tylko serwer';
    end if;
  end if;
  return new;
end $$;
create trigger guard_profiles before insert or update on public.profiles for each row execute function private.guard_profiles();

create or replace function private.guard_members() returns trigger language plpgsql set search_path = '' as $$
declare my text;
begin
  if not private.is_user_call() then return new; end if;
  if tg_op = 'INSERT' then
    if new.role is not null or new.perms is not null or new."out" then raise exception 'Nowy członek dostaje zwykłą rolę'; end if;
    return new;
  end if;
  if new.club_id <> old.club_id or new.profile_id <> old.profile_id or new.added <> old.added then
    raise exception 'Nie można przenieść członka';
  end if;
  if (old.role is distinct from new.role) and ('owner' in (coalesce(old.role,''), coalesce(new.role,''))) then
    raise exception 'Założyciela zmienia się tylko przekazaniem klubu';
  end if;
  my := private.member_role(new.club_id);
  if old.role = 'owner' and (new."out" or new.perms is distinct from old.perms) then
    raise exception 'Założyciela nie można usunąć ani ograniczyć';
  end if;
  if (old.role = 'mod' or new.role = 'mod') and my is distinct from 'owner' then
    raise exception 'Moderatorów zmienia tylko założyciel';
  end if;
  if new.profile_id = private.my_pid() and (new."out" or new.role is distinct from old.role) then
    raise exception 'Nie można zmienić własnej roli';
  end if;
  return new;
end $$;
create trigger guard_members before insert or update on public.club_members for each row execute function private.guard_members();

create or replace function private.stamp_items() returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  if tg_op = 'INSERT' then
    if private.is_user_call() then new.by_profile := private.my_pid(); end if;
  else
    new.by_profile := old.by_profile;
    if new.club_id <> old.club_id or new.kind <> old.kind or new.id <> old.id then raise exception 'Nie można przenieść wpisu'; end if;
  end if;
  return new;
end $$;
create trigger stamp_items before insert or update on public.items for each row execute function private.stamp_items();

-- ---------- zasady dostępu (RLS) ----------
alter table public.profiles enable row level security;
alter table public.clubs enable row level security;
alter table public.club_members enable row level security;
alter table public.items enable row level security;
revoke all on public.profiles, public.clubs, public.club_members, public.items from anon;

create policy profiles_read on public.profiles for select to authenticated
  using (auth_uid = (select auth.uid()) or private.shares_club(id));
create policy profiles_add on public.profiles for insert to authenticated
  with check (auth_uid is null and private.my_pid() is not null);
create policy profiles_edit on public.profiles for update to authenticated
  using (auth_uid = (select auth.uid()) or (auth_uid is null and exists(
    select 1 from public.club_members m where m.profile_id = profiles.id and private.is_mod(m.club_id))))
  with check (true);

create policy clubs_read on public.clubs for select to authenticated using (private.member_role(id) is not null);
create policy clubs_edit on public.clubs for update to authenticated using (private.is_mod(id)) with check (private.is_mod(id));

create policy members_read on public.club_members for select to authenticated using (private.member_role(club_id) is not null);
create policy members_add on public.club_members for insert to authenticated with check (private.can(club_id, 'addPlayers') = 'yes');
create policy members_edit on public.club_members for update to authenticated using (private.is_mod(club_id)) with check (private.is_mod(club_id));

create policy items_read on public.items for select to authenticated using (private.member_role(club_id) is not null);
create policy items_add on public.items for insert to authenticated with check (case kind
  when 'leg'   then private.can(club_id, 'record') = 'yes'
  when 'pend'  then private.can(club_id, 'record') in ('yes','approve')
  when 'tour'  then private.can(club_id, 'tournaments') = 'yes'
  when 'drill' then private.member_role(club_id) is not null
  else false end);
create policy items_edit on public.items for update to authenticated
  using (case kind
    when 'tour'  then private.can(club_id, 'tournaments') = 'yes'
    when 'drill' then by_profile = private.my_pid() or private.is_mod(club_id)
    else private.is_mod(club_id) end)
  with check (true);
create policy items_del on public.items for delete to authenticated
  using (case kind
    when 'tour'  then private.can(club_id, 'tournaments') = 'yes'
    when 'pend'  then private.is_mod(club_id) or by_profile = private.my_pid()
    when 'drill' then by_profile = private.my_pid() or private.is_mod(club_id)
    else private.is_mod(club_id) end);

-- ---------- funkcje dla aplikacji (RPC) ----------
create or replace function public.join_club(code text) returns text language plpgsql security definer set search_path = '' as $$
declare me text := private.my_pid(); c text; m record;
begin
  if me is null then raise exception 'Najpierw zaloguj się'; end if;
  select id into c from public.clubs where replace(join_code, '-', '') = upper(regexp_replace(coalesce(code, ''), '[^A-Za-z0-9]', '', 'g'));
  if c is null then raise exception 'Nie ma klubu z takim kodem'; end if;
  select * into m from public.club_members where club_id = c and profile_id = me;
  if found and m."out" then raise exception 'Zostałeś usunięty z tego klubu – poproś moderatora o przywrócenie'; end if;
  if not found then insert into public.club_members(club_id, profile_id) values (c, me); end if;
  return c;
end $$;

create or replace function public.create_club(club_name text) returns json language plpgsql security definer set search_path = '' as $$
declare me text := private.my_pid(); c text; j text;
begin
  if me is null then raise exception 'Najpierw zaloguj się'; end if;
  loop
    c := 'K-' || private.rnd(6); j := private.rnd(4) || '-' || private.rnd(4);
    exit when not exists(select 1 from public.clubs where id = c or join_code = j);
  end loop;
  insert into public.clubs(id, name, join_code) values (c, btrim(club_name), j);
  perform set_config('app.bypass', 'on', true);
  insert into public.club_members(club_id, profile_id, role) values (c, me, 'owner');
  perform set_config('app.bypass', '', true);
  return json_build_object('id', c, 'join', j);
end $$;

create or replace function public.transfer_owner(c text, pid text) returns void language plpgsql security definer set search_path = '' as $$
declare me text := private.my_pid();
begin
  if private.member_role(c) is distinct from 'owner' then raise exception 'Tylko założyciel może przekazać klub'; end if;
  if not exists(select 1 from public.club_members where club_id = c and profile_id = pid and not "out") or pid = me then
    raise exception 'Ten gracz nie jest członkiem klubu';
  end if;
  perform set_config('app.bypass', 'on', true);
  update public.club_members set role = 'mod' where club_id = c and profile_id = me;
  update public.club_members set role = 'owner', perms = null where club_id = c and profile_id = pid;
  perform set_config('app.bypass', '', true);
end $$;

revoke execute on function public.join_club(text), public.create_club(text), public.transfer_owner(text, text) from public, anon;
grant execute on function public.join_club(text), public.create_club(text), public.transfer_owner(text, text) to authenticated;

-- aktualizacje na żywo
alter publication supabase_realtime add table public.profiles, public.clubs, public.club_members, public.items;
