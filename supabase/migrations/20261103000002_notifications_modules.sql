-- 6-1 (spec/31، D97): إشعارات بقية الأجزاء على جدول الإشعارات والجرس القائمين (D85).
-- لا يُخطَر صاحب الفعل نفسه. والرسالة الجديدة إشعار واحد غير مقروء لكل محادثة (لا إشعار لكل رسالة).

-- كل من يملك صلاحية في نطاق، عدا الفاعل
create function private.notify_permitted(p_perm text, p_center uuid, p_qualifier text, p_kind text, p_title text, p_body text,
                                         p_link text, p_entity_type text, p_entity_id uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_user uuid;
begin
  for v_user in select p.id from public.profiles p
                 where p.active and not p.must_change_password and p.account_kind = 'staff'
                   and p.id is distinct from (select auth.uid()) loop
    if private.has_permission_for(v_user, p_perm, p_center, null, p_qualifier) then
      perform private.notify(v_user, p_kind, p_title, p_body, p_link, p_entity_type, p_entity_id);
    end if;
  end loop;
end
$$;
revoke all on function private.notify_permitted(text, uuid, text, text, text, text, text, text, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- الرسائل والتعاميم
create function private.message_notify() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_subject text;
  v_sender text;
  v_user uuid;
begin
  select coalesce(c.subject, 'محادثة') into v_subject from public.conversations c where c.id = new.conversation_id;
  select full_name into v_sender from public.profiles where id = new.sender_id;
  for v_user in select cp.user_id from public.conversation_participants cp
                 where cp.conversation_id = new.conversation_id and cp.user_id <> new.sender_id loop
    if not exists (select 1 from public.notifications n where n.user_id = v_user and n.kind = 'message'
                     and n.entity_id = new.conversation_id and n.read_at is null) then
      perform private.notify(v_user, 'message', 'رسالة جديدة من ' || coalesce(v_sender, ''), left(v_subject, 200),
                             '/correspondence', 'conversation', new.conversation_id);
    end if;
  end loop;
  return null;
end
$$;
revoke all on function private.message_notify() from public, anon, authenticated;
create trigger trg_message_notify after insert on public.messages for each row execute function private.message_notify();

-- ---------------------------------------------------------------- الاختبارات
create function private.exam_notify() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_link text := '/exams/' || new.id;
  v_user uuid;
begin
  -- بانتظار اعتماد إنشائه (D93)
  if new.status = 'pending_approval' and (tg_op = 'INSERT' or old.status is distinct from new.status) then
    perform private.notify_permitted('exams.approve', new.center_id, private.exam_qualifier(new.kind), 'exam_pending',
      'اختبار بانتظار اعتمادك', new.title, v_link, 'exam', new.id);
  end if;
  -- أُسند للمختبِر: عند خروجه من انتظار الاعتماد، أو تغيّر المختبِر
  if new.status in ('draft', 'scheduled')
     and (tg_op = 'INSERT' or old.status = 'pending_approval' or old.examiner_id is distinct from new.examiner_id)
     and new.examiner_id is distinct from (select auth.uid()) then
    perform private.notify(new.examiner_id, 'exam_assigned', 'أُسند إليك اختبار', new.title, v_link, 'exam', new.id);
  end if;
  -- اعتُمدت النتائج: الطالب وولي أمره
  if tg_op = 'UPDATE' and new.status = 'approved' and old.status is distinct from 'approved' then
    for v_user in
      select s.profile_id from public.exam_results x join public.students s on s.id = x.student_id
       where x.exam_id = new.id and s.profile_id is not null
      union
      select g.guardian_id from public.exam_results x join public.guardian_students g on g.student_id = x.student_id
       where x.exam_id = new.id
    loop
      perform private.notify(v_user, 'exam_result', 'اعتُمدت نتيجة اختبار', new.title, '/my-results', 'exam', new.id);
    end loop;
  end if;
  return null;
end
$$;
revoke all on function private.exam_notify() from public, anon, authenticated;
create trigger trg_exam_notify after insert or update of status, examiner_id on public.exams for each row execute function private.exam_notify();

-- ---------------------------------------------------------------- طلبات الشهادات للإدارة (بند 26-م)
create function private.certificate_notify() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.status = 'pending_signatures' then
    perform private.notify_permitted('certificates.approve', new.center_id, null, 'certificate_pending',
      'طلب شهادة بانتظار موافقتك', coalesce(new.template_snapshot ->> 'title', '') || ' · ' || new.serial,
      '/certificates', 'certificate', new.id);
  end if;
  return null;
end
$$;
revoke all on function private.certificate_notify() from public, anon, authenticated;
create trigger trg_certificate_notify after insert on public.certificates for each row execute function private.certificate_notify();

-- ---------------------------------------------------------------- المالية: ما ينتظر الموافقة
create function private.finance_notify() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if tg_table_name = 'expenses' then
    perform private.notify_permitted('expenses.approve', null, null, 'expense_pending', 'مصروف بانتظار موافقتك',
      new.title || ' · ' || new.amount || ' ' || new.currency, '/finance', 'expense', new.id);
  elsif tg_table_name = 'student_rewards' then
    perform private.notify_permitted('rewards.approve', null, null, 'reward_pending', 'مكافأة بانتظار موافقتك',
      new.reason || ' · ' || new.amount || ' ' || new.currency, '/finance', 'student_reward', new.id);
  end if;
  return null;
end
$$;
revoke all on function private.finance_notify() from public, anon, authenticated;
create trigger trg_expense_notify after insert on public.expenses for each row
  when (new.status = 'pending') execute function private.finance_notify();
create trigger trg_reward_notify after insert on public.student_rewards for each row
  when (new.status = 'proposed') execute function private.finance_notify();
