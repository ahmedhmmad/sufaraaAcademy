-- spec/85 (بطلب المالك 2026-11-28، التوصيات ق-1 إلى ق-5 كلها (أ)): إصدار كتاب أو تعميم بمحتوى ملف Word أو Excel أو PDF.
-- الاستيراد يحوّل الملف إلى كتل النص نفسها (D143) في الخادم دون حفظ الملف، فلا جدول جديد؛ ترتفع الحدود فقط:
--   الجدول من 50 صفاً و10 أعمدة إلى 300 صف و15 عموداً (ق-2)، والصور من 5 إلى 20 للكتاب (ق-4). الخلية 500 حرف والكتل 300 كما هي.

create or replace function private.letter_body_ok(p_body jsonb) returns boolean
language sql immutable set search_path = ''
as $$
  select not exists (
    select 1 from jsonb_array_elements(p_body) b
    where jsonb_typeof(b) <> 'object'
       or coalesce(b ->> 't', '') not in ('h', 'p', 'li', 'ul', 'tbl', 'img')
       or (b ->> 't' in ('h', 'p', 'li', 'ul') and (jsonb_typeof(b -> 'x') is distinct from 'string' or char_length(b ->> 'x') > 4000))
       or (b ? 'align' and b ->> 'align' is distinct from 'center')
       or (b ->> 't' = 'img' and (jsonb_typeof(b -> 'n') is distinct from 'number' or (b ->> 'n')::numeric not between 1 and 20))
       or (b ->> 't' = 'tbl' and (jsonb_typeof(b -> 'rows') is distinct from 'array' or jsonb_array_length(b -> 'rows') not between 1 and 300
           or exists (select 1 from jsonb_array_elements(b -> 'rows') r
                      where jsonb_typeof(r) <> 'array' or jsonb_array_length(r) not between 1 and 15
                         or exists (select 1 from jsonb_array_elements(r) c where jsonb_typeof(c) <> 'string' or char_length(c #>> '{}') > 500))))
  )
$$;

create or replace function private.add_letter_image(p_letter uuid, p_file_key text, p_file_name text, p_file_size int, p_file_mime text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare i public.letter_images; v_n int;
begin
  perform 1 from public.letters where id = p_letter for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_attach_letter_image(p_letter) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  if (select count(*) from public.letter_images where letter_id = p_letter) >= 20 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file'), 'reason', 'too_many_letter_images'));
  end if;
  -- أصغر رقم غير مستعمل، فحذف صورة لا يغيّر أرقام غيرها في النص
  select min(g) into v_n from generate_series(1, 20) g where not exists (select 1 from public.letter_images x where x.letter_id = p_letter and x.n = g);
  begin
    insert into public.letter_images (letter_id, n, file_key, file_name, file_size, file_mime, uploaded_by)
    values (p_letter, v_n, p_file_key, p_file_name, p_file_size, p_file_mime, (select auth.uid())) returning * into i;
  exception when check_violation or not_null_violation or unique_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file')));
  end;
  return jsonb_build_object('id', i.id, 'n', i.n, 'file_name', i.file_name, 'width', i.width, 'caption', i.caption);
end
$$;
