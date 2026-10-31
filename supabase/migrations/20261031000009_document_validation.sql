-- إنشاء وثيقة الأرشيف: التحقق من بيانات الملف في القاعدة (مراجعة 2026-10-31)
-- create_document قابلة للاستدعاء مباشرة عبر PostgREST (لا عبر مسار الرفع فقط)، فكان يمكن تمرير مفتاح ملف بأي صيغة،
-- ونوع محتوى لا يطابق الامتداد (يُقدَّم الملف به لاحقاً)، واسم ملف بفواصل مسار أو محارف تحكم، وحجم خارج الحد.
-- الآن تفرض الدالة ما يفرضه مسار الرفع: المفتاح <uuid>.<امتداد مسموح>، والنوع مشتق من الامتداد، والاسم بامتداد المفتاح
-- نفسه (1–200 حرف بلا / ولا \ ولا محارف تحكم)، والحجم 1 بايت – 15 م.ب، والجمهور معروف، والوسوم ≤ 10 بطول ≤ 40، والمركز نشط.

create or replace function private.create_document(
  p_category text, p_title text, p_doc_date date, p_summary text, p_tags text[], p_audience text, p_center uuid,
  p_file_key text, p_file_name text, p_file_size int, p_file_mime text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.archive_documents;
  v_year smallint;
  v_seq int;
  v_prefix text;
  v_ext text;
  v_mime text;
begin
  if p_category not in ('minutes', 'circular', 'plan') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('category')));
  end if;
  if not private.can_manage_documents(p_category) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'archive.manage'));
  end if;
  if p_center is not null and not exists (select 1 from public.centers where id = p_center and active) then perform private.raise_error('not_found'); end if;
  -- بيانات الملف يملكها الخادم: المفتاح بصيغة التخزين العشوائية، والنوع يطابق الامتداد، والاسم والحجم ضمن الحدود
  v_ext := lower(substring(coalesce(p_file_key, '') from '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.([a-z0-9]{2,5})$'));
  v_mime := case v_ext
    when 'pdf' then 'application/pdf'
    when 'doc' then 'application/msword'
    when 'docx' then 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
    when 'xls' then 'application/vnd.ms-excel'
    when 'xlsx' then 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
    when 'png' then 'image/png'
    when 'jpg' then 'image/jpeg'
    when 'jpeg' then 'image/jpeg'
    when 'webp' then 'image/webp'
  end;
  if v_mime is null or p_file_mime is distinct from v_mime
     or p_file_size is null or p_file_size not between 1 and 15 * 1024 * 1024
     or p_file_name is null or char_length(btrim(p_file_name)) not between 1 and 200
     or p_file_name ~ '[/\\[:cntrl:]]'
     or lower(substring(p_file_name from '\.([A-Za-z0-9]+)$')) is distinct from v_ext then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file')));
  end if;
  if p_audience is not null and p_audience not in ('management', 'supervisors', 'all_staff') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('audience')));
  end if;
  if cardinality(coalesce(p_tags, '{}')) > 10 or exists (select 1 from unnest(coalesce(p_tags, '{}')) t where char_length(t) > 40) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('tags')));
  end if;
  v_year := extract(year from coalesce(p_doc_date, current_date))::smallint;
  perform pg_advisory_xact_lock(hashtext('archive:' || p_category || ':' || v_year));
  select coalesce(max(seq), 0) + 1 into v_seq from public.archive_documents where category = p_category and doc_year = v_year;
  v_prefix := case p_category when 'minutes' then 'م' when 'circular' then 'ع' else 'خ' end;
  begin
    insert into public.archive_documents (category, doc_year, seq, ref_number, title, doc_date, summary, tags, audience, center_id, file_key, file_name, file_size, file_mime)
    values (p_category, v_year, v_seq, v_year || '-' || v_prefix || lpad(v_seq::text, 3, '0'), btrim(p_title), coalesce(p_doc_date, current_date),
            nullif(btrim(p_summary), ''), coalesce(p_tags, '{}'), coalesce(p_audience, 'supervisors'), p_center, p_file_key, p_file_name, p_file_size, p_file_mime)
    returning * into d;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title', 'audience', 'file')));
  end;
  return to_jsonb(d);
end
$$;
