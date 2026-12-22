-- A shared task belongs to the member who made it.
-- Until now everyone on a shared task could change, complete and delete it. The owner is now
-- recorded when the task is first saved, and the others on it may only add and edit its subtasks.
-- Admin mode is not held to this. Tasks saved before this change have no owner and behave as before.
-- Rollback: restore wtodo_collab_get / wtodo_collab_sync from wtodo_collab.sql; drop column owner.

alter table public.wtodo_collab add column if not exists owner text;

create or replace function public.wtodo_collab_get(p_member text, p_pin text, p_from text, p_to text)
 returns jsonb language plpgsql stable security definer set search_path to '' as $function$
begin
  if not coalesce(public.wtodo_auth(p_member, p_pin), false) then perform pg_sleep(0.4); raise exception 'forbidden'; end if;
  if coalesce(p_from,'') !~ '^\d{4}-\d\d-\d\d$' or coalesce(p_to,'') !~ '^\d{4}-\d\d-\d\d$' then raise exception 'bad_range'; end if;
  return jsonb_build_object('tasks', (
    select coalesce(jsonb_agg(c.data || jsonb_build_object('id', c.id, 'members', to_jsonb(c.members),
             'start', to_char(c.d_from, 'YYYY-MM-DD'), 'end', to_char(c.d_to, 'YYYY-MM-DD'))
             || case when c.owner is null then '{}'::jsonb else jsonb_build_object('owner', c.owner) end order by c.d_from, c.id), '[]'::jsonb)
    from public.wtodo_collab c
    where p_member = any(c.members) and c.d_from <= p_to::date and c.d_to >= p_from::date));
end $function$;

create or replace function public.wtodo_collab_sync(p_member text, p_pin text, p_up jsonb, p_del jsonb)
 returns timestamptz language plpgsql security definer set search_path to '' as $function$
declare v_at timestamptz := now(); x jsonb; v_id text; v_mem text[]; v_from date; v_to date;
  v_admin boolean; v_old record; v_subs jsonb; v_owner text;
begin
  if not coalesce(public.wtodo_auth(p_member, p_pin), false) then perform pg_sleep(0.4); raise exception 'forbidden'; end if;
  v_admin := coalesce(public.wtodo_is_admin(p_pin), false);
  if jsonb_typeof(coalesce(p_up, '[]'::jsonb)) <> 'array' or jsonb_typeof(coalesce(p_del, '[]'::jsonb)) <> 'array'
     or jsonb_array_length(coalesce(p_up, '[]'::jsonb)) > 100 or jsonb_array_length(coalesce(p_del, '[]'::jsonb)) > 100 then
    raise exception 'bad_data';
  end if;
  for x in select * from jsonb_array_elements(coalesce(p_up, '[]'::jsonb)) loop
    v_id := x->>'id';
    if jsonb_typeof(x) <> 'object' or coalesce(v_id,'') !~ '^[0-9a-z]{4,40}$' or jsonb_typeof(x->'members') <> 'array'
       or coalesce(x->>'start','') !~ '^\d{4}-\d\d-\d\d$' or coalesce(x->>'end','') !~ '^\d{4}-\d\d-\d\d$'
       or pg_column_size(x) > 20000 then
      raise exception 'bad_data';
    end if;
    select array_agg(distinct m) into v_mem from jsonb_array_elements_text(x->'members') m;
    if v_mem is null or cardinality(v_mem) > 30
       or exists(select 1 from unnest(v_mem) m where not exists(select 1 from public.wtodo_members w where w.id = m)) then
      raise exception 'bad_members';
    end if;
    v_from := (x->>'start')::date; v_to := (x->>'end')::date;
    if v_to < v_from or v_to > v_from + 366 then raise exception 'bad_data'; end if;
    select c.owner, c.members, c.data into v_old from public.wtodo_collab c where c.id = v_id;
    if found then
      if not (p_member = any(v_old.members)) then continue; end if;
      if not v_admin and v_old.owner is not null and v_old.owner <> p_member and v_old.owner = any(v_old.members)
         and exists(select 1 from public.wtodo_members w where w.id = v_old.owner) then
        -- not the owner: only the subtasks are taken, and none may be removed
        v_subs := case when jsonb_typeof(x->'subs') = 'array' then x->'subs' else '[]'::jsonb end;
        if exists(select 1 from jsonb_array_elements(case when jsonb_typeof(v_old.data->'subs') = 'array' then v_old.data->'subs' else '[]'::jsonb end) o
                  where not exists(select 1 from jsonb_array_elements(v_subs) n where n->>'id' = o->>'id')) then
          continue;
        end if;
        update public.wtodo_collab c
           set data = case when jsonb_array_length(v_subs) > 0 then v_old.data || jsonb_build_object('subs', v_subs) else v_old.data - 'subs' end,
               updated_at = v_at
         where c.id = v_id;
        continue;
      end if;
    end if;
    v_owner := case when v_admin and (x->>'owner') = any(v_mem) then x->>'owner'
                    when p_member = any(v_mem) then p_member else null end;
    insert into public.wtodo_collab(id, members, d_from, d_to, data, updated_at, owner)
    values (v_id, v_mem, v_from, v_to, x - 'id' - 'members' - 'start' - 'end' - 'owner', v_at, v_owner)
    on conflict (id) do update set members = excluded.members, d_from = excluded.d_from, d_to = excluded.d_to,
      data = excluded.data, updated_at = excluded.updated_at;
  end loop;
  delete from public.wtodo_collab c
  where c.id in (select jsonb_array_elements_text(coalesce(p_del, '[]'::jsonb))) and p_member = any(c.members)
    and (v_admin or c.owner is null or c.owner = p_member or not (c.owner = any(c.members))
         or not exists(select 1 from public.wtodo_members w where w.id = c.owner));
  return v_at;
end $function$;
