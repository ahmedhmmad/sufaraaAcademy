#!/usr/bin/env bash
# 6-4 (AC-6.5): 50 إدراجاً متزامناً بنمط ترقيم الأرشيف (قفل استشاري ثم max+1) في قاعدة مؤقتة على الخادم؛ النتيجة المتوقعة 50|50|1|50 و0 أخطاء.
# التشغيل: sudo bash scripts/archive-seq-concurrency.sh (من الخادم)
cd /opt/sufraa/stack
P="docker compose exec -T db psql -U postgres -q"
$P -c "drop database if exists seqtest" -c "create database seqtest" >/dev/null
$P -d seqtest -c "create table d(category text, doc_year int, seq int, unique(category,doc_year,seq));
create function ins() returns int language plpgsql as \$\$ declare v int; begin
 perform pg_advisory_xact_lock(hashtext('archive:x:2026'));
 select coalesce(max(seq),0)+1 into v from d where category='x' and doc_year=2026;
 perform pg_sleep(random()*0.02);
 insert into d values('x',2026,v); return v; end \$\$;"
for i in $(seq 1 50); do $P -d seqtest -c "select ins()" >/dev/null 2>>/tmp/cc.err & done; wait
$P -d seqtest -tAc "select count(*), count(distinct seq), min(seq), max(seq) from d"
wc -l < /tmp/cc.err; rm -f /tmp/cc.err
$P -c "drop database seqtest"
