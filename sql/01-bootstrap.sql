-- ============================================================================
--  JONY KIDS — 1-BOSQICH: bazani noldan tiklash
--  ---------------------------------------------------------------------------
--  Nima qiladi:
--    · jk_leads   — arizalar jadvali (saytdagi forma shu yerga yozadi)
--    · jk_events  — ichki analitika jadvali
--    · RLS        — saytdan faqat YOZISH mumkin, o'qish faqat adminlarga
--    · Admin tizimi — Supabase Auth + 5 ta RPC (panel shularni chaqiradi)
--    · Birinchi admin — eng pastda, telefon/parolni O'ZINGIZ yozasiz
--
--  QANDAY ISHLATISH:
--    1. Eng pastdagi «BIRINCHI ADMIN» qismida telefon, parol va ismni yozing
--    2. Supabase -> SQL Editor -> shu faylni to'liq qo'ying -> Run
--    3. Oxirida tekshiruv natijasi chiqadi
--
--  Qayta ishga tushirsa ham xato bermaydi (hamma joyda if not exists).
-- ============================================================================

create extension if not exists pgcrypto with schema extensions;


-- ============================================================================
--  1. ARIZALAR
-- ============================================================================

create table if not exists public.jk_leads (
  id          bigint generated always as identity primary key,
  created_at  timestamptz not null default now(),
  name        text,
  phone       text,
  course      text,
  in_termiz   text,
  session_id  text,
  source      text,
  page_url    text,
  user_agent  text,
  note        text,
  stage       text not null default 'inbox',
  attrib      jsonb
);

-- panel faqat shu 6 bosqichni biladi
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'jk_leads_stage_chk') then
    alter table public.jk_leads add constraint jk_leads_stage_chk
      check (stage in ('inbox','think','no_answer','bought','rejected','archive'));
  end if;
end $$;

comment on column public.jk_leads.attrib is
  'Reklama belgilari: {fbp, fbc, source, utm_*, lead_event_id}. Shaxsiy ma''lumot saqlanmaydi.';

create index if not exists jk_leads_created_idx  on public.jk_leads (created_at desc);
create index if not exists jk_leads_stage_idx    on public.jk_leads (stage);
create index if not exists jk_leads_campaign_idx on public.jk_leads ((attrib ->> 'utm_campaign'));
create index if not exists jk_leads_adsource_idx on public.jk_leads ((attrib ->> 'source'));

-- Meta CAPI deduplikatsiyasi: bitta event_id ikki marta bo'lmasin
create unique index if not exists jk_leads_event_id_uidx
  on public.jk_leads ((attrib ->> 'lead_event_id'))
  where attrib ->> 'lead_event_id' is not null;


-- ============================================================================
--  2. ICHKI ANALITIKA
-- ============================================================================

create table if not exists public.jk_events (
  id            bigint generated always as identity primary key,
  created_at    timestamptz not null default now(),
  session_id    text,
  visitor_id    text,
  type          text not null,
  name          text,
  value         numeric,
  path          text,
  el            text,
  source        text,
  referrer      text,
  utm_source    text,
  utm_medium    text,
  utm_campaign  text,
  utm_content   text,
  device        text,
  os            text,
  browser       text,
  inapp         text,
  country       text
);

create index if not exists jk_events_created_idx  on public.jk_events (created_at desc);
create index if not exists jk_events_type_idx     on public.jk_events (type);
create index if not exists jk_events_session_idx  on public.jk_events (session_id);
create index if not exists jk_events_visitor_idx  on public.jk_events (visitor_id);


-- ============================================================================
--  3. ADMINLAR RO'YXATI
--     auth.users — Supabase'ning o'z jadvali (parol shu yerda, shifrlangan).
--     jk_admins  — kim admin ekanini belgilaydi. Qatori o'chsa — admin emas.
-- ============================================================================

create table if not exists public.jk_admins (
  user_id     uuid primary key references auth.users(id) on delete cascade,
  name        text,
  phone       text,
  created_at  timestamptz not null default now()
);


-- ============================================================================
--  4. RLS — kim nima qila oladi
--     Saytdagi anon kalit: FAQAT yangi qator qo'sha oladi (ariza/analitika).
--     O'qish, tahrirlash, o'chirish: faqat adminlar.
-- ============================================================================

-- jk_is_admin() siyosatlar ichida ishlatiladi, shuning uchun avval u.
create or replace function public.jk_is_admin()
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select exists (select 1 from public.jk_admins a where a.user_id = auth.uid());
$$;

grant execute on function public.jk_is_admin() to anon, authenticated;

alter table public.jk_leads  enable row level security;
alter table public.jk_events enable row level security;
alter table public.jk_admins enable row level security;

drop policy if exists jk_leads_insert_any   on public.jk_leads;
drop policy if exists jk_leads_admin_select on public.jk_leads;
drop policy if exists jk_leads_admin_update on public.jk_leads;
drop policy if exists jk_leads_admin_delete on public.jk_leads;

create policy jk_leads_insert_any   on public.jk_leads for insert to anon, authenticated with check (true);
create policy jk_leads_admin_select on public.jk_leads for select to authenticated using (public.jk_is_admin());
create policy jk_leads_admin_update on public.jk_leads for update to authenticated using (public.jk_is_admin()) with check (public.jk_is_admin());
create policy jk_leads_admin_delete on public.jk_leads for delete to authenticated using (public.jk_is_admin());

drop policy if exists jk_events_insert_any   on public.jk_events;
drop policy if exists jk_events_admin_select on public.jk_events;

create policy jk_events_insert_any   on public.jk_events for insert to anon, authenticated with check (true);
create policy jk_events_admin_select on public.jk_events for select to authenticated using (public.jk_is_admin());

drop policy if exists jk_admins_admin_select on public.jk_admins;
create policy jk_admins_admin_select on public.jk_admins for select to authenticated using (public.jk_is_admin());

-- PostgREST uchun jadval huquqlari (RLS'dan tashqari bular ham kerak)
grant usage on schema public to anon, authenticated;
grant insert on public.jk_leads, public.jk_events to anon, authenticated;
grant select, update, delete on public.jk_leads to authenticated;
grant select on public.jk_events, public.jk_admins to authenticated;
grant usage, select on all sequences in schema public to anon, authenticated;


-- ============================================================================
--  5. ADMIN YARATISHNING ICHKI QISMI
--     Bu funksiya auth.users ichiga yozadi, shuning uchun tashqariga OCHILMAYDI.
--     Telefon -> «<raqamlar>@jony.admin» sintetik email (panel shunday kiritadi).
-- ============================================================================

create or replace function public.jk__identity(p_user uuid, p_email text)
returns void
language plpgsql
security definer
set search_path = public, auth, extensions
as $$
declare
  has_provider_id boolean;
begin
  -- auth.identities tuzilishi Supabase versiyasiga qarab farq qiladi
  select exists (
    select 1 from information_schema.columns
     where table_schema = 'auth' and table_name = 'identities' and column_name = 'provider_id'
  ) into has_provider_id;

  if has_provider_id then
    insert into auth.identities (id, provider_id, user_id, identity_data, provider,
                                 last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), p_user::text, p_user,
            jsonb_build_object('sub', p_user::text, 'email', p_email, 'email_verified', true),
            'email', now(), now(), now());
  else
    insert into auth.identities (id, user_id, identity_data, provider,
                                 last_sign_in_at, created_at, updated_at)
    values (p_user::text, p_user,
            jsonb_build_object('sub', p_user::text, 'email', p_email),
            'email', now(), now(), now());
  end if;
end $$;

create or replace function public.jk__create_admin(p_phone text, p_password text, p_name text)
returns uuid
language plpgsql
security definer
set search_path = public, auth, extensions
as $$
declare
  v_digits text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
  v_email  text;
  v_id     uuid := gen_random_uuid();
begin
  if length(v_digits) < 7 then raise exception 'bad_phone'; end if;
  if length(coalesce(p_password, '')) < 6 then raise exception 'bad_password'; end if;

  v_email := v_digits || '@jony.admin';
  if exists (select 1 from auth.users u where u.email = v_email) then
    raise exception 'phone_exists';
  end if;

  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password,
    email_confirmed_at, created_at, updated_at,
    raw_app_meta_data, raw_user_meta_data,
    confirmation_token, recovery_token, email_change_token_new, email_change
  ) values (
    '00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated',
    v_email, extensions.crypt(p_password, extensions.gen_salt('bf')),
    now(), now(), now(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    jsonb_build_object('name', p_name, 'phone', p_phone),
    '', '', '', ''
  );

  perform public.jk__identity(v_id, v_email);

  insert into public.jk_admins (user_id, name, phone) values (v_id, p_name, p_phone);
  return v_id;
end $$;

-- ichki funksiyalar API orqali chaqirilmasin
revoke all on function public.jk__identity(uuid, text)            from public, anon, authenticated;
revoke all on function public.jk__create_admin(text, text, text)  from public, anon, authenticated;


-- ============================================================================
--  6. PANEL CHAQIRADIGAN RPC'LAR
-- ============================================================================

-- ---- ro'yxat: user_id, name, phone, email, is_self ----
create or replace function public.jk_admin_list()
returns table (user_id uuid, name text, phone text, email text, is_self boolean)
language plpgsql
security definer
set search_path = public, auth
as $$
#variable_conflict use_column
begin
  if not public.jk_is_admin() then raise exception 'not_admin'; end if;
  return query
    select a.user_id, a.name, a.phone, u.email::text, (a.user_id = auth.uid())
      from public.jk_admins a
      join auth.users u on u.id = a.user_id
     order by a.created_at;
end $$;

-- ---- qo'shish ----
create or replace function public.jk_admin_add(p_phone text, p_password text, p_name text)
returns uuid
language plpgsql
security definer
set search_path = public, auth
as $$
begin
  if not public.jk_is_admin() then raise exception 'not_admin'; end if;
  return public.jk__create_admin(p_phone, p_password, p_name);
end $$;

-- ---- tahrirlash (p_password bo'sh bo'lsa parol o'zgarmaydi) ----
create or replace function public.jk_admin_edit(p_user_id uuid, p_phone text, p_name text, p_password text)
returns void
language plpgsql
security definer
set search_path = public, auth, extensions
as $$
declare
  v_digits text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
  v_email  text;
begin
  if not public.jk_is_admin() then raise exception 'not_admin'; end if;
  if not exists (select 1 from public.jk_admins where user_id = p_user_id) then
    raise exception 'not_found';
  end if;
  if length(v_digits) < 7 then raise exception 'bad_phone'; end if;
  if coalesce(p_password, '') <> '' and length(p_password) < 6 then
    raise exception 'bad_password';
  end if;

  v_email := v_digits || '@jony.admin';
  if exists (select 1 from auth.users u where u.email = v_email and u.id <> p_user_id) then
    raise exception 'phone_exists';
  end if;

  update public.jk_admins set name = p_name, phone = p_phone where user_id = p_user_id;

  update auth.users
     set email          = v_email,
         raw_user_meta_data = jsonb_build_object('name', p_name, 'phone', p_phone),
         encrypted_password = case
             when coalesce(p_password, '') = '' then encrypted_password
             else extensions.crypt(p_password, extensions.gen_salt('bf'))
           end,
         updated_at     = now()
   where id = p_user_id;

  -- identity ichidagi email ham yangilansin
  update auth.identities
     set identity_data = identity_data || jsonb_build_object('email', v_email),
         updated_at    = now()
   where user_id = p_user_id and provider = 'email';
end $$;

-- ---- o'chirish ----
create or replace function public.jk_admin_remove(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
begin
  if not public.jk_is_admin() then raise exception 'not_admin'; end if;
  if p_user_id = auth.uid() then raise exception 'cannot_delete_self'; end if;
  if (select count(*) from public.jk_admins) <= 1 then raise exception 'last_admin'; end if;

  -- auth.users o'chsa, jk_admins va identities cascade bilan o'chadi
  delete from auth.users where id = p_user_id;
end $$;

grant execute on function public.jk_admin_list()                          to authenticated;
grant execute on function public.jk_admin_add(text, text, text)           to authenticated;
grant execute on function public.jk_admin_edit(uuid, text, text, text)    to authenticated;
grant execute on function public.jk_admin_remove(uuid)                    to authenticated;


-- ============================================================================
--  ⬇⬇⬇  BIRINCHI ADMIN — SHU YERNI O'ZGARTIRING  ⬇⬇⬇
--
--  Telefonni o'z raqamingizga, parolni o'zingiz xohlagan parolga almashtiring.
--  Parol kamida 6 belgi bo'lsin. Panelga shu telefon + parol bilan kirasiz.
-- ============================================================================

do $$
declare
  v_phone    text := '+998507173404';      --  <<< o'z telefoningiz
  v_password text := 'BU-YERGA-PAROL';     --  <<< parol (6+ belgi). Haqiqiy parol repoda saqlanmaydi.
  v_name     text := 'Asadbek';            --  <<< ismingiz
begin
  if exists (select 1 from public.jk_admins) then
    raise notice 'Admin allaqachon mavjud — yangi admin yaratilmadi.';
  else
    perform public.jk__create_admin(v_phone, v_password, v_name);
    raise notice 'Birinchi admin yaratildi: %', v_phone;
  end if;
end $$;


-- ============================================================================
--  TEKSHIRUV — natija jadval bo'lib chiqadi
-- ============================================================================

select 'jk_leads'  as jadval, count(*)::text as qatorlar from public.jk_leads
union all
select 'jk_events', count(*)::text from public.jk_events
union all
select 'jk_admins', count(*)::text from public.jk_admins
union all
select 'RLS yoqilgan', string_agg(relname, ', ' order by relname)
  from pg_class where relname in ('jk_leads','jk_events','jk_admins') and relrowsecurity
union all
select 'RPC funksiyalar', string_agg(proname, ', ' order by proname)
  from pg_proc where proname in
    ('jk_is_admin','jk_admin_list','jk_admin_add','jk_admin_edit','jk_admin_remove')
union all
select 'Admin emaili', string_agg(u.email::text, ', ')
  from public.jk_admins a join auth.users u on u.id = a.user_id;
