-- D185 (3) (بطلب المالك 2026-11-26): «لم يحفظ» و«لم يراجع» لطالب حاضر.
-- تُحفظ في سجل حضوره لليوم (`missed`: new_memorization و/أو review)، فتصل مع الحضور في المسار نفسه دون اتصال
-- (student_attendance.record) ولا تمسّ student_work: لا تغيّر الإنجاز، ولا تُحسب يوم عمل ولا تسميعاً في لوحة الأوائل.
-- - العنصر في p_items يقبل "missed": [..] اختيارياً؛ وبدونه تبقى القيمة المحفوظة (النسخة المثبتة من التطبيق والويب القديم).
-- - الغائب لا «لم يحفظ» له، وتسجيل عمل من النوع نفسه في اليوم يُسقطه (العمل يغلب).
-- - list_circle_day ولقطة التطبيق تعرضانه. الدوال تُعدَّل من تعريفها الحالي (نمط D171) بعدد مواضع متحقَّق منه.

alter table public.student_attendance
  add column missed text[] not null default '{}'
  constraint student_attendance_missed_kinds check (missed <@ array['new_memorization', 'review']::text[]);

-- قراءة "missed" من العنصر: null إن غاب، وإلا مصفوفة أنواع صالحة بلا تكرار
create function private.missed_kinds(p jsonb) returns text[]
language plpgsql immutable set search_path = '' as $$
declare
  v text[];
begin
  if p is null or jsonb_typeof(p) = 'null' then return null; end if;
  if jsonb_typeof(p) <> 'array' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('missed')));
  end if;
  select coalesce(array_agg(distinct x order by x), '{}') into v from jsonb_array_elements_text(p) x;
  if not v <@ array['new_memorization', 'review']::text[] then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('missed')));
  end if;
  return v;
end
$$;
revoke all on function private.missed_kinds(jsonb) from public, anon;
grant execute on function private.missed_kinds(jsonb) to authenticated, service_role;

-- الغائب بلا «لم يحفظ»، والنوع المسجَّل له عمل في اليوم يسقط منه
create function private.student_attendance_missed_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status <> 'present' then
    new.missed := '{}';
  elsif cardinality(new.missed) > 0 then
    new.missed := array(
      select k from unnest(new.missed) k
       where not exists (select 1 from public.student_work w where w.student_id = new.student_id and w.work_date = new.work_date
                           and w.kind = k and w.voided_at is null)
       order by k);
  end if;
  return new;
end
$$;
create trigger student_attendance_missed_guard
  before insert or update on public.student_attendance
  for each row execute function private.student_attendance_missed_guard();

-- عمل من النوع نفسه يُسجَّل بعد «لم يحفظ» يُسقطه من سجل الحضور
create function private.student_work_clears_missed() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.voided_at is null and new.kind in ('new_memorization', 'review') then
    update public.student_attendance sa set missed = array_remove(sa.missed, new.kind)
     where sa.student_id = new.student_id and sa.work_date = new.work_date and new.kind = any(sa.missed);
  end if;
  return null;
end
$$;
create trigger student_work_clears_missed
  after insert on public.student_work
  for each row execute function private.student_work_clears_missed();
revoke all on function private.student_attendance_missed_guard(), private.student_work_clears_missed() from public, anon;

do $patch$
declare
  f record;
  r record;
  v_def text;
  v_n int;
begin
  create temp table d185_patches (ord int, schema_name text, fn text, pat text, rep text, expected int) on commit drop;
  insert into d185_patches values
    (1, 'private', 'record_student_attendance',
        'set status = v_status, note = nullif(btrim(it ->> ''note''), ''''),',
        'set status = v_status, note = nullif(btrim(it ->> ''note''), ''''), missed = case when it ? ''missed'' then private.missed_kinds(it -> ''missed'') else missed end,', 1),
    (2, 'private', 'record_student_attendance',
        'work_date, status, note, entered_by, client_op_id)',
        'work_date, status, note, missed, entered_by, client_op_id)', 1),
    (3, 'private', 'record_student_attendance',
        'v_status, nullif(btrim(it ->> ''note''), ''''), v_actor, p_client_op_id)',
        'v_status, nullif(btrim(it ->> ''note''), ''''), coalesce(private.missed_kinds(it -> ''missed''), ''{}''), v_actor, p_client_op_id)', 1),
    (4, 'private', 'record_student_attendance',
        '''status'', r.status, ''version'', r.version)',
        '''status'', r.status, ''version'', r.version, ''missed'', r.missed)', 1),
    (5, 'private', 'list_circle_day',
        'jsonb_build_object(''status'', sa.status, ''note'', sa.note, ''version'', sa.version)',
        'jsonb_build_object(''status'', sa.status, ''note'', sa.note, ''version'', sa.version, ''missed'', sa.missed)', 1),
    (6, 'private', 'teacher_offline_snapshot',
        '''note'', sa.note, ''version'', sa.version))',
        '''note'', sa.note, ''version'', sa.version, ''missed'', sa.missed))', 1);

  for f in select distinct schema_name, fn from d185_patches loop
    select pg_get_functiondef(p.oid) into v_def
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where p.proname = f.fn and n.nspname = f.schema_name;
    if v_def is null then raise exception 'D185: الدالة %.% غير موجودة', f.schema_name, f.fn; end if;
    for r in select * from d185_patches where schema_name = f.schema_name and fn = f.fn order by ord loop
      v_n := (length(v_def) - length(replace(v_def, r.pat, ''))) / length(r.pat);
      if v_n <> r.expected then
        raise exception 'D185: %.% فيها % موضعاً للنمط % والمتوقع %', f.schema_name, f.fn, v_n, r.ord, r.expected;
      end if;
      v_def := replace(v_def, r.pat, r.rep);
    end loop;
    execute v_def;
  end loop;
end
$patch$;
