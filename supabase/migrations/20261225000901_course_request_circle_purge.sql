-- spec/125: طلب الدورة لا يمنع حذفها النهائي (D233/D234)؛ يبقى الطلب في سجل صاحبه بلا رابط
alter table public.course_requests
  drop constraint course_requests_circle_id_fkey,
  add constraint course_requests_circle_id_fkey foreign key (circle_id) references public.circles (id) on delete set null;
