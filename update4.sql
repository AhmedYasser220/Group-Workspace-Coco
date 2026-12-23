-- Cocoa Quest update 4: private task backlog and editable task time.
-- Run in Supabase > SQL Editor AFTER setup.sql, update.sql and update3.sql. Safe to run again; keeps data.
create table if not exists public.cq_backlog (id bigserial primary key,
  player bigint not null references public.cq_players on delete cascade,
  title text not null, description text not null default '', minutes int not null check (minutes between 1 and 1440));
alter table public.cq_backlog enable row level security;
revoke all on public.cq_backlog from anon, authenticated;

create or replace function public.cq_state(p_token text) returns json language plpgsql security definer set search_path = public as $$
declare me bigint := cq_me(p_token); w date := cq_week(); s cq_settings; boss bigint;
begin
  if me is null then return json_build_object('error','Please log in again.'); end if;
  perform pg_advisory_xact_lock(7002);
  select * into s from cq_settings;
  if s.prize <> '' and (select count(*) from cq_tasks where week = w) >= s.goal
     and not exists (select 1 from cq_opened where week = w) then
    insert into cq_opened values (w, s.prize);
    update cq_settings set prize = '', hint = '' where id = 1;
    s.prize := ''; s.hint := '';
  end if;
  select min(id) into boss from cq_players;
  return json_build_object('me', me, 'week', w, 'goal', s.goal, 'creator', boss,
    'hint', s.hint, 'ready', s.prize <> '',
    'prize', case when me = boss then s.prize else '' end,
    'room', (select data from cq_room),
    'backlog', (select coalesce(json_agg(json_build_object('id',id,'title',title,'description',description,'minutes',minutes) order by id), '[]') from cq_backlog where player = me),
    'opened', (select coalesce(json_agg(json_build_object('week',week,'text',text) order by week desc), '[]') from cq_opened),
    'tasks', (select coalesce(json_agg(json_build_object('id',id,'player',player,'title',title,'description',description,'minutes',minutes)), '[]') from cq_tasks where week = w),
    'players', (select coalesce(json_agg(json_build_object('id',p.id,'name',p.name,'avatar',p.avatar,'phrases',p.phrases,
        'total',(select count(*) from cq_tasks t where t.player = p.id)) order by p.id), '[]') from cq_players p));
end $$;

create or replace function public.cq_add_backlog(p_token text, p_title text, p_description text, p_minutes int) returns json
language plpgsql security definer set search_path = public as $$
declare me bigint := cq_me(p_token);
begin
  if me is null then return json_build_object('error','Please log in again.'); end if;
  if p_title is null or length(trim(p_title)) not between 1 and 60 or length(coalesce(p_description,'')) > 200
     or p_minutes is null or p_minutes not between 1 and 1440 then return json_build_object('error','Please check the task details.'); end if;
  perform 1 from cq_players where id = me for update;
  if (select count(*) from cq_backlog where player = me) >= 30 then return json_build_object('error','Your backlog is full (30 tasks).'); end if;
  insert into cq_backlog (player, title, description, minutes) values (me, trim(p_title), coalesce(p_description,''), p_minutes);
  return cq_state(p_token);
end $$;

create or replace function public.cq_set_backlog_time(p_token text, p_id bigint, p_minutes int) returns json
language plpgsql security definer set search_path = public as $$
begin
  if p_minutes is null or p_minutes not between 1 and 1440 then return json_build_object('error','Time must be 1 to 1440 minutes.'); end if;
  update cq_backlog set minutes = p_minutes where id = p_id and player = cq_me(p_token);
  return cq_state(p_token);
end $$;

create or replace function public.cq_delete_backlog(p_token text, p_id bigint) returns json
language plpgsql security definer set search_path = public as $$
begin
  delete from cq_backlog where id = p_id and player = cq_me(p_token);
  return cq_state(p_token);
end $$;

create or replace function public.cq_finish_backlog(p_token text, p_id bigint, p_minutes int) returns json
language plpgsql security definer set search_path = public as $$
declare me bigint := cq_me(p_token); b cq_backlog;
begin
  if me is null then return json_build_object('error','Please log in again.'); end if;
  if p_minutes is null or p_minutes not between 1 and 1440 then return json_build_object('error','Time must be 1 to 1440 minutes.'); end if;
  perform 1 from cq_players where id = me for update;
  if (select count(*) from cq_tasks where player = me and created > now() - interval '24 hours') >= 30 then
    return json_build_object('error','Limit of 30 tasks a day reached.'); end if;
  delete from cq_backlog where id = p_id and player = me returning * into b;
  if b.id is not null then
    insert into cq_tasks (player, title, description, minutes, week) values (me, b.title, b.description, p_minutes, cq_week());
  end if;
  return cq_state(p_token);
end $$;

create or replace function public.cq_set_task_time(p_token text, p_id bigint, p_minutes int) returns json
language plpgsql security definer set search_path = public as $$
begin
  if p_minutes is null or p_minutes not between 1 and 1440 then return json_build_object('error','Time must be 1 to 1440 minutes.'); end if;
  update cq_tasks set minutes = p_minutes where id = p_id and player = cq_me(p_token) and week = cq_week();
  return cq_state(p_token);
end $$;

grant execute on function public.cq_add_backlog(text,text,text,int), public.cq_set_backlog_time(text,bigint,int),
  public.cq_delete_backlog(text,bigint), public.cq_finish_backlog(text,bigint,int), public.cq_set_task_time(text,bigint,int) to anon, authenticated;
