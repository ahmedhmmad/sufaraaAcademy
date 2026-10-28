-- ترحيل الحلقات والدورات القائمة إلى كتالوج البرامج (D66): لكل (اسم، نوع) برنامج، وتُربط حلقاته به،
-- ويُسمح به لمراكز حلقاته. فلا تبقى حلقات «خارج» البرامج في الإحصاءات والقوائم.
do $$
declare
  r record;
  v_name text;
  v_pid uuid;
begin
  for r in
    select distinct on (c.name, c.type) c.name, c.type, c.gender, c.curriculum, c.delivery_mode, c.age_group, c.capacity
    from public.circles c
    where c.program_id is null
    order by c.name, c.type, c.created_at
  loop
    v_name := r.name;
    -- الاسم فريد في الكتالوج: إن وُجد باسم نوع آخر يُلحق النوع به
    if exists (select 1 from public.programs p where p.name = v_name and p.type <> r.type) then
      v_name := r.name || case when r.type = 'course' then ' (دورة)' else ' (تحفيظ)' end;
    end if;
    select p.id into v_pid from public.programs p where p.name = v_name;
    if v_pid is null then
      insert into public.programs (name, type, curriculum, delivery_mode, age_group, gender, capacity)
      values (v_name, r.type, r.curriculum, r.delivery_mode, r.age_group, r.gender, r.capacity)
      returning id into v_pid;
    end if;
    update public.circles set program_id = v_pid where name = r.name and type = r.type and program_id is null;
    insert into public.center_programs (center_id, program_id)
    select distinct c.center_id, v_pid from public.circles c where c.program_id = v_pid
    on conflict do nothing;
  end loop;
end $$;
