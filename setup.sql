-- Cocoa Quest database. Run once in Supabase > SQL Editor.
-- FIRST change the invite code on the line marked CHANGE ME.
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

create table public.cq_settings (id int primary key default 1 check (id = 1), invite text not null, goal int not null default 50);
insert into public.cq_settings (invite) values ('CHANGE-ME-cocoa-2026');  -- CHANGE ME
create table public.cq_players (id bigserial primary key, name text not null, avatar int not null default 0,
  pin_hash text not null, token uuid, fails int not null default 0, locked_until timestamptz);
create unique index cq_players_name on public.cq_players (lower(name));
create table public.cq_tasks (id bigserial primary key, player bigint not null references public.cq_players on delete cascade,
  title text not null, description text not null default '', minutes int not null check (minutes between 1 and 1440),
  week date not null, created timestamptz not null default now());
create table public.cq_rewards (id bigserial primary key, player bigint references public.cq_players on delete set null,
  text text not null, used boolean not null default false);
create table public.cq_opened (week date primary key, text text not null);

-- Nobody can touch the tables directly; only the functions below can.
alter table public.cq_settings enable row level security;
alter table public.cq_players  enable row level security;
alter table public.cq_tasks    enable row level security;
alter table public.cq_rewards  enable row level security;
alter table public.cq_opened   enable row level security;
revoke all on public.cq_settings, public.cq_players, public.cq_tasks, public.cq_rewards, public.cq_opened from anon, authenticated;

-- Week starts Saturday, Cairo time.
create function public.cq_week() returns date language sql stable set search_path = public as $$
  select d - ((extract(dow from d)::int + 1) % 7) from (select (now() at time zone 'Africa/Cairo')::date as d) x
$$;

create function public.cq_me(p_token text) returns bigint language sql stable security definer set search_path = public as $$
  select id from cq_players where token::text = p_token
$$;

create function public.cq_join(p_code text, p_name text, p_pin text, p_avatar int) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare t uuid := gen_random_uuid();
begin
  if p_code is distinct from (select invite from cq_settings) then return json_build_object('error','Wrong invite code.'); end if;
  if p_name is null or length(trim(p_name)) not between 1 and 16 then return json_build_object('error','Nickname must be 1 to 16 characters.'); end if;
  if p_pin is null or p_pin !~ '^[0-9]{6,12}$' then return json_build_object('error','PIN must be 6 to 12 digits.'); end if;
  perform pg_advisory_xact_lock(7001);
  if exists (select 1 from cq_players where lower(name) = lower(trim(p_name))) then return json_build_object('error','That nickname is taken.'); end if;
  if (select count(*) from cq_players) >= 10 then return json_build_object('error','The cabin is full (10 people).'); end if;
  insert into cq_players (name, avatar, pin_hash, token)
  values (trim(p_name), abs(coalesce(p_avatar,0)) % 8, crypt(p_pin, gen_salt('bf',10)), t);
  return json_build_object('token', t);
end $$;

-- Errors are returned (not raised) so the failed-attempt counter is saved.
create function public.cq_login(p_code text, p_name text, p_pin text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare p cq_players; t uuid := gen_random_uuid();
begin
  if p_code is distinct from (select invite from cq_settings) then return json_build_object('error','Wrong invite code.'); end if;
  select * into p from cq_players where lower(name) = lower(trim(p_name)) for update;
  if not found then return json_build_object('error','Wrong nickname or PIN.'); end if;
  if p.locked_until > now() then return json_build_object('error','Too many tries. Wait 15 minutes.'); end if;
  if p.pin_hash is distinct from crypt(p_pin, p.pin_hash) then
    update cq_players set fails = case when fails >= 4 then 0 else fails + 1 end,
      locked_until = case when fails >= 4 then now() + interval '15 minutes' end where id = p.id;
    return json_build_object('error','Wrong nickname or PIN.');
  end if;
  update cq_players set token = t, fails = 0, locked_until = null where id = p.id;
  return json_build_object('token', t);
end $$;

create function public.cq_logout(p_token text) returns json language plpgsql security definer set search_path = public as $$
begin
  update cq_players set token = null where token::text = p_token;
  return json_build_object('ok', true);
end $$;

create function public.cq_state(p_token text) returns json language plpgsql security definer set search_path = public as $$
declare me bigint := cq_me(p_token); w date := cq_week(); g int; r cq_rewards;
begin
  if me is null then return json_build_object('error','Please log in again.'); end if;
  select goal into g from cq_settings;
  perform pg_advisory_xact_lock(7002);
  if (select count(*) from cq_tasks where week = w) >= g and not exists (select 1 from cq_opened where week = w) then
    select * into r from cq_rewards where not used order by random() limit 1;
    if found then
      update cq_rewards set used = true where id = r.id;
      insert into cq_opened values (w, r.text);
    end if;
  end if;
  return json_build_object('me', me, 'week', w, 'goal', g,
    'pool', (select count(*) from cq_rewards where not used),
    'opened', (select coalesce(json_agg(json_build_object('week',week,'text',text) order by week desc), '[]') from cq_opened),
    'tasks', (select coalesce(json_agg(json_build_object('id',id,'player',player,'title',title,'description',description,'minutes',minutes)), '[]') from cq_tasks where week = w),
    'players', (select coalesce(json_agg(json_build_object('id',p.id,'name',p.name,'avatar',p.avatar,
        'total',(select count(*) from cq_tasks t where t.player = p.id)) order by p.id), '[]') from cq_players p));
end $$;

create function public.cq_add_task(p_token text, p_title text, p_description text, p_minutes int) returns json
language plpgsql security definer set search_path = public as $$
declare me bigint := cq_me(p_token);
begin
  if me is null then return json_build_object('error','Please log in again.'); end if;
  if p_title is null or length(trim(p_title)) not between 1 and 60 or length(coalesce(p_description,'')) > 200
     or p_minutes is null or p_minutes not between 1 and 1440 then return json_build_object('error','Please check the task details.'); end if;
  perform 1 from cq_players where id = me for update;
  if (select count(*) from cq_tasks where player = me and created > now() - interval '24 hours') >= 30 then
    return json_build_object('error','Limit of 30 tasks a day reached.'); end if;
  insert into cq_tasks (player, title, description, minutes, week) values (me, trim(p_title), coalesce(p_description,''), p_minutes, cq_week());
  return cq_state(p_token);
end $$;

create function public.cq_delete_task(p_token text, p_id bigint) returns json language plpgsql security definer set search_path = public as $$
begin
  delete from cq_tasks where id = p_id and player = cq_me(p_token) and week = cq_week();
  return cq_state(p_token);
end $$;

create function public.cq_add_reward(p_token text, p_text text) returns json language plpgsql security definer set search_path = public as $$
declare me bigint := cq_me(p_token);
begin
  if me is null then return json_build_object('error','Please log in again.'); end if;
  if p_text is null or length(trim(p_text)) not between 1 and 100 then return json_build_object('error','Reward must be 1 to 100 characters.'); end if;
  if (select count(*) from cq_rewards where player = me and not used) >= 10 then return json_build_object('error','You already have 10 ideas in the box.'); end if;
  insert into cq_rewards (player, text) values (me, trim(p_text));
  return cq_state(p_token);
end $$;

revoke execute on function public.cq_me(text) from public, anon, authenticated;
grant execute on function public.cq_join(text,text,text,int), public.cq_login(text,text,text), public.cq_logout(text),
  public.cq_state(text), public.cq_add_task(text,text,text,int), public.cq_delete_task(text,bigint),
  public.cq_add_reward(text,text) to anon, authenticated;

  
