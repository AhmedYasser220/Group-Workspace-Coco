-- Cocoa Quest update 5: royal stable scene (feeding, petting, riding, lanterns).
-- Run in Supabase > SQL Editor after the earlier scripts. Safe to run again; keeps data.
create or replace function public.cq_set_room(p_token text, p_key text, p_value jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare ok boolean := false;
begin
  if cq_me(p_token) is null then return json_build_object('error','Please log in again.'); end if;
  if p_key ~ '^(curtains|candle[0-3]|lantern[0-3])$' then ok := jsonb_typeof(p_value) = 'boolean';
  elsif p_key ~ '^(shake|h[01]|[pgre][0-9]{1,12})$' and jsonb_typeof(p_value) = 'number' then
    ok := (p_value #>> '{}')::numeric between 0 and 100000000000000
      and (p_key in ('shake','h0','h1')
        or (p_key like 'p%' and exists (select 1 from cq_players where 'p' || id = p_key))
        or (p_key like 'r%' and exists (select 1 from cq_players where 'r' || id = p_key))
        or (p_key like 'g%' and exists (select 1 from cq_tasks where 'g' || id = p_key and week = cq_week()))
        or (p_key like 'e%' and exists (select 1 from cq_tasks where 'e' || id = p_key and week = cq_week())));
  end if;
  if ok then
    update cq_room set data = (data - array(select k from jsonb_object_keys(data) k
        where k ~ '^[ge][0-9]+$' and not exists (select 1 from cq_tasks where substr(k,1,1) || id = k and week = cq_week())))
      || jsonb_build_object(p_key, p_value)
      where id = 1;
  end if;
  return cq_state(p_token);
end $$;
