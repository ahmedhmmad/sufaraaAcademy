-- 6-3 (spec/31، D97، BR-4.4): تذكيرات تأخر الاعتماد. مهمة pg_cron كل ساعة:
-- خطوة جارية تجاوزت sla_hours يُذكَّر معتمِدوها، وبعد ضعف المدة يُخطَر من يملك approvals.escalated (المشرف العام والمدير، D85).
-- مرة واحدة لكل (طلب، خطوة، دورة، مستوى). الخطوة بلا sla_hours لا تذكير لها (تُضبط من شاشة المسارات).
-- بداية الخطوة = updated_at للطلب (يتغير عند كل انتقال خطوة أو دورة).

create extension if not exists pg_cron;

create table private.workflow_sla_reminders (
  instance_id uuid not null references public.workflow_instances (id) on delete cascade,
  step_no smallint not null,
  cycle int not null,
  level smallint not null check (level in (1, 2)),
  sent_at timestamptz not null default now(),
  primary key (instance_id, step_no, cycle, level)
);

create function private.workflow_sla_tick() returns int
language plpgsql security definer set search_path = ''
as $$
declare
  i public.workflow_instances;
  v_step jsonb;
  v_sla int;
  v_level smallint;
  v_label jsonb;
  v_what text;
  v_user uuid;
  n int := 0;
begin
  for i in select * from public.workflow_instances where status = 'in_progress' loop
    v_step := private.workflow_current_step(i);
    v_sla := nullif(v_step ->> 'sla_hours', '')::int;
    continue when v_sla is null or i.updated_at > now() - make_interval(hours => v_sla);
    v_level := case when i.updated_at <= now() - make_interval(hours => 2 * v_sla) then 2 else 1 end;
    -- المستوى الأعلى يُغني عن الأدنى إن فات وقته
    insert into private.workflow_sla_reminders (instance_id, step_no, cycle, level)
    values (i.id, i.current_step, i.cycle, v_level) on conflict do nothing;
    continue when not found;
    v_label := private.workflow_entity_label(i.entity_type, i.entity_id);
    v_what := coalesce(v_label ->> 'kind', 'طلب') || ' ' || coalesce(v_label ->> 'number', '') || ': ' || coalesce(v_label ->> 'title', '')
              || ' · الخطوة: ' || coalesce(v_step ->> 'name', '');
    if v_level = 1 then
      for v_user in select p.id from public.profiles p
                     where p.active and not p.must_change_password and p.account_kind = 'staff' and p.id <> i.requester_id loop
        if private.workflow_actor_mode(i, v_user, 'aal2') is not null then
          perform private.notify(v_user, 'approval_overdue', 'تذكير: طلب تأخر اعتماده', v_what, v_label ->> 'link', i.entity_type, i.entity_id);
        end if;
      end loop;
    else
      for v_user in select p.id from public.profiles p
                     where p.active and not p.must_change_password and p.account_kind = 'staff' and p.id <> i.requester_id loop
        if private.has_permission_for(v_user, 'approvals.escalated', null) then
          perform private.notify(v_user, 'approval_overdue_escalated', 'تأخر اعتماد طلب ضعف المدة المحددة', v_what, v_label ->> 'link', i.entity_type, i.entity_id);
        end if;
      end loop;
    end if;
    n := n + 1;
  end loop;
  return n;
end
$$;
revoke all on function private.workflow_sla_tick() from public, anon, authenticated;

select cron.schedule('workflow-sla-reminders', '7 * * * *', 'select private.workflow_sla_tick()');
