-- Admin rights for chosen members.
-- Until now the only way into admin mode was the one admin PIN. The holder of that PIN (the owner)
-- can now mark a member as an admin; that member then works in admin mode with their own PIN.
-- A member admin proves it with the credential 'm:<member id>:<member pin>', passed wherever the
-- admin PIN is passed today, so every existing function accepts it through wtodo_is_admin.
-- Only the owner can give or take away admin rights and delete members.
-- Rollback: drop wtodo_set_admin, wtodo_admins, wtodo_my_admin; restore wtodo_is_admin and
-- wtodo_remove to check the admin PIN only; drop wtodo_is_owner; drop column is_admin.

alter table public.wtodo_members add column if not exists is_admin boolean not null default false;

create or replace function public.wtodo_is_owner(p_pin text)
returns boolean language sql stable security definer set search_path to '' as $function$
  select exists(select 1 from public.wtodo_admin a where a.pin_hash = extensions.crypt(coalesce(p_pin,''), a.pin_hash));
$function$;
revoke all on function public.wtodo_is_owner(text) from public, anon, authenticated;

create or replace function public.wtodo_is_admin(p_pin text)
returns boolean language sql stable security definer set search_path to '' as $function$
  select public.wtodo_is_owner(p_pin)
      or exists(select 1 from public.wtodo_members m
                where coalesce(p_pin,'') ~ '^m:[0-9a-z]+:\d{4,8}$' and m.is_admin
                  and m.id = split_part(p_pin, ':', 2)
                  and m.pin_hash = extensions.crypt(split_part(p_pin, ':', 3), m.pin_hash));
$function$;

-- does this member hold admin rights? Asked with the member's own PIN, right after log-in.
create or replace function public.wtodo_my_admin(p_member text, p_pin text)
returns boolean language sql stable security definer set search_path to '' as $function$
  select exists(select 1 from public.wtodo_members m
                where m.id = p_member and m.is_admin and m.pin_hash = extensions.crypt(coalesce(p_pin,''), m.pin_hash));
$function$;
revoke all on function public.wtodo_my_admin(text, text) from public;
grant execute on function public.wtodo_my_admin(text, text) to anon, authenticated;

-- who holds admin rights: for any admin to see
create or replace function public.wtodo_admins(p_admin text)
returns jsonb language plpgsql stable security definer set search_path to '' as $function$
begin
  if not public.wtodo_is_admin(p_admin) then raise exception 'forbidden'; end if;
  return (select coalesce(jsonb_agg(m.id order by m.created_at), '[]'::jsonb) from public.wtodo_members m where m.is_admin);
end $function$;
revoke all on function public.wtodo_admins(text) from public;
grant execute on function public.wtodo_admins(text) to anon, authenticated;

-- give or take away admin rights: the owner only
create or replace function public.wtodo_set_admin(p_admin text, p_member text, p_on boolean)
returns void language plpgsql security definer set search_path to '' as $function$
begin
  if not public.wtodo_is_owner(p_admin) then perform pg_sleep(0.4); raise exception 'forbidden'; end if;
  update public.wtodo_members set is_admin = coalesce(p_on, false) where id = p_member;
  if not found then raise exception 'no_member'; end if;
end $function$;
revoke all on function public.wtodo_set_admin(text, text, boolean) from public;
grant execute on function public.wtodo_set_admin(text, text, boolean) to anon, authenticated;

-- deleting a member cannot be undone, so it stays with the owner
create or replace function public.wtodo_remove(p_admin text, p_member text)
returns void language plpgsql security definer set search_path to '' as $function$
begin
  if not public.wtodo_is_owner(p_admin) then perform pg_sleep(0.4); raise exception 'forbidden'; end if;
  delete from public.wtodo_members where id = p_member;
end $function$;
