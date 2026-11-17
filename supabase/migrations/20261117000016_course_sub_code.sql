-- D114 (تتمة 2، بطلب المالك): الدورة تتكرر في المركز بمعلم أو موعد مختلف، والكود الرئيسي واحد (C02). يميّز كل
-- مجموعة «كود فرعي» داخل المركز (C02-1، C02-2…) يُعطى تلقائياً، و«ملاحظة داخلية» بجانب الاسم لا تُطبع.
-- الاسم المعروض والمطبوع يعود اسم الكتالوج وحده (تُنقل اللاحقة « — …» إلى الملاحظة الداخلية).
alter table public.circles add column sub_code text check (sub_code ~ '^C[0-9]{2,3}-[0-9]{1,3}$');
create unique index circles_center_sub_code_key on public.circles (center_id, sub_code) where sub_code is not null;

-- الكود الفرعي التالي في المركز لدورة من الكتالوج (عند الإنشاء أو الربط ببرنامج له كود)
create function private.circle_sub_code() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare v_code text;
begin
  if new.type = 'course' and new.program_id is not null
     and (new.sub_code is null or (tg_op = 'UPDATE' and new.program_id is distinct from old.program_id)) then
    select code into v_code from public.programs where id = new.program_id;
    if v_code is not null then
      new.sub_code := v_code || '-' || (coalesce((select max(substring(sub_code from position('-' in sub_code) + 1)::int)
                                                   from public.circles
                                                  where center_id = new.center_id and sub_code like v_code || '-%' and id <> new.id), 0) + 1);
    end if;
  end if;
  return new;
end
$$;
create trigger trg_circle_sub_code before insert or update of program_id on public.circles
  for each row execute function private.circle_sub_code();
revoke all on function private.circle_sub_code() from public, anon, authenticated;

-- ترقيم الدورات القائمة بترتيب إنشائها في كل مركز
update public.circles c set sub_code = x.code || '-' || x.n
  from (select ci.id, p.code, row_number() over (partition by ci.center_id, p.code order by ci.created_at, ci.id) as n
          from public.circles ci join public.programs p on p.id = ci.program_id
         where ci.type = 'course' and p.code is not null) x
 where c.id = x.id;

-- الاسم يعود اسم الكتالوج، واللاحقة ملاحظة داخلية
update public.circles c
   set group_note = coalesce(c.group_note, nullif(btrim(substring(c.name from char_length(p.name) + 4)), '')),
       name = p.name
  from public.programs p
 where p.id = c.program_id and c.type = 'course' and p.code is not null and c.name like p.name || ' — %';
update public.courses k set title = c.name from public.circles c where c.id = k.circle_id and c.type = 'course' and c.sub_code is not null;

-- الملاحظة الداخلية تُعدَّل من صفحة الدورة
create function private.set_circle_note(p_circle uuid, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.circles;
begin
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  if p_note is not null and char_length(btrim(p_note)) > 60 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('group_note')));
  end if;
  update public.circles set group_note = nullif(btrim(p_note), '') where id = p_circle;
  return jsonb_build_object('id', p_circle, 'group_note', nullif(btrim(p_note), ''));
end
$$;
create function public.set_circle_note(p_circle uuid, p_note text) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.set_circle_note(p_circle, p_note) $$;
revoke all on function private.set_circle_note(uuid, text), public.set_circle_note(uuid, text) from public, anon;
grant execute on function private.set_circle_note(uuid, text), public.set_circle_note(uuid, text) to authenticated;

-- المحلِّل يقبل الكود الفرعي أيضاً (C02-2)
create or replace function private.circle_by_name(p_center uuid, p_name text, p_active_only boolean default false) returns uuid
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_n int;
  v_id uuid;
  v_key text := lower(private.norm_ar_name(p_name));
begin
  select id into v_id from public.circles where center_id = p_center and sub_code = upper(btrim(p_name)) and (not p_active_only or active);
  if v_id is not null then return v_id; end if;
  select count(*), min(x.id::text)::uuid into v_n, v_id from (
    select distinct c.id from public.circles c
     where c.center_id = p_center and (not p_active_only or c.active)
       and (lower(private.norm_ar_name(c.name)) = v_key
            or lower(private.norm_ar_name(c.name || ' — ' || coalesce(c.group_note, ''))) = v_key
            or exists (select 1 from public.circle_teachers ct join public.profiles p on p.id = ct.user_id
                        where ct.circle_id = c.id and ct.kind = 'main' and ct.valid_to is null
                          and lower(private.norm_ar_name(c.name || ' — ' || p.full_name)) = v_key))) x;
  if v_n > 1 then perform private.raise_error('conflict', jsonb_build_object('reason', 'ambiguous_circle')); end if;
  return case when v_n = 1 then v_id end;
end
$$;
