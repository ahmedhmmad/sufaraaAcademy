-- spec/125: لا يُرسل طلب دورة لمركز بلا مشرف مفعَّل (خطوة الاعتماد الأولى له)، والخيارات تبيّن ذلك
do $patch$
declare v_def text; v_new text;
begin
  v_def := pg_get_functiondef('private.submit_course_request(uuid,uuid,uuid,text,int,date,date,int[],time,time,text,text,text,text,uuid)'::regprocedure);
  v_new := replace(v_def, 'select * into g from public.programs where id = p_program;',
    'if not exists (select 1 from public.center_memberships m join public.profiles p on p.id = m.user_id
                  where m.center_id = v_center and m.active and m.role = ''center_supervisor'' and p.active) then
    perform private.raise_error(''invalid_state'', jsonb_build_object(''reason'', ''center_has_no_supervisor''));
  end if;

  select * into g from public.programs where id = p_program;');
  if v_new = v_def then raise exception 'submit_course_request: لم يُعثر على موضع التعديل'; end if;
  execute v_new;

  v_def := pg_get_functiondef('private.course_request_options()'::regprocedure);
  v_new := replace(v_def, '''id'', c.id, ''name'', c.name,',
    '''id'', c.id, ''name'', c.name,
             ''has_supervisor'', exists (select 1 from public.center_memberships m join public.profiles p on p.id = m.user_id
                                        where m.center_id = c.id and m.active and m.role = ''center_supervisor'' and p.active),');
  if v_new = v_def then raise exception 'course_request_options: لم يُعثر على موضع التعديل'; end if;
  execute v_new;
end
$patch$;
