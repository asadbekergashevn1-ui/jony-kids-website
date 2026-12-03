-- ============================================================================
--  Jony Kids — jk_leads jadvaliga reklama belgilari uchun bitta ustun
--  Supabase -> SQL Editor -> shu matnni qo'yib "Run" bosing. Bir marta.
--  Xavfsiz: mavjud ustunlar va qatorlarga tegmaydi, qayta ishga tushirsa ham
--  xato bermaydi (if not exists).
-- ============================================================================

-- 1) Ustunning o'zi.
--    Nega jsonb: fbp, fbc, utm_* va event_id bitta joyda turadi, kelajakda
--    yangi belgi qo'shilsa jadval sxemasini yana o'zgartirish kerak bo'lmaydi.
alter table public.jk_leads
  add column if not exists attrib jsonb;

comment on column public.jk_leads.attrib is
  'Reklama belgilari: {fbp, fbc, source, utm_source, utm_medium, utm_campaign, utm_content, lead_event_id}. Shaxsiy ma''lumot saqlanmaydi. lead_event_id — Meta CAPI uchun deduplikatsiya kaliti.';

-- 2) Saytdagi forma anon kalit bilan yozadi — shu ustunga ham yozish huquqi.
--    (Agar loyihada ustun darajasidagi GRANT ishlatilmasa, bu qator shunchaki
--     hech narsani o'zgartirmaydi va xato ham bermaydi.)
grant insert (attrib) on public.jk_leads to anon;

-- 3) Kampaniya bo'yicha hisobot tez ishlashi uchun indekslar.
create index if not exists jk_leads_attrib_campaign_idx
  on public.jk_leads ((attrib ->> 'utm_campaign'));

create index if not exists jk_leads_attrib_source_idx
  on public.jk_leads ((attrib ->> 'source'));

-- 4) Meta CAPI deduplikatsiyasi uchun: bitta event_id ikki marta bo'lmasin.
--    Qiymat null bo'lgan qatorlarga ta'sir qilmaydi.
create unique index if not exists jk_leads_lead_event_id_uidx
  on public.jk_leads ((attrib ->> 'lead_event_id'))
  where attrib ->> 'lead_event_id' is not null;


-- ============================================================================
--  TEKSHIRISH — yuqoridagi bajarilgandan keyin ishga tushiring
-- ============================================================================

-- Ustun paydo bo'ldimi?
-- select column_name, data_type
--   from information_schema.columns
--  where table_name = 'jk_leads' and column_name = 'attrib';

-- Qaysi kampaniya qancha lid keltirdi (test arizadan keyin)?
-- select attrib ->> 'utm_campaign' as kampaniya,
--        attrib ->> 'source'       as manba,
--        count(*)                  as lidlar
--   from public.jk_leads
--  where created_at > now() - interval '30 days'
--  group by 1, 2
--  order by lidlar desc;

-- Meta klikidan kelgan lidlar (fbc bor):
-- select created_at, name, phone, attrib ->> 'utm_campaign' as kampaniya
--   from public.jk_leads
--  where attrib ->> 'fbc' is not null
--  order by created_at desc
--  limit 50;
