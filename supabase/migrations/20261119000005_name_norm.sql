-- spec/47 (D129، بطلب المالك 2026-11-19): توحيد كتابة الأسماء العربية في البحث والمطابقة: «إسلام» = «اسلام»، «أحمد» = «احمد».
-- للمقارنة فقط؛ الاسم يُحفظ ويُعرض كما كُتب. الدالة نفسها في الواجهة (lib/arabic.ts) ويطابقها اختبار.
-- القواعد: حذف التشكيل والتطويل، أ إ آ ٱ ← ا، ة ← ه، ى ← ي، ؤ ← و، ئ ← ي، «عبد/ابو/ابي» تلتصق بما بعدها، المسافات الزائدة.
create or replace function private.norm_ar_name(p text) returns text
language sql immutable parallel safe set search_path = ''
as $$
  select btrim(regexp_replace(
    regexp_replace(translate(regexp_replace(coalesce(p, ''), '[ً-ْٰـ]', '', 'g'), 'أإآٱةىؤئ', 'ااااهيوي'), '\s+', ' ', 'g'),
    '(^| )(عبد|ابو|ابي) ', '\1\2', 'g'))
$$;

-- الاسم الموحَّد للبحث، محسوب من الاسم، بفهرس للبحث الجزئي
alter table public.profiles add column name_norm text generated always as (private.norm_ar_name(full_name)) stored;
create index profiles_name_norm_trgm on public.profiles using gin (name_norm extensions.gin_trgm_ops);
grant select (name_norm) on public.profiles to authenticated;

-- لاستعمال العملاء (البحث في قوائم تأتي من الخادم)
create function public.norm_ar_name(p text) returns text
language sql immutable parallel safe security invoker set search_path = '' as $$ select private.norm_ar_name(p) $$;
revoke all on function public.norm_ar_name(text) from public, anon;
grant execute on function public.norm_ar_name(text) to authenticated;

-- بحث التعاميم والكتب والمحاضر بالعنوان والموضوع موحَّدَين (D129)
create or replace function private.letters_page(p_group text, p_tab text, p_q text, p_limit int, p_offset int) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_mgr boolean := private.can_manage_documents('circular');
  v_kinds text[] := case p_group when 'minutes' then array['minutes'] else array['circular', 'letter'] end;
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
  v_lim int := least(greatest(coalesce(p_limit, 20), 1), 50);
  v_rows jsonb;
begin
  if not private.current_user_active() then return jsonb_build_object('items', '[]'::jsonb, 'has_more', false); end if;
  select coalesce(jsonb_agg(private.letter_light(x.l) order by x.sort_at desc), '[]'::jsonb) into v_rows
  from (
    select l, coalesce(l.issued_at, l.created_at) as sort_at
    from public.letters l
    where l.kind = any (v_kinds)
      and (v_q is null or private.norm_ar_name(l.title) ilike '%' || private.norm_ar_name(v_q) || '%'
           or private.norm_ar_name(l.subject) ilike '%' || private.norm_ar_name(v_q) || '%' or l.ref_number ilike '%' || v_q || '%')
      and case p_tab
        when 'inbox' then l.status = 'issued' and exists (select 1 from public.letter_recipients r where r.letter_id = l.id and r.user_id = v_me)
        when 'outbox' then l.status in ('issued', 'issuing') and (v_mgr or l.created_by = v_me)
        -- المحاضر: الصادرة والواردة معاً
        when 'issued' then l.status in ('issued', 'issuing') and (v_mgr or l.created_by = v_me
          or exists (select 1 from public.letter_recipients r where r.letter_id = l.id and r.user_id = v_me))
        when 'drafts' then l.status = 'draft' and (v_mgr or l.created_by = v_me or exists (select 1 from public.letter_signers s where s.letter_id = l.id and s.user_id = v_me))
        when 'cancelled' then l.status = 'cancelled' and (v_mgr or l.created_by = v_me
          or exists (select 1 from public.letter_recipients r where r.letter_id = l.id and r.user_id = v_me))
        else false end
    order by coalesce(l.issued_at, l.created_at) desc
    limit v_lim + 1 offset greatest(coalesce(p_offset, 0), 0)
  ) x;
  return jsonb_build_object(
    'items', coalesce((select jsonb_agg(e) from (select e from jsonb_array_elements(v_rows) with ordinality t(e, n) where n <= v_lim order by n) z), '[]'::jsonb),
    'has_more', jsonb_array_length(v_rows) > v_lim);
end
$$;
