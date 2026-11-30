-- D230: طريقة قياس برنامج التحفيظ تتغيّر بعد إنشائه (بقرار المالك، يعدّل D128): التثبيت صار من آية إلى آية.
-- الأعمال المسجّلة سابقاً تبقى كما سُجّلت (بوحدتها)، ويُعاد حساب تقدّم البرنامج بالطريقة الجديدة لكل طالب فيه؛
-- وإن صار البرنامج «بالقرآن» حُذف تقدّم الصفحات القديم له، لأن تقدّمه صار في الأجزاء (كالتحفيظ).
-- واسم البرنامج المكرر (ولو لبرنامج متوقف) يُرفض برسالة صريحة بدل «تحقق من: الاسم».

-- البرنامج «بالقرآن» لا يُحفظ له تقدّم صفحات: يُحذف ما بقي منه
create or replace function private.recompute_program_progress(p_student uuid, p_program text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  h public.hifz_programs;
  v_done numeric;
  v_total numeric;
  v_last_page smallint;
  v_sessions int;
  v_last date;
  v_prev date;
begin
  select * into s from public.students where id = p_student;
  if not found then return; end if;
  select * into h from public.hifz_programs where code = p_program;
  if not found then return; end if;
  if h.measure = 'quran' then
    delete from public.student_program_progress where student_id = p_student and program = p_program;
    return;
  end if;
  if h.measure = 'book' then
    v_total := h.book_pages;
    select count(distinct g), max(g) into v_done, v_last_page
    from public.student_work w, lateral generate_series(w.start_idx::int, w.end_idx::int) g
    where w.student_id = p_student and w.kind = 'reading' and w.program = p_program and w.voided_at is null;
    select count(*), max(work_date) into v_sessions, v_last from public.student_work
     where student_id = p_student and kind = 'reading' and program = p_program and voided_at is null;
  else
    v_total := 604;
    select coalesce(sum(quarters) / 4, 0), count(*), max(work_date) into v_done, v_sessions, v_last from public.student_work
     where student_id = p_student and kind = 'tathbeet' and program = p_program and voided_at is null;
  end if;
  v_done := coalesce(v_done, 0);
  select completed_at into v_prev from public.student_program_progress where student_id = p_student and program = p_program;
  insert into public.student_program_progress (student_id, program, center_id, pages_done, total_pages, percent, last_page, sessions, last_work_date, completed_at, recomputed_at)
  values (p_student, p_program, s.home_center_id, v_done, v_total, least(100, round(v_done * 100 / v_total, 2)), v_last_page, coalesce(v_sessions, 0), v_last,
          case when v_done >= v_total then coalesce(v_prev, v_last, current_date) end, now())
  on conflict (student_id, program) do update set
    center_id = excluded.center_id, pages_done = excluded.pages_done, total_pages = excluded.total_pages, percent = excluded.percent,
    last_page = excluded.last_page, sessions = excluded.sessions, last_work_date = excluded.last_work_date,
    completed_at = excluded.completed_at, recomputed_at = excluded.recomputed_at;
end
$$;

create or replace function private.save_hifz_program(p_code text, p_name text, p_measure text, p_book_title text, p_book_pages int, p_active boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare h public.hifz_programs; v_code text := lower(btrim(coalesce(p_code, ''))); v_old_measure text; v_exists boolean;
begin
  if not private.has_permission('settings.manage', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage')); end if;
  select * into h from public.hifz_programs where code = v_code for update;
  v_exists := found;
  -- الاسم لا يتكرر ولو كان البرنامج الآخر متوقفاً
  if exists (select 1 from public.hifz_programs x where btrim(x.name) = btrim(coalesce(p_name, '')) and (not v_exists or x.code <> h.code)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_name_taken', 'fields', jsonb_build_array('name')));
  end if;
  begin
    if not v_exists then
      if v_code = '' then v_code := 'p_' || substr(md5(random()::text || clock_timestamp()::text), 1, 8); end if;
      insert into public.hifz_programs (code, name, measure, book_title, book_pages, active, position, created_by)
      values (v_code, btrim(p_name), p_measure, case when p_measure = 'book' then nullif(btrim(p_book_title), '') end,
              case when p_measure = 'book' then p_book_pages end, coalesce(p_active, true),
              coalesce((select max(position) from public.hifz_programs), 0) + 1, (select auth.uid()))
      returning * into h;
    else
      v_old_measure := h.measure;
      -- كتاب الدورة يُدار من الدورة نفسها: طريقته «كتاب» دائماً
      if h.course_program_id is not null and p_measure is distinct from h.measure then
        perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_book_measure_fixed'));
      end if;
      -- عدد صفحات الكتاب لا ينقص عمّا سُجّل فيه (لو بقي كتاباً أو صار كتاباً)
      if p_measure = 'book' and p_book_pages < coalesce((select max(end_idx) from public.student_work where program = h.code and kind = 'reading' and voided_at is null), 0) then
        perform private.raise_error('invalid_state', jsonb_build_object('reason', 'book_pages_below_recorded'));
      end if;
      update public.hifz_programs set name = btrim(p_name), active = coalesce(p_active, active), measure = p_measure,
        book_title = case when p_measure = 'book' then nullif(btrim(p_book_title), '') else null end,
        book_pages = case when p_measure = 'book' then p_book_pages else null end
       where code = h.code returning * into h;
      -- إعادة حساب التقدّم: عند تغيّر الكتاب، أو تغيّر طريقة القياس (لكل من له تقدّم أو عمل في البرنامج)
      if h.measure = 'book' or h.measure is distinct from v_old_measure then
        perform private.recompute_program_progress(x.student_id, h.code)
          from (select student_id from public.student_program_progress where program = h.code
                union select student_id from public.student_work where program = h.code) x;
      end if;
    end if;
  exception when check_violation or not_null_violation or unique_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'book_title', 'book_pages')));
  end;
  return to_jsonb(h);
end
$$;
