-- Tasks shared between members ("collaborators"). One row per task, so two people editing
-- different tasks never overwrite each other, and a member is only ever sent the tasks they are on.
create table public.wtodo_collab(
  id text primary key check (id ~ '^[0-9a-z]{4,40}$'),
  members text[] not null check (cardinality(members) between 1 and 30),
  d_from date not null,
  d_to date not null check (d_to >= d_from and d_to <= d_from + 366),
  data jsonb not null check (jsonb_typeof(data) = 'object'),
  updated_at timestamptz not null default now()
);
create index wtodo_collab_members on public.wtodo_collab using gin (members);
alter table public.wtodo_collab enable row level security;
revoke all on public.wtodo_collab from anon, authenticated;

create or replace function public.wtodo_collab_get(p_member text, p_pin text, p_from text, p_to text)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to ''
as $function$
begin
  if not coalesce(public.wtodo_auth(p_member, p_pin), false) then perform pg_sleep(0.4); raise exception 'forbidden'; end if;
  if coalesce(p_from,'') !~ '^\d{4}-\d\d-\d\d$' or coalesce(p_to,'') !~ '^\d{4}-\d\d-\d\d$' then raise exception 'bad_range'; end if;
  return jsonb_build_object('tasks', (
    select coalesce(jsonb_agg(c.data || jsonb_build_object('id', c.id, 'members', to_jsonb(c.members),
             'start', to_char(c.d_from, 'YYYY-MM-DD'), 'end', to_char(c.d_to, 'YYYY-MM-DD')) order by c.d_from, c.id), '[]'::jsonb)
    from public.wtodo_collab c
    where p_member = any(c.members) and c.d_from <= p_to::date and c.d_to >= p_from::date));
end $function$;

-- p_up: tasks to add or change, p_del: ids to delete. A task that already exists can only be
-- changed or deleted by someone on it; anyone may start a new one with members of their choice.
create or replace function public.wtodo_collab_sync(p_member text, p_pin text, p_up jsonb, p_del jsonb)
 returns timestamp with time zone
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_at timestamptz := now(); x jsonb; v_id text; v_mem text[]; v_from date; v_to date;
begin
  if not coalesce(public.wtodo_auth(p_member, p_pin), false) then perform pg_sleep(0.4); raise exception 'forbidden'; end if;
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
    -- someone taken off a task may still have it on screen; their edit is dropped, not an error
    if exists(select 1 from public.wtodo_collab c where c.id = v_id and not (p_member = any(c.members))) then continue; end if;
    insert into public.wtodo_collab(id, members, d_from, d_to, data, updated_at)
    values (v_id, v_mem, v_from, v_to, x - 'id' - 'members' - 'start' - 'end', v_at)
    on conflict (id) do update set members = excluded.members, d_from = excluded.d_from, d_to = excluded.d_to,
      data = excluded.data, updated_at = excluded.updated_at;
  end loop;
  delete from public.wtodo_collab c
  where c.id in (select jsonb_array_elements_text(coalesce(p_del, '[]'::jsonb))) and p_member = any(c.members);
  return v_at;
end $function$;

revoke all on function public.wtodo_collab_get(text, text, text, text) from public;
revoke all on function public.wtodo_collab_sync(text, text, jsonb, jsonb) from public;
grant execute on function public.wtodo_collab_get(text, text, text, text) to anon, authenticated;
grant execute on function public.wtodo_collab_sync(text, text, jsonb, jsonb) to anon, authenticated;
