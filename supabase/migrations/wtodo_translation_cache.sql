-- Display-only translations of what members typed. The source text is never stored, only its hash.
create table public.wtodo_tr(
  src_hash text not null,
  lang text not null check (lang in ('ja','en','th')),
  text text not null,
  at timestamptz not null default now(),
  primary key (src_hash, lang)
);
alter table public.wtodo_tr enable row level security;
revoke all on public.wtodo_tr from anon, authenticated;

-- Characters sent to the API per day. Anyone with the URL can register, so spending needs a ceiling.
create table public.wtodo_tr_usage(day date primary key, chars int not null default 0);
alter table public.wtodo_tr_usage enable row level security;
revoke all on public.wtodo_tr_usage from anon, authenticated;

-- [cached translation or null, ...] in the order of p_texts
create function public.wtodo_tr_lookup(p_member text, p_pin text, p_lang text, p_texts jsonb) returns jsonb
language plpgsql security definer set search_path to '' as $$
begin
  if not coalesce(public.wtodo_auth(p_member, p_pin), false) then perform pg_sleep(0.4); raise exception 'forbidden'; end if;
  return (select coalesce(jsonb_agg(c.text order by e.n), '[]'::jsonb)
          from jsonb_array_elements_text(p_texts) with ordinality e(t, n)
          left join public.wtodo_tr c on c.lang = p_lang and c.src_hash = encode(sha256(convert_to(e.t, 'UTF8')), 'hex'));
end $$;

create function public.wtodo_tr_reserve(p_chars int, p_cap int) returns boolean
language plpgsql security definer set search_path to '' as $$
declare v int;
begin
  insert into public.wtodo_tr_usage(day, chars) values ((now() at time zone 'Asia/Bangkok')::date, 0) on conflict (day) do nothing;
  update public.wtodo_tr_usage set chars = chars + p_chars
    where day = (now() at time zone 'Asia/Bangkok')::date and chars + p_chars <= p_cap returning chars into v;
  return v is not null;
end $$;

-- p_rows: [{"s": source, "t": translation}, ...]
create function public.wtodo_tr_store(p_lang text, p_rows jsonb) returns void
language plpgsql security definer set search_path to '' as $$
begin
  insert into public.wtodo_tr(src_hash, lang, text)
    select distinct on (1) encode(sha256(convert_to(r->>'s', 'UTF8')), 'hex'), p_lang, r->>'t' from jsonb_array_elements(p_rows) r
    on conflict (src_hash, lang) do update set text = excluded.text, at = now();
  if random() < 0.05 then delete from public.wtodo_tr where at < now() - interval '180 days'; end if;
end $$;

revoke execute on function public.wtodo_tr_lookup(text, text, text, jsonb) from public, anon, authenticated;
revoke execute on function public.wtodo_tr_reserve(int, int) from public, anon, authenticated;
revoke execute on function public.wtodo_tr_store(text, jsonb) from public, anon, authenticated;
grant execute on function public.wtodo_tr_lookup(text, text, text, jsonb) to service_role;
grant execute on function public.wtodo_tr_reserve(int, int) to service_role;
grant execute on function public.wtodo_tr_store(text, jsonb) to service_role;
