# 01: المعمارية

## 1. المكونات
```mermaid
flowchart LR
  subgraph Clients
    W[Next.js Web<br/>RTL, responsive]
    M[Flutter App<br/>drift + SQLCipher]
  end
  subgraph Server["Next.js Server"]
    A[Admin API /api/v1/*]
    V[/verify/:code public/]
  end
  subgraph Supabase
    AU[Auth / GoTrue]
    PR[PostgREST<br/>REST + RPC]
    RT[Realtime]
    ST[Storage]
    PG[(Postgres<br/>public / private / audit)]
    CR[pg_cron]
  end
  W -- JWT --> PR
  M -- JWT --> PR
  W -- JWT --> A
  M -- JWT --> A
  W --> AU
  M --> AU
  W --> RT
  M --> RT
  A -- user JWT: authorize --> PR
  A -- service_role: execute --> AU
  A -- service_role --> ST
  PR --> PG
  RT --> PG
  ST --> PG
  CR --> PG
  A --> FCM[(FCM)]
```

| المكون | المسؤولية | ما **لا** يفعله |
|---|---|---|
| Postgres | المصدر الوحيد للحقيقة: البيانات، القيود، الصلاحيات (RLS)، منطق العمل (RPC و triggers) | — |
| PostgREST | يعرض الجداول والـ views المسموح بها، ودوال RPC في المخطط `public` | لا يعرض `private` ولا `audit` |
| Admin API | العمليات التي تحتاج `service_role` أو مفاتيح سرية: Auth admin، و PDF والختم، و FCM، والاستيراد الكبير، و `/config`، والتسليم (handover) | لا يحتوي قواعد صلاحيات خاصة به. التفويض يتم دائماً عبر RPC في القاعدة بصفة المستخدم |
| المراسلات الداخلية | الرسائل والتعاميم والإشعارات محفوظة داخل النظام، وتُعرض عبر الويب والتطبيق؛ وتُرسل تنبيهات Push عبر FCM عند تفعيلها | لا يعتمد النظام على SMTP أو مزود بريد خارجي في نطاقه الحالي |
| الويب و Flutter | العرض، والإدخال، والتحقق الأولي لتحسين التجربة | لا يفرضان أي قاعدة أمنية |
| pg_cron | تحديث الإحصاءات، والمصالحة، والاحتفاظ، وتنبيهات الـ SLA | — |

## 2. المخططات (schemas)
| المخطط | معرَّض للـ API | المحتوى |
|---|---|---|
| `public` | نعم | جداول التطبيق، و views بـ `security_invoker`، ودوال RPC (`SECURITY INVOKER` افتراضياً) |
| `private` | لا | دوال `SECURITY DEFINER`، والـ materialized views، و `admin_intents`، وجداول المزامنة الداخلية، والعدادات |
| `audit` | لا | `audit_log` (مقسَّم)، و `audit_partition_seals`، و `audit_retention_log` |
| `ref` | نعم (قراءة فقط) | بيانات المصحف المرجعية |
| `auth` و `storage` و `realtime` | يديرها Supabase | — |

## 3. طبقات الـ API
1. **REST** `/rest/v1/<table>`: للقراءة. والكتابة المباشرة مسموحة فقط على جداول محددة في [04-rls](04-rls-policies.md#grants) (مثل `messages` و `notifications.read_at`).
2. **RPC** `/rest/v1/rpc/<fn>`: كل كتابة على الجداول الحساسة. انظر [05](05-api-contracts.md).
3. **Admin API** `/api/v1/*`: انظر [openapi.yaml](openapi.yaml).

## 4. الاصطلاحات العامة
| البند | القاعدة |
|---|---|
| المعرفات | `uuid` (v7 حين يتوفر، وإلا `gen_random_uuid()`) |
| أعمدة كل جدول تشغيلي | `id`، و `created_at timestamptz`، و `created_by uuid`، و `updated_at`، و `updated_by`، و `version int` (يزيد مع كل تعديل) |
| الإدخال من الموبايل | `client_op_id uuid` مع `UNIQUE (created_by, client_op_id)` |
| الوقت | `timestamptz` بتوقيت UTC. التاريخ التشغيلي `date` بتوقيت المركز (`centers.timezone`، الافتراض أ1) |
| النصوص | `text` مع CHECK على الطول. الأسماء تُطبَّع (إزالة المسافات الزائدة) |
| الحذف | لا حذف فعلي للجداول التشغيلية. يُستخدم `voided_at` أو `archived_at` أو `status`. الحذف الفعلي فقط حسب [08](08-privacy-retention.md) |
| المبالغ | `numeric(14,2)` مع `currency char(3)` (انظر D26) |
| الترقيم | عدادات بلا فجوات في `private.counters(scope, year, value)` مع `SELECT ... FOR UPDATE` |
| التسمية | الجداول بصيغة الجمع snake_case، والدوال بصيغة فعل_اسم، والصلاحيات بصيغة `module.action[:qualifier]` |

## 5. صيغة الأخطاء
كل RPC يرفع خطأ بـ `RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = '<code>', DETAIL = '<json>'`. والعملاء يحولونه إلى:
```json
{ "code": "forbidden", "message_ar": "لا تملك صلاحية تسجيل التسميع لهذه الحلقة", "details": { "permission": "recitation.write", "circle_id": "..." } }
```
| code | HTTP (Admin API) | المعنى |
|---|---|---|
| `unauthenticated` | 401 | لا توكن، أو توكن غير صالح |
| `mfa_required` | 403 | محجوز: لا تُرجعه أي عملية منذ D77 (المصادقة الثنائية اختيارية) |
| `forbidden` | 403 | لا صلاحية |
| `not_found` | 404 | غير موجود، **أو غير مرئي للمستخدم** (لا نكشف الوجود) |
| `validation_failed` | 422 | مدخلات غير صالحة، مع `details.fields` |
| `invalid_state` | 409 | الحالة لا تسمح بالعملية |
| `stale_version` | 409 | `expected_version` لا يطابق |
| `conflict` | 409 | تعارض في المزامنة، مع `details.server_row` |
| `duplicate` | 200 / 409 | عملية مكررة. في المزامنة تُرجع النتيجة الأصلية |
| `in_progress` | 409 | عملية بنفس مفتاح التكرار قيد التنفيذ |
| `idempotency_key_reused` | 422 | نفس المفتاح لكن ببيانات مختلفة |
| `rate_limited` | 429 | تجاوز المعدل |
| `app_version_unsupported` | 426 | إصدار التطبيق أقدم من الحد الأدنى |
| `device_revoked` | 403 | الجهاز ملغى |

## 6. إصدارات الـ API
- `api_version` في `/api/v1/config`. عقود RPC تُجمَّد لكل وحدة عند بوابة مرحلتها (v1).
- التغيير الكاسر يكون بدالة جديدة (`fn_v2`)، وتبقى القديمة إصداراً واحداً على الأقل.
- حمولة المزامنة تحمل `schema_version`، والخادم يقبل الإصدار الحالي والذي قبله.

## 7. هيكل المستودع
```
sufraa/
  apps/web/                 Next.js (App Router)
    app/(auth)/ app/(dashboard)/ app/api/v1/ app/verify/[code]/
    lib/supabase/ lib/server/admin-client.ts (الوحيد المسموح له service_role)
  apps/mobile/              Flutter
    lib/core/{api,auth,sync,storage,config}/ lib/features/*/
    assets/mushaf/          بيانات الأسطر للاقتراح دون اتصال
  supabase/
    migrations/  tests/ (pgTAP)  seed/ref/ (المصحف)  seed/dev/  config.toml
  packages/api-contracts/   openapi.yaml + JSON Schemas → توليد أنواع TS و Dart
  packages/test-vectors/    suggest_quarters.json (500 حالة) + أمثلة القواعد
  tests/api/ tests/e2e/
  scripts/                  backup, restore-drill, restore-verify, catalog-snapshot, migrate-storage
  docs/
```

## 8. التقنيات والإصدارات (تُثبَّت في ops/versions.md)
- Next.js 15، و TypeScript، و Tailwind، و shadcn/ui، و `@supabase/ssr`، و Zod، و TanStack Table، و Recharts، و SheetJS، و `@react-pdf/renderer`، و `@noble/ed25519`.
- Flutter (stable)، و `supabase_flutter`، و drift + `sqlcipher_flutter_libs`، و `flutter_secure_storage`، و `firebase_messaging`، و `sentry_flutter`.
- Postgres بالإصدار الرئيسي المطابق للسحابة (D21)، و pgTAP، و pg_cron، و pg_trgm، و pgcrypto.

## سجل التغييرات
- v0.1: المسودة الأولى للمراجعة.
- v0.2 (تعديل منك): المراسلات داخلية بالكامل (داخل النظام + Push عبر FCM)، **دون SMTP أو مزود بريد خارجي**. سُجِّل كقرار D31، وأثره على الوثائق الأخرى في decisions.md.
