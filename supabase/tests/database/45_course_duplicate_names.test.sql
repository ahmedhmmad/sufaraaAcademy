-- D114 (تتمة): دورتان باسم الكتالوج نفسه في المركز، والمحلِّل يميّزهما بالملاحظة أو باسم المعلم، ويرفض الغموض.
begin;
select plan(8);

create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'إسلام أسعد الفيومي', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'إيناس جواد الدريملي', 'teacher.b', 'staff');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'دورة القراءة العربية', 'course'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'دورة القراءة العربية', 'course');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 5),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 5);

select pass('دورتان باسم الكتالوج نفسه في المركز نفسه');
select is(pg_temp.err($$select private.circle_by_name('c0000000-0000-0000-0000-00000000000a', 'دورة القراءة العربية')$$), 'conflict|ambiguous_circle', 'الاسم وحده غامض فيُرفض');
select is(private.circle_by_name('c0000000-0000-0000-0000-00000000000a', 'دورة القراءة العربية — إسلام أسعد الفيومي'), 'c1000000-0000-0000-0000-00000000000a'::uuid, 'الاسم — المعلم يميّز');
update public.circles set group_note = 'مسائية' where id = 'c1000000-0000-0000-0000-00000000000b';
select is(private.circle_by_name('c0000000-0000-0000-0000-00000000000a', 'دورة القراءة العربية — مسائية'), 'c1000000-0000-0000-0000-00000000000b'::uuid, 'والاسم — الملاحظة يميّز');
select is(pg_temp.err($$insert into public.circles (center_id, name, type) values ('c0000000-0000-0000-0000-00000000000a', 'حلقة الفجر', 'hifz'), ('c0000000-0000-0000-0000-00000000000a', 'حلقة الفجر', 'hifz')$$) like '%duplicate key%', true, 'حلقات التحفيظ تبقى فريدة الاسم');
select is(private.circle_by_name('c0000000-0000-0000-0000-00000000000a', 'لا يوجد'), null, 'غير الموجود: لا شيء');

-- الكود الفرعي (تتمة 2): يُعطى عند الربط ببرنامج له كود، ويقبله المحلِّل
insert into public.programs (id, name, type, code) values ('b0000000-0000-0000-0000-000000000001', 'دورة تجربة', 'course', 'C77');
update public.circles set program_id = 'b0000000-0000-0000-0000-000000000001' where id in ('c1000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-00000000000b');
select is((select array_agg(sub_code order by sub_code) from public.circles where program_id = 'b0000000-0000-0000-0000-000000000001'), array['C77-1', 'C77-2'], 'كود فرعي لكل مجموعة في المركز');
select is(private.circle_by_name('c0000000-0000-0000-0000-00000000000a', 'c77-2') is not null, true, 'والمحلِّل يقبل الكود الفرعي');

select * from finish();
rollback;
