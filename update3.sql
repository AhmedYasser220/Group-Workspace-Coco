-- Cocoa Quest update 3: the team creator's mystery reward.
-- Run in Supabase > SQL Editor AFTER setup.sql and update.sql. Safe to run again.
-- The creator is the first person who joined. Unused member reward ideas are removed.
alter table public.cq_settings add column if not exists prize text not null default '';
alter table public.cq_settings add column if not exists hint text not null default '';
drop function if exists public.cq_add_reward(text,text);
delete from public.cq_rewards where not used;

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
    'opened', (select coalesce(json_agg(json_build_object('week',week,'text',text) order by week desc), '[]') from cq_opened),
    'tasks', (select coalesce(json_agg(json_build_object('id',id,'player',player,'title',title,'description',description,'minutes',minutes)), '[]') from cq_tasks where week = w),
    'players', (select coalesce(json_agg(json_build_object('id',p.id,'name',p.name,'avatar',p.avatar,'phrases',p.phrases,
        'total',(select count(*) from cq_tasks t where t.player = p.id)) order by p.id), '[]') from cq_players p));
end $$;

create or replace function public.cq_set_prize(p_token text, p_prize text, p_hint text, p_goal int) returns json
language plpgsql security definer set search_path = public as $$
declare me bigint := cq_me(p_token);
begin
  if me is null then return json_build_object('error','Please log in again.'); end if;
  if me is distinct from (select min(id) from cq_players) then return json_build_object('error','Only the team creator can do that.'); end if;
  if length(trim(coalesce(p_prize,''))) not between 1 and 100 or length(coalesce(p_hint,'')) > 80
     or p_goal is null or p_goal not between 1 and 300 then
    return json_build_object('error','Please check the reward, hint and goal (1 to 300).'); end if;
  perform pg_advisory_xact_lock(7002);
  update cq_settings set prize = trim(p_prize), hint = trim(coalesce(p_hint,'')),
    goal = case when exists (select 1 from cq_opened where week = cq_week()) then goal else p_goal end
    where id = 1;
  return cq_state(p_token);
end $$;

grant execute on function public.cq_set_prize(text,text,text,int) to anon, authenticated;
