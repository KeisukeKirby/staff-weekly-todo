-- Shared events (shown on everyone's board) may be saved by any member, not only the admin.
-- wtodo_shared_put stays as it is for pages still open on the older release.
create or replace function public.wtodo_shared_put_m(p_member text, p_pin text, p_kind text, p_data jsonb)
 returns timestamp with time zone
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_at timestamptz := now();
begin
  if not coalesce(public.wtodo_auth(p_member, p_pin), false) then perform pg_sleep(0.4); raise exception 'forbidden'; end if;
  if p_kind is null or p_kind !~ '^w:[0-9a-z-]{1,20}$' then raise exception 'bad_kind'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' or pg_column_size(p_data) > 100000 then raise exception 'bad_data'; end if;
  -- a page older than the stored data would drop fields it does not know about
  if exists(select 1 from public.wtodo_shared d where d.kind = p_kind
            and public.wtodo_v(d.data) > public.wtodo_v(p_data)) then
    raise exception 'stale_client';
  end if;
  insert into public.wtodo_shared(kind, data, updated_at) values (p_kind, p_data, v_at)
  on conflict (kind) do update set data = excluded.data, updated_at = excluded.updated_at;
  return v_at;
end $function$;
revoke all on function public.wtodo_shared_put_m(text, text, text, jsonb) from public;
grant execute on function public.wtodo_shared_put_m(text, text, text, jsonb) to anon, authenticated;

-- Shared events that run over a date range are kept in one document, kind 'w:periods'.
-- The table only accepted week kinds, so saving one always failed.
alter table public.wtodo_shared drop constraint wtodo_shared_kind_check;
alter table public.wtodo_shared add constraint wtodo_shared_kind_check check (kind ~ '^w:(\d{4}-\d{2}-\d{2}|periods)$');
