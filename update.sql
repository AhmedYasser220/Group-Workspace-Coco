-- Cocoa Quest update 2: sentences and a shared, interactive room.
-- Run in Supabase > SQL Editor AFTER setup.sql. Safe to run again; keeps all data.
alter table public.cq_players add column if not exists phrases text[] not null default '{}';
create table if not exists public.cq_room (id int primary key default 1 check (id = 1), data jsonb not null default '{}');
insert into public.cq_room (id) values (1) on conflict do nothing;
alter table public.cq_room enable row level security;
revoke all on public.cq_room from anon, authenticated;

create or replace function public.cq_state(p_token text) returns json language plpgsql security definer set search_path = public as $$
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
    'room', (select data from cq_room),
    'pool', (select count(*) from cq_rewards where not used),
    'opened', (select coalesce(json_agg(json_build_object('week',week,'text',text) order by week desc), '[]') from cq_opened),
    'tasks', (select coalesce(json_agg(json_build_object('id',id,'player',player,'title',title,'description',description,'minutes',minutes)), '[]') from cq_tasks where week = w),
    'players', (select coalesce(json_agg(json_build_object('id',p.id,'name',p.name,'avatar',p.avatar,'phrases',p.phrases,
        'total',(select count(*) from cq_tasks t where t.player = p.id)) order by p.id), '[]') from cq_players p));
end $$;

create or replace function public.cq_set_phrases(p_token text, p_phrases text[]) returns json
language plpgsql security definer set search_path = public as $$
declare me bigint := cq_me(p_token);
begin
  if me is null then return json_build_object('error','Please log in again.'); end if;
  if coalesce(cardinality(p_phrases),0) > 3 or exists (select 1 from unnest(p_phrases) s where length(s) > 60) then
    return json_build_object('error','Up to 3 sentences of 60 characters.'); end if;
  update cq_players set phrases = coalesce((select array_agg(trim(s)) from unnest(p_phrases) s where trim(s) <> ''), '{}') where id = me;
  return cq_state(p_token);
end $$;

create or replace function public.cq_set_room(p_token text, p_key text, p_value jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare ok boolean := false;
begin
  if cq_me(p_token) is null then return json_build_object('error','Please log in again.'); end if;
  if p_key ~ '^(curtains|candle[0-3])$' then ok := jsonb_typeof(p_value) = 'boolean';
  elsif p_key ~ '^(shake|[pg][0-9]{1,12})$' and jsonb_typeof(p_value) = 'number' then
    ok := (p_value #>> '{}')::numeric between 0 and 100000000000000
      and (p_key = 'shake'
        or (p_key like 'p%' and exists (select 1 from cq_players where 'p' || id = p_key))
        or (p_key like 'g%' and exists (select 1 from cq_tasks where 'g' || id = p_key and week = cq_week())));
  end if;
  if ok then
    update cq_room set data = (data - array(select k from jsonb_object_keys(data) k
        where k like 'g%' and not exists (select 1 from cq_tasks where 'g' || id = k and week = cq_week())))
      || jsonb_build_object(p_key, p_value);
  end if;
  return cq_state(p_token);
end $$;

grant execute on function public.cq_set_phrases(text,text[]), public.cq_set_room(text,text,jsonb) to anon, authenticated;
