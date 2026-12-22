-- spec/115 المرحلة 4 (قرار المالك 2026-12-22): كل الدورات القائمة أسبوعية، عدا مركز الركيزة. السجلات اليومية السابقة لا تُمس.
update public.circles c
   set recording_mode = 'weekly', recording_mode_since = private.center_today(c.center_id)
 where c.type = 'course' and c.recording_mode = 'daily' and not private.is_rakeeza_center(c.center_id);
