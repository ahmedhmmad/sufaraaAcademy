# وثائق المرحلة 0: المواصفة التنفيذية لنظام أكاديمية سفراء القرآن

**الحالة**: مسودة للمراجعة. **لم تُعتمد بعد.** لا يبدأ أي كود تطبيق قبل اعتمادها وحسم القرارات المعلَّمة ★ في [decisions.md](decisions.md).

**المرجع الأعلى**: خطة المسودة الخامسة المعتمدة. إذا تعارضت هذه الوثائق مع الخطة، يُبلَّغ عن التعارض في سجل القرارات، ولا يُحسم بصمت.

## الفهرس
| الملف | المحتوى |
|---|---|
| [spec/01-architecture.md](spec/01-architecture.md) | المعمارية، طبقات الـ API، المخططات، الاصطلاحات |
| [spec/02-data-model.md](spec/02-data-model.md) | ERD والجداول والقيود والفهارس والـ triggers |
| [spec/03-permissions-matrix.md](spec/03-permissions-matrix.md) + [permissions.yaml](spec/permissions.yaml) | كتالوج الصلاحيات، والأدوار، والمصفوفة الكاملة، وتعارض المهام |
| [spec/04-rls-policies.md](spec/04-rls-policies.md) | دوال الصلاحيات، وسياسات كل جدول، والتخزين، والامتيازات |
| [spec/05-api-contracts.md](spec/05-api-contracts.md) + [openapi.yaml](spec/openapi.yaml) | عقود RPC و Admin API والمزامنة |
| [spec/06-business-rules.md](spec/06-business-rules.md) | قواعد العمل مع أمثلة محسوبة |
| [spec/07-offline-sync.md](spec/07-offline-sync.md) | بروتوكول المزامنة دون اتصال |
| [spec/08-privacy-retention.md](spec/08-privacy-retention.md) | الخصوصية والاحتفاظ والمحو |
| [spec/09-acceptance-criteria.md](spec/09-acceptance-criteria.md) | معايير القبول لكل مرحلة |
| [spec/10-test-strategy.md](spec/10-test-strategy.md) | خطة الاختبار والاختبارات الأمنية |
| [spec/11-authentication.md](spec/11-authentication.md) | الدخول واستعادة كلمة المرور (بلا بريد، D31) |
| [spec/12-phase1-notes.md](spec/12-phase1-notes.md) | **انحرافات المرحلة 1 عن المواصفة وقيودها المعروفة (للاعتماد)** |
| [ops/backup-restore.md](ops/backup-restore.md) | النسخ الاحتياطي والاستعادة |
| [ops/vps-migration.md](ops/vps-migration.md) | الانتقال إلى VPS والتحقق |
| [ops/monitoring.md](ops/monitoring.md) | المراقبة والتنبيهات |
| [ops/secrets-config.md](ops/secrets-config.md) | الإعدادات والأسرار |
| [ops/deploy.md](ops/deploy.md) | البيئات والنشر و CI |
| [ops/versions.md](ops/versions.md) | سجل الإصدارات |
| [decisions.md](decisions.md) | سجل القرارات الرسمي |

## كيف تراجع
1. ابدأ بـ [decisions.md](decisions.md) واحسم البنود ★.
2. راجع المصفوفة [03](spec/03-permissions-matrix.md)، وقواعد العمل [06](spec/06-business-rules.md)، فهما الأكثر تأثيراً على سلوك النظام.
3. علّق على أي بند. كل تعديل يُسجَّل في سجل التغييرات أسفل الوثيقة المعنية.

## الافتراضات العامة المعلنة
- **أ1**: لكل مركز منطقة زمنية `timezone`، والتواريخ التشغيلية (حضور، تسميع) تُحسب بتوقيت المركز. **إضافة لم تُذكر في الخطة**، ولازمة لمراكز في بلدان مختلفة (نتيجة D7).
- **أ2**: اللغة العربية هي لغة الواجهة الأولى (D18 مفتوح).
- **أ3**: كل المبالغ `numeric(14,2)`. العملات بثلاثة منازل عشرية (مثل الدينار الكويتي) **تحتاج قراراً**، وأُضيفت إلى سجل القرارات كـ D26.
