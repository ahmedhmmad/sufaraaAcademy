# النسخ الاحتياطي والاستعادة

## 1. ما يُنسخ
| العنصر | الطريقة | التكرار | الاحتفاظ |
|---|---|---|---|
| قاعدة البيانات | `supabase db dump`: roles و schema و data (`--use-copy --data-only`) بنفس طريقة الترحيل الرسمية | يومياً 02:00 UTC | 14 يومية، و 8 أسبوعية، و 12 شهرية. **السقف 12 شهراً** |
| ملفات Storage | `rclone sync` عبر واجهة S3 إلى bucket خارجي بإصدارات (versioning) | يومياً | الإصدارات المحذوفة تنتهي بعد 30 يوماً، والسقف 12 شهراً |
| دفتر المحو | `erasure-ledger/*.jsonl` (للإضافة فقط، مع Object Lock) | فوري بعد كل إضافة | دائم (بلا بيانات شخصية) |
| أقسام التدقيق المؤرشفة | `audit-archive/` (Object Lock) | شهرياً | حسب D24 |
| السحابة (Supabase Pro) | نسخ يومي مدمج، و PITR اختياري (إضافة مدفوعة) | — | حسب الخطة |
| الـ VPS لاحقاً | + WAL archiving (pgBackRest أو wal-g) | مستمر | 14 يوماً |

**التشفير**: `age` بمفتاحين عامين (شخصان مخوَّلان). والمفاتيح الخاصة لا تُخزَّن على الخوادم.

**الوجهة**: Backblaze B2 أو Cloudflare R2 (حساب منفصل عن الاستضافة، وبمفاتيح للكتابة فقط في سكربت النسخ).

## 2. سكربت النسخ `scripts/backup.sh`
```bash
set -euo pipefail
TS=$(date -u +%Y%m%dT%H%M%SZ)
supabase db dump --db-url "$DB_URL" -f roles.sql --role-only
supabase db dump --db-url "$DB_URL" -f schema.sql
supabase db dump --db-url "$DB_URL" -f data.sql --use-copy --data-only
psql "$DB_URL" -Atc "select now()" > taken_at.txt
scripts/catalog-snapshot.sh "$DB_URL" > catalog.json
tar czf - roles.sql schema.sql data.sql taken_at.txt catalog.json \
  | age -r "$AGE_RECIPIENT_1" -r "$AGE_RECIPIENT_2" \
  | rclone rcat "backup:sufraa-db/$TS.tar.gz.age"
rclone sync "storage:" "backup:sufraa-storage" --backup-dir "backup:sufraa-storage-history/$TS"
```
النجاح أو الفشل يُرسل إلى المراقبة (heartbeat للمهمة). عدم وصول إشارة نجاح خلال 26 ساعة يطلق تنبيهاً.

## 3. تمرين الاستعادة `scripts/restore-drill.sh`
1. تنزيل آخر نسخة وفك تشفيرها (بمفتاح أحد الشخصين، **مع تسجيل الاستخدام** في §5).
2. `supabase start` في بيئة معزولة (حاوية مؤقتة).
3. استعادة بنفس أمر `psql` الوارد في الترحيل (vps-migration.md §3).
4. نسخ عينة من الملفات (أو الكل في التمرين الربعي).
5. **`reapply_erasures(since => taken_at)`** من الدفتر الخارجي.
6. `restore-verify` بكل أقسامه (vps-migration.md §5)، ومقارنة `catalog.json` المحفوظ مع النسخة.
7. تدمير البيئة.
8. تسجيل النتيجة في §5.

**التكرار**: نهاية كل مرحلة تطوير، ثم شهرياً بعد الإطلاق، وتمرين كامل بكل الملفات ربع سنوياً.

## 4. أهداف الاستعادة
| | السحابة | الـ VPS |
|---|---|---|
| RPO (أقصى فقد) | 24 ساعة (أو دقائق مع PITR) | دقائق (WAL) |
| RTO (زمن العودة) | 4 ساعات | 4 ساعات |

**قيم مقترحة تحتاج موافقتك (D28).**

## 5. سجل التمارين واستخدام المفاتيح
| التاريخ | النوع | النسخة | المنفذ | المفتاح المستخدم | النتيجة | ملاحظات |
|---|---|---|---|---|---|---|
| — | — | — | — | — | — | — |
