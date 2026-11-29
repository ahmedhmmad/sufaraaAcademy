-- D217 (spec/88): أي لون للنص وتظليله بصيغة #rrggbb، والخط من القائمة؛ وغير ذلك مرفوض، وما قبلها مقبول كما هو.
begin;
select plan(11);

select ok(private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","c":"#ff0000","hl":"#FFFF00"}]}]'), 'لون حر وتظليل حر مقبولان');
select ok(private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","c":"navy","hl":"goldSoft"}]}]'), 'ألوان الهوية بمفاتيحها ما زالت مقبولة');
select ok(private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","f":"tajawal"},{"x":"ن","f":"naskh"},{"x":"ك","f":"kufi"},{"x":"ق","f":"cairo"}]}]'), 'الخطوط الأربعة مقبولة');
select ok(private.letter_body_ok('[{"t":"tbl","rows":[["أ"]],"cs":[{"r":0,"c":0,"runs":[{"x":"أ","c":"#123abc","f":"cairo"}]}]}]'), 'الخط واللون الحر داخل خلية');

select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","c":"red"}]}]'), 'اسم لون غير معروف مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","c":"#ff0000;background:url(x)"}]}]'), 'لون بنص زائد مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","c":"#fff"}]}]'), 'الصيغة المختصرة مرفوضة (#rrggbb وحدها)');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","hl":"rgb(1,2,3)"}]}]'), 'rgb() مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","f":"Arial"}]}]'), 'خط خارج القائمة مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","f":null}]}]'), 'خط null مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","c":12}]}]'), 'لون رقمي مرفوض');

select * from finish();
rollback;
