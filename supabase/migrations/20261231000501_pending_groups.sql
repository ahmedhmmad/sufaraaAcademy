-- spec/137 (D306): «بانتظار إجرائي» قرارات لا سجلات. تُضاف للشهادة والتقرير الشهري حقول التجميع
-- (المركز، والمصدر، والشهر، والنوع)، والتجميع في الواجهة. لا يتغير من يرى البند ولا عدد السجلات.
create or replace function pg_temp.patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql as $$
declare v_def text := replace(pg_get_functiondef(p_fn), E'\r\n', E'\n');
begin
  if (length(v_def) - length(replace(v_def, p_old, ''))) / length(p_old) <> 1 then
    raise exception 'spec/137: موضع الاستبدال في % غير متوقع: %', p_fn, p_old;
  end if;
  execute replace(v_def, p_old, p_new);
end $$;

select pg_temp.patch('private.my_pending_actions()', '''link'', ''/certificates'', ''since'', ce.created_at)',
  '''link'', ''/certificates'', ''since'', ce.created_at, ''center_id'', ce.center_id, ''center'', c.name, ''source_id'', ce.related_entity_id, ''source'', coalesce(ce.data_snapshot ->> ''course'', ce.data_snapshot ->> ''exam''))');
select pg_temp.patch('private.my_pending_actions()', '''link'', ''/reports/monthly/'' || m.id, ''since'', m.updated_at)',
  '''link'', ''/reports/monthly/'' || m.id, ''since'', m.updated_at, ''center_id'', m.center_id, ''center'', c.name, ''period'', to_char(m.period, ''YYYY-MM''), ''circle_type'', ci.type)');
