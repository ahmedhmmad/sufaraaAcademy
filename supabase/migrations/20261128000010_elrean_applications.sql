create table private.learning_applications (
  id uuid primary key default gen_random_uuid(),
  program_id uuid not null references public.programs(id),
  student_id uuid not null references public.students(id) on delete cascade,
  submitted_by uuid not null,
  email text not null check(length(email)<=254 and email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'),
  language text not null check(language in ('ar','en')),
  pricing text not null check(pricing in ('free','monthly')),
  amount numeric(8,2),
  currency text,
  status text not null default 'pending' check(status in ('pending','approved','active','rejected','cancelled')),
  circle_id uuid references public.circles(id) on delete set null,
  subscription_id uuid references private.learning_subscription_periods(id) on delete set null,
  decision_note text check(length(decision_note)<=500),
  decided_by uuid,
  decided_at timestamptz,
  activated_by uuid,
  activated_at timestamptz,
  created_at timestamptz not null default now(),
  check ((pricing='monthly' and amount is not null and amount>0 and currency is not null)
    or (pricing='free' and amount is null and currency is null))
);
create unique index learning_applications_one_open on private.learning_applications(program_id,student_id)
  where status in ('pending','approved');
create index learning_applications_student on private.learning_applications(student_id,created_at desc);
create index learning_applications_status on private.learning_applications(status,created_at);
alter table private.learning_applications enable row level security;
revoke all on private.learning_applications from public,anon,authenticated,service_role;

create function private.application_subscription_exists(p_program uuid,p_student uuid) returns boolean
language sql stable set search_path='' as $$
  select exists(select 1 from public.enrollments e
    join public.circles c on c.id=e.circle_id and c.program_id=p_program
    where e.student_id=p_student and private.learning_eligible(e.id,now()));
$$;
revoke all on function private.application_subscription_exists(uuid,uuid) from public,anon,authenticated,service_role;

create function public.learning_application_options() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'name',p.full_name) order by p.full_name,p.id),'[]')
  from public.students s join public.profiles p on p.id=s.profile_id
  where private.current_user_active() and private.learning_owner(s.id) and s.status='active';
$$;

create function public.learning_submit_application(
  p_code text,p_student uuid,p_email text,p_language text,p_pricing text,p_amount numeric,p_currency text
) returns uuid language plpgsql security definer set search_path='' as $$
declare
  v_program uuid;
  v_offer jsonb;
  v_id uuid;
begin
  if not private.current_user_active() or not private.learning_owner(p_student)
    or not exists(select 1 from public.students where id=p_student and status='active') then
    raise exception using errcode='42501',message='application_forbidden';
  end if;
  select p.id,o.published into v_program,v_offer from public.programs p
  join private.learning_course_offers o on o.program_id=p.id
  where p.code=p_code and p.type='course' and p.active and o.published is not null;
  if not found then raise exception 'application_offer_unavailable'; end if;
  if (v_offer->>'pricing') is distinct from p_pricing or (v_offer->>'amount')::numeric is distinct from p_amount
    or (v_offer->>'currency') is distinct from p_currency then raise exception 'application_offer_changed'; end if;
  if p_email is null or length(btrim(p_email))>254 or btrim(p_email)!~'^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
    or coalesce(p_language,'') not in ('ar','en') then raise exception 'application_invalid'; end if;
  if private.application_subscription_exists(v_program,p_student) then raise exception 'application_already_active'; end if;

  insert into private.learning_applications(program_id,student_id,submitted_by,email,language,pricing,amount,currency)
  values(v_program,p_student,(select auth.uid()),btrim(p_email),p_language,p_pricing,p_amount,p_currency)
  on conflict(program_id,student_id) where status in ('pending','approved') do nothing returning id into v_id;
  if not found then raise exception 'application_duplicate'; end if;
  return v_id;
end;
$$;

create function public.my_learning_applications() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',a.id,'code',p.code,'course',p.name,'student',pr.full_name,'status',a.status,
    'pricing',a.pricing,'amount',a.amount,'currency',a.currency,'note',a.decision_note,'created_at',a.created_at,
    'can_cancel',a.submitted_by=(select auth.uid()) and a.status in ('pending','approved')
  ) order by a.created_at desc), '[]')
  from private.learning_applications a join public.programs p on p.id=a.program_id
  join public.students s on s.id=a.student_id join public.profiles pr on pr.id=s.profile_id
  where private.current_user_active() and private.learning_owner(a.student_id);
$$;

create function public.learning_cancel_application(p_application uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  update private.learning_applications a set status='cancelled' where a.id=p_application
    and a.status in ('pending','approved') and private.current_user_active() and a.submitted_by=(select auth.uid())
    and private.learning_owner(a.student_id);
  if not found then raise exception using errcode='42501',message='application_forbidden'; end if;
end;
$$;

create function public.learning_admin_applications(p_student uuid default null,p_status text default 'open') returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not private.current_user_active() or not coalesce(private.has_permission('settings.manage',null),false) then
    raise exception using errcode='42501',message='application_forbidden';
  end if;
  return coalesce((select jsonb_agg(x.row order by x.created_at desc) from (
    select a.created_at,jsonb_build_object(
      'id',a.id,'code',p.code,'course',p.name,'student',pr.full_name,'student_id',a.student_id,
      'email',a.email,'status',a.status,'pricing',a.pricing,'amount',a.amount,'currency',a.currency,'note',a.decision_note,
      'circle',c0.name,'circle_id',a.circle_id,'created_at',a.created_at,
      'groups',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'center',ce.name)
        order by ce.name,c.name) from public.circles c join public.centers ce on ce.id=c.center_id and ce.active
        where c.program_id=p.id and c.type='course' and c.active and p.active
          and private.has_permission('enrollments.manage',c.center_id)
          and (s.home_center_id=c.center_id or private.has_permission('enrollments.cross_center',c.center_id))), '[]')
    ) as row from private.learning_applications a join public.programs p on p.id=a.program_id
    join public.students s on s.id=a.student_id join public.profiles pr on pr.id=s.profile_id
    left join public.circles c0 on c0.id=a.circle_id
    where (p_student is null or p_student=a.student_id)
      and ((p_status='open' and a.status in ('pending','approved')) or
        (p_status='closed' and a.status in ('active','rejected','cancelled')))
    order by a.created_at desc,a.id limit 100
  ) x), '[]');
end;
$$;

create function public.learning_review_application(p_application uuid,p_action text,p_circle uuid,p_note text,p_reference text)
returns void language plpgsql security definer set search_path='' as $$
declare
  v_app private.learning_applications;
  v_circle public.circles;
  v_student public.students;
  v_enrollment uuid;
  v_subscription uuid;
  v_actor uuid := (select auth.uid());
  v_date date := (now() at time zone 'Africa/Cairo')::date;
  v_note text := nullif(btrim(p_note),'');
  v_ref text := nullif(btrim(p_reference),'');
begin
  if not private.current_user_active() or not coalesce(private.has_permission('settings.manage',null),false) then
    raise exception using errcode='42501',message='application_forbidden';
  end if;
  select * into v_app from private.learning_applications where id=p_application for update;
  if not found or coalesce(p_action,'') not in ('approve','reject','activate') then raise exception 'application_invalid'; end if;
  if p_action='activate' and v_app.status='active' then return; end if;
  if (p_action='approve' and v_app.status not in ('pending','approved')) or
    (p_action='activate' and v_app.status<>'approved') or
    (p_action='reject' and v_app.status not in ('pending','approved')) then raise exception 'application_state_changed'; end if;

  if p_action='reject' then
    if v_note is null or length(v_note)>500 then raise exception 'application_rejection_reason'; end if;
    update private.learning_applications set status='rejected',decision_note=v_note,decided_at=now(),decided_by=v_actor where id=v_app.id;
    return;
  end if;

  select * into v_student from public.students where id=v_app.student_id and status='active' for no key update;
  if not found then raise exception 'application_student_inactive'; end if;
  select c.* into v_circle from public.circles c join public.centers ce on ce.id=c.center_id and ce.active
  join public.programs p on p.id=c.program_id and p.active and p.type='course'
  where c.id=case when p_action='approve' then p_circle else v_app.circle_id end
    and c.program_id=v_app.program_id and c.active and c.type='course' for no key update of c;
  if not found or not coalesce(private.has_permission('enrollments.manage',v_circle.center_id),false)
    or (v_student.home_center_id<>v_circle.center_id and not coalesce(private.has_permission('enrollments.cross_center',v_circle.center_id),false)) then
    raise exception 'application_group_unavailable';
  end if;

  if p_action='approve' then
    update private.learning_applications set status='approved',circle_id=v_circle.id,decided_at=now(),decided_by=v_actor where id=v_app.id;
    return;
  end if;

  if v_app.pricing='monthly' and (v_ref is null or length(v_ref)>120) then raise exception 'application_payment_required'; end if;
  if private.application_subscription_exists(v_app.program_id,v_app.student_id) then raise exception 'application_already_active'; end if;
  select e.id into v_enrollment from public.enrollments e where e.student_id=v_app.student_id and e.circle_id=v_circle.id
    and e.status='active' for update;
  if v_enrollment is null then
    if v_circle.capacity is not null and (select count(*) from public.enrollments e
       where e.circle_id=v_circle.id and e.status='active')>=v_circle.capacity then raise exception 'application_group_full'; end if;
    v_enrollment := (private.enroll_student(v_app.student_id,v_circle.id,v_date,v_app.id,null)->>'id')::uuid;
  end if;
  v_subscription := private.activate_learning_subscription(v_app.student_id,v_enrollment,v_date,
    case when v_app.pricing='monthly' then 'verified_payment' else 'free' end,
    case when v_app.pricing='monthly' then v_ref end,v_app.email,v_app.language);
  update private.learning_applications set status='active',subscription_id=v_subscription,
    activated_at=now(),activated_by=v_actor where id=v_app.id;
end;
$$;

revoke all on function public.learning_application_options(),public.learning_submit_application(text,uuid,text,text,text,numeric,text),
  public.my_learning_applications(),public.learning_cancel_application(uuid),public.learning_admin_applications(uuid,text),
  public.learning_review_application(uuid,text,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.learning_application_options(),public.learning_submit_application(text,uuid,text,text,text,numeric,text),
  public.my_learning_applications(),public.learning_cancel_application(uuid),public.learning_admin_applications(uuid,text),
  public.learning_review_application(uuid,text,uuid,text,text) to authenticated;
notify pgrst,'reload schema';
