-- D217 (spec/88، بقرار المالك 2026-11-29: ق-1 (ب) وق-2 (ب) وق-3 (أ)): خطوط وألوان أكثر في نص الكتاب والتعميم والمحضر.
--   لون النص وتظليله: لون من الهوية بمفتاحه (كما في D202)، أو أي لون بصيغة #rrggbb وحدها؛
--   الخط f: من قائمة ثابتة (tajawal، naskh، kufi، cairo؛ والخط الرسمي بلا مفتاح)، وملفاته مضمَّنة في الـPDF عند الرسم.
-- يعدّل letter_runs_ok وحدها؛ letter_block_ok وletter_body_ok كما هما (D202).

/** لون حر بصيغة #rrggbb (false لغير ذلك) */
create or replace function private.json_hex_color(v jsonb) returns boolean
language sql immutable set search_path = ''
as $$
  select case when jsonb_typeof(v) = 'string' then (v #>> '{}') ~ '^#[0-9a-fA-F]{6}$' else false end
$$;

create or replace function private.letter_runs_ok(p jsonb, p_max int) returns boolean
language sql immutable set search_path = ''
as $$
  select case when jsonb_typeof(p) <> 'array' then false else
    jsonb_array_length(p) between 1 and 400
    and not exists (
      select 1 from jsonb_array_elements(p) r
      where case when jsonb_typeof(r) <> 'object' then true else
              jsonb_typeof(r -> 'x') is distinct from 'string'
              or exists (select 1 from jsonb_object_keys(r) k where k not in ('x', 'b', 'u', 'i', 's', 'z', 'c', 'hl', 'f'))
              or exists (select 1 from jsonb_each(r) e where e.key in ('b', 'u', 'i', 's') and e.value <> '1'::jsonb)
              or (r ? 'z' and not private.json_num_in(r -> 'z', array[10, 11, 12, 13, 14, 16, 18, 20, 24, 28, 32]::numeric[]))
              or (r ? 'c' and not (private.json_str_in(r -> 'c', array['navy', 'gold', 'goldBright', 'ink', 'muted']) or private.json_hex_color(r -> 'c')))
              or (r ? 'hl' and not (private.json_str_in(r -> 'hl', array['goldSoft', 'goldLight', 'navyLight']) or private.json_hex_color(r -> 'hl')))
              or (r ? 'f' and not private.json_str_in(r -> 'f', array['tajawal', 'naskh', 'kufi', 'cairo']))
            end)
    and (select coalesce(sum(char_length(r ->> 'x')), 0) from jsonb_array_elements(p) r) <= p_max
  end
$$;

revoke all on function private.json_hex_color(jsonb) from public, anon;
grant execute on function private.json_hex_color(jsonb) to authenticated;
