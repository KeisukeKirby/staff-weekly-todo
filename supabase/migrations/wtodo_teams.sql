-- Teams: members of the same team may look at each other's boards (read only).
-- Until now a member could read only their own data; only admins saw anyone else's.
-- A member proves who they are with the credential 'm:<own id>:<own pin>' (the same form member
-- admins use) passed as p_pin when reading a teammate's data. Only the two read functions accept
-- it, so a teammate can never write: wtodo_put and wtodo_collab_sync still go through wtodo_auth.
-- Team names are not secret (the member list is public too), so wtodo_teams needs no PIN.
-- Rollback: restore wtodo_get and wtodo_collab_get to check wtodo_auth only; drop wtodo_peer,
-- wtodo_teams, wtodo_set_team; drop column team.

alter table public.wtodo_members add column if not exists team text;

create or replace function public.wtodo_peer(p_member text, p_pin text)
returns boolean language sql stable security definer set search_path to '' as $function$
  select exists(select 1 from public.wtodo_members v join public.wtodo_members m on m.team = v.team
                where coalesce(p_pin,'') ~ '^m:[0-9a-z]+:\d{4,8}$'
                  and v.id = split_part(p_pin, ':', 2) and coalesce(v.team,'') <> ''
                  and m.id = p_member
                  and v.pin_hash = extensions.crypt(split_part(p_pin, ':', 3), v.pin_hash));
$function$;
revoke all on function public.wtodo_peer(text, text) from public, anon, authenticated;

create or replace function public.wtodo_get(p_member text, p_pin text, p_kind text)
returns jsonb language plpgsql stable security definer set search_path to '' as $function$
begin
  if not (coalesce(public.wtodo_auth(p_member, p_pin), false) or public.wtodo_peer(p_member, p_pin)) then raise exception 'forbidden'; end if;
  return (select d.data from public.wtodo_docs d where d.member_id = p_member and d.kind = p_kind);
end $function$;

create or replace function public.wtodo_collab_get(p_member text, p_pin text, p_from text, p_to text)
returns jsonb language plpgsql stable security definer set search_path to '' as $function$
begin
  if not (coalesce(public.wtodo_auth(p_member, p_pin), false) or public.wtodo_peer(p_member, p_pin)) then perform pg_sleep(0.4); raise exception 'forbidden'; end if;
  if coalesce(p_from,'') !~ '^\d{4}-\d\d-\d\d$' or coalesce(p_to,'') !~ '^\d{4}-\d\d-\d\d$' then raise exception 'bad_range'; end if;
  return jsonb_build_object('tasks', (
    select coalesce(jsonb_agg(c.data || jsonb_build_object('id', c.id, 'members', to_jsonb(c.members),
             'start', to_char(c.d_from, 'YYYY-MM-DD'), 'end', to_char(c.d_to, 'YYYY-MM-DD'))
             || case when c.owner is null then '{}'::jsonb else jsonb_build_object('owner', c.owner) end order by c.d_from, c.id), '[]'::jsonb)
    from public.wtodo_collab c
    where p_member = any(c.members) and c.d_from <= p_to::date and c.d_to >= p_from::date));
end $function$;

-- who is on which team: {member id: team name}
create or replace function public.wtodo_teams()
returns jsonb language sql stable security definer set search_path to '' as $function$
  select coalesce(jsonb_object_agg(m.id, m.team), '{}'::jsonb) from public.wtodo_members m where coalesce(m.team,'') <> '';
$function$;
grant execute on function public.wtodo_teams() to anon, authenticated;

-- an admin puts a member on a team; an empty name takes them off
create or replace function public.wtodo_set_team(p_admin text, p_member text, p_team text)
returns void language plpgsql security definer set search_path to '' as $function$
begin
  if not public.wtodo_is_admin(p_admin) then perform pg_sleep(0.4); raise exception 'forbidden'; end if;
  update public.wtodo_members set team = nullif(left(btrim(coalesce(p_team,'')), 30), '') where id = p_member;
  if not found then raise exception 'no_member'; end if;
end $function$;
grant execute on function public.wtodo_set_team(text, text, text) to anon, authenticated;
