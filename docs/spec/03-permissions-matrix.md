# 03: مصفوفة الصلاحيات الكاملة

**المصدر الآلي**: [permissions.yaml](permissions.yaml). منه تُولَّد migration لجدولَي `permissions` و `role_permissions`، ومنه تُولَّد اختبارات pgTAP للمصفوفة. **أي اختلاف بين هذا الملف والـ yaml يُعد خطأ**، والـ yaml هو المرجع.

## 1. رموز النطاق
| الرمز | المعنى | كيف يُحسب |
|---|---|---|
| **G** | كل المراكز | دور عام |
| **C** | مراكز عضويته بذلك الدور | `center_memberships` نشطة |
| **C\*** | مركزه، **إذا** كان `centers.settings.allow_supervisor_manage = true` (D4) | كما في C، مع فحص الإعداد |
| **O** | حلقاته | `circle_teachers` نشطة |
| **S** | نفسه | `auth.uid()` |
| **K** | أبناؤه | `guardian_students` |
| **h** و **c** | حلقات التحفيظ فقط، أو حلقات الدورات فقط | `circles.type` |
| **+** | بمنحة فردية فقط (`user_permission_grants`) | — |
| **R** | قراءة | — |
| **—** | لا شيء | — |

**تنبيه**: المدير `admin` لا يتجاوز تعارض المهام، ولا يقرأ الرسائل الخاصة (انظر 4).

## 2. المصفوفة
الأعمدة: مدير (AD)، مشرف عام (GS)، سكرتير (SE)، م. تحفيظ (HS)، م. دورات (CS)، محاسب (AC)، مشرف مركز (CSup)، معلم (T)، طالب (St)، ولي أمر (Gu).

### 2.1 الحسابات والإدارة
| الصلاحية | الوصف | AD | GS | SE | HS | CS | AC | CSup | T | St | Gu |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `users.create_staff` | إنشاء حساب موظف أو معلم | G | G | G | — | — | — | C\* (معلم أو موظف فقط) | — | — | — |
| `users.create_student` | إنشاء حساب طالب | G | G | G | — | — | — | C\* | — | — | — |
| `users.create_guardian` | إنشاء حساب ولي أمر | G | G | G | — | — | — | C\* | — | — | — |
| `users.disable` | تعطيل حساب | G | G | G | — | — | — | C\* (غير الإداريين) | — | — | — |
| `staff.reset_password` | إعادة تعيين كلمة مرور موظف (لا استعادة بالبريد، D31) | G | G (D33 معتمد) | — | — | — | — | — | — | — | — |
| `students.reset_password` | إعادة تعيين كلمة مرور طالب | G | G | G | — | — | — | C | O | — | K |
| `guardians.reset_password` | إعادة تعيين كلمة مرور ولي أمر | G | G | G | — | — | — | C | — | — | — |
| `users.reset_mfa` | إعادة تعيين MFA | G (لمدير: موافقة مديرَين) | — | — | — | — | — | — | — | — | — |
| `roles.assign_global` | منح الأدوار العامة | G | — | — | — | — | — | — | — | — | — |
| `centers.assign_supervisor` | تعيين مشرف مركز | G | G | G | — | — | — | — | — | — | — |
| `permissions.grant` | المنح الفردية | G | — | — | — | — | — | — | — | — | — |
| `settings.manage` | الإعدادات العامة والمسارات وقواعد المراسلة | G | — | — | — | — | — | — | — | — | — |
| `center_settings.manage` | إعدادات المركز | G | G | — | — | — | — | — | — | — | — |
| `devices.revoke` | إلغاء جهاز | G | G | — | — | — | — | C (أجهزة مركزه) | — | — | — |
| `audit.read` | سجل التدقيق | G | G | — | — | — | — | — | — | — | — |

### 2.2 الهيكل الإداري
| الصلاحية | AD | GS | SE | HS | CS | AC | CSup | T | St | Gu |
|---|---|---|---|---|---|---|---|---|---|---|
| `centers.manage` | G | G | G | — | — | — | — | — | — | — |
| `centers.read` | G | G | G | G | G | G | C | C | — | — |
| `staff.read` (قراءة الطاقم وعضوياته؛ **أُضيفت في المرحلة 1**، لأن مشرف المركز يجب أن يرى طاقم مركزه حتى مع إغلاق D4) | G | G | G | G | G | G | C | — | — | — |
| `staff.manage` (العضويات وتعيين المعلمين) | G | G | G | — | — | — | C\* | — | — | — |
| `circles.manage` | G | G | G | G h | G c | — | C\* | — | — | — |
| `courses.manage` | G | G | G | — | G | — | C\* | — | — | — |
| `circles.read` | G | G | G | G | G | — | C | O | S | K |
| `students.manage` | G | G | G | — | — | — | C\* | — | — | — |
| `students.read` | G | G | G | G | G | G (للمكافآت) | C | O | S | K |
| `students.read_pii` (الهوية غير المقنّعة) | G | — | G | — | — | — | C | — | S | K |
| `pii.export` | G | — | G | — | — | — | — | — | — | — |
| `enrollments.manage` | G | G | G | G h | G c | — | C | — | — | — |
| `enrollments.cross_center` (D3) | G | G | G | — | — | — | — | — | — | — |
| `guardians.link` | G | G | G | — | — | — | C | — | — | — |
| `consents.record` | G | G | G | — | — | — | C | — | — | K (لأبنائه) |

### 2.3 الحضور والتسميع والخطط
| الصلاحية | AD | GS | SE | HS | CS | AC | CSup | T | St | Gu |
|---|---|---|---|---|---|---|---|---|---|---|
| `attendance.write` | G | — | — | G h | G c | — | C | O | — | — |
| `attendance.read` | G | G | G | G | G | — | C | O | S | K |
| `recitation.write` | G | — | — | G | — | — | C | O | — | — |
| `recitation.edit_own` (خلال مدة التعديل) | — | — | — | — | — | — | — | O (سجلاته) | — | — |
| `recitation.edit_any` | G | — | — | G | — | — | C | — | — | — |
| `recitation.void` | G | — | — | G | — | — | C | O (سجلاته خلال المدة) | — | — |
| `recitation.backdate` | G | — | — | G | — | — | C | — | — | — |
| `recitation.read` | G | G | G | G | G | — | C | O | S | K |
| `plans.manage` | G | — | — | G | — | — | C | O | — | — |
| `plans.read` | G | G | G | G | — | — | C | O | S | K |
| `sync.review` (عرض المرفوضات وإعادة تقديمها) | G | — | — | G | G | — | C | — | — | — |

### 2.4 الاختبارات والتقييم
| الصلاحية | AD | GS | SE | HS | CS | AC | CSup | T | St | Gu |
|---|---|---|---|---|---|---|---|---|---|---|
| `evaluation_templates.manage` | G | — | — | G h | G c | — | — | — | — | — |
| `exams.create` | G | — | — | G h | G c | — | C | — | — | — |
| `exams.score` | G | — | — | G h | G c | — | C | O + المختبِر المعيَّن | — | — |
| `exams.approve` | G | G | — | G h | G c | — | — | — | — | — |
| `exams.reopen` | G | — | — | G h | G c | — | — | — | — | — |
| `exams.read` | G | G | G | G | G | — | C | O | S (بعد الاعتماد) | K (بعد الاعتماد) |
| `course_grades.write` | G | — | — | — | G | — | C | O | — | — |
| `course_results.approve` | G | G | — | — | G | — | — | — | — | — |
| `course_feedback.submit` | — | — | — | — | — | — | — | — | S | — |
| `course_feedback.read` | G | G | — | — | G | — | C | — (مجمَّع فقط) | — | — |

### 2.5 الاعتماد والطلبيات
| الصلاحية | AD | GS | SE | HS | CS | AC | CSup | T | St | Gu |
|---|---|---|---|---|---|---|---|---|---|---|
| `workflows.manage` | G | — | — | — | — | — | — | — | — | — |
| `requests.create` | G | G | G | G | G | G | C | C | — | — |
| `requests.read` | G | G | G | own | own | G | C | own | — | — |
| `requests.approve:center` | — | — | — | — | — | — | C | — | — | — |
| `requests.approve:secretary` | — | — | G | — | — | — | — | — | — | — |
| `requests.approve:general` | — | G | — | — | — | — | — | — | — | — |
| `requests.approve:admin` (D84) | G | — | — | — | — | — | — | — | — | — |
| `requests.execute` | — | — | G | — | — | G | — | — | — | — |
| `approvals.escalated` (المعتمِد البديل عند التصعيد؛ المدير بـ D85) | G | G | — | — | — | — | — | — | — | — |

### 2.6 الشهادات
| الصلاحية | AD | GS | SE | HS | CS | AC | CSup | T | St | Gu |
|---|---|---|---|---|---|---|---|---|---|---|
| `certificates.templates.manage` | G | G | — | — | — | — | — | — | — | — |
| `certificates.grant:hifz` (ختم، أجزاء، إجازة) | + | G | — | G | — | — | + | — | — | — |
| `certificates.grant:course` | + | G | — | — | G | — | + | — | — | — |
| `certificates.grant:honor` | + | G | — | — | — | — | + | — | — | — |
| `certificates.revoke` | G | G | — | — | — | — | — | — | — | — |
| `certificates.read` | G | G | G | G | G | — | C | O | S | K |
| `signatories.manage` | G | G | — | — | — | — | — | — | — | — |

التوقيع ليس صلاحية دور. هو عضوية في `signatories` + خطوة في مسار الشهادة.

### 2.7 المالية
| الصلاحية | AD | GS | SE | HS | CS | AC | CSup | T | St | Gu |
|---|---|---|---|---|---|---|---|---|---|---|
| `finance.read` | R G | R G | — | — | — | G | R C (خزينة مركزه ومصروفاته) | — | — | — |
| `finance.post_entry` (قيود يدوية) | — | — | — | — | — | G | — | — | — | — |
| `finance.reverse` | — | — | — | — | — | G (بسبب، ويُبلَّغ المشرف العام) | — | — | — | — |
| `finance.pay` | — | — | — | — | — | G | — | — | — | — |
| `finance.close_period` | — | G | — | — | — | — | — | — | — | — |
| `finance.reopen_period` | G + GS (موافقة الاثنين) | | — | — | — | — | — | — | — | — |
| `fx.manage` | — | — | — | — | — | G | — | — | — | — |
| `expenses.create` | — | — | — | — | — | G | C | — | — | — |
| `expenses.approve` (عبر المسار) | — | G | — | — | — | — | C (خطوة أولى) | — | — | — |
| `donations.record` | — | — | G | — | — | G | — | — | — | — |
| `donations.read` | R G | G | G | — | — | G | — | — | — | — |
| `rewards.propose` | — | — | — | G | G | — | C | O | — | — |
| `rewards.approve` | — | G | — | — | — | — | — | — | — | — |
| `rewards.read` | G | G | — | G | G | G | C | O | S | K |
| `payroll.prepare` | — | — | — | — | — | G | — | — | — | — |
| `payroll.approve` | — | G | — | — | — | — | — | — | — | — |
| `payroll.read` | R G | G | — | — | — | G | — | — | — | — |
| `payslip.read_own` | S | S | S | S | S | S | S | S | — | — |
| `budgets.manage` | — | G | — | — | — | G | — | — | — | — |
| `compensation.manage` | — | G | — | — | — | G | — | — | — | — |

كل صلاحية مالية من `sensitive = true` (تصنيف للتدقيق والمراجعة). منذ D77 لا يتطلب التصنيف `aal2`: المصادقة الثنائية اختيارية لكل مستخدم.

### 2.8 المراسلات والأرشيف والخصوصية والإحصاءات
| الصلاحية | AD | GS | SE | HS | CS | AC | CSup | T | St | Gu |
|---|---|---|---|---|---|---|---|---|---|---|
| `messages.send` | حسب `messaging_rules` (3) | | | | | | | | | |
| `circulars.send` | G | G | G | G h | G c | — | C | O (لحلقاته وأولياء أمورهم) | — | — |
| `archive.manage` | G | — | G | — | — | — | — | — | — | — |
| `archive.read` | G | G | G | G (عام) | G (عام) | G (مالي وعام) | C (عام) | — | — | — |
| `archive.read_restricted` | G | G | G | — | — | — | — | — | — | — |
| `messages.investigate` (D22) | G + GS (موافقة الاثنين، ومدقق) | | — | — | — | — | — | — | — | — |
| `data_requests.create` | G | — | G | — | — | — | — | — | — | K |
| `data_requests.approve` | — | G | — | — | — | — | — | — | — | — |
| `imports.use` (مع صلاحية الوحدة المعنية) | G | G | G | G | G | G | C | O | — | — |
| `stats.read` | G | G | G | G h | G c | G (مالي) | C | O | S | K |

## 3. قواعد المراسلة الافتراضية (`messaging_rules`)
| من \ إلى | الإدارة العامة | مشرف مركز | معلم | طالب | ولي أمر | محاسب |
|---|---|---|---|---|---|---|
| الإدارة العامة (AD، GS، SE، HS، CS) | any | any | any | any | any | any |
| المحاسب | any | any | same_center | — | — | — |
| مشرف المركز | any | any | same_center | same_center | same_center | any |
| المعلم | — (عبر مشرفه) | same_center | same_center | same_circle | same_circle | — |
| الطالب | — | same_center | same_circle | — | — | — |
| ولي الأمر | — | same_center | same_circle | — | — | — |

`same_circle` تعني أن يجمعهما تسجيل أو تدريس نشط في نفس الحلقة. و `same_center` تعني مركز العضوية أو المركز الأساسي للطالب. **قيم افتراضية تحتاج موافقتك (جزء من D17).**

## 4. تعارض المهام (Separation of Duties)
تُفرض في قاعدة البيانات، **ولا يستثنى منها المدير**:
| # | القاعدة | مكان الفرض |
|---|---|---|
| SoD-1 | لا يعتمد أحد طلباً أو مصروفاً أو مكافأة أو كشفاً هو صاحبه | `act_on_approval` |
| SoD-2 | لا يعتمد أحد مستويين متتاليين لنفس الطلب (إلا بـ `allow_same_actor_as_previous`) | `act_on_approval` |
| SoD-3 | من أعدّ كشف الرواتب لا يعتمده | `act_on_approval` (`prepared_by`) |
| SoD-4 | من اعتمد المصروف لا يصرفه (يمكن استثناء مركز صغير بإعداد صريح مدقق) | `pay()` |
| SoD-5 | المختبِر لا يعتمد نتيجة اختبار رصدها | `approve_exam()` و CK في `exams` |
| SoD-6 | لا يصدر أحد شهادة لنفسه أو لابنه | `request_certificate()` |
| SoD-7 | لا يمنح المدير نفسه منحة فردية، ولا يعيد تعيين MFA الخاص به | Admin API و `authorize_admin_action` |
| SoD-8 | لا يعيد المرسل الأصلي تقديم عمليته المرفوضة إلا بصلاحية سارية فعلاً | `resubmit_rejection()` |
| SoD-9 | إعادة فتح فترة مالية، وقراءة رسائل للتحقيق، وإعادة تعيين MFA لمدير: كلها تتطلب موافقة شخصين | `dual_control` في `admin_intents` |

## 5. تعدد الأدوار (أمثلة محسوبة)
| الشخص | مصادر صلاحياته | النتيجة |
|---|---|---|
| أحمد: مشرف المركز (أ) ومعلم في حلقة بالمركز (ب) | CSup@أ، و T@حلقة-ب | يدير طلاب (أ) إذا كان C\* مفعّلاً. يسجل التسميع لكل حلقات (أ) ولحلقته في (ب) فقط. لا يرى طلاب (ب) الآخرين |
| فاطمة: سكرتيرة عامة وولية أمر لطالب | SE (G)، و Gu (K) | تملك صلاحيات السكرتير على الكل. كولية أمر لا تكتسب شيئاً إضافياً. **SoD-6**: لا تصدر شهادة لابنها حتى لو مُنحت صلاحية |
| خالد: معلم أُعطي منحة `certificates.grant:hifz` لمركز (أ) | T@حلقة، ومنحة@أ | يصدر شهادات تحفيظ لطلاب (أ) فقط، ولا يصدر لطلاب مراكز أخرى |

## صلاحيات المرحلة 3 (خطة v2، migration مستقل `20261028000001`)
| الصلاحية | مدير | مشرف عام | سكرتير | م. تحفيظ | م. دورات | مشرف مركز | معلم | ملاحظات |
|---|---|---|---|---|---|---|---|---|
| `teacher_attendance.record` | — | — | — | — | — | — | S | إقرار المعلم بحضوره (سجل واحد/يوم) |
| `teacher_attendance.read` | G | G | G | G | G | C | S | |
| `teacher_attendance.correct` (حساسة) | G | G | — | — | — | — | — | تصحيح الحالات الطارئة وإدخال سجلات سابقة |
| `work.record_past_day` (حساسة) | G | G | — | — | — | — | — | «تسجيل الأعمال للأيام السابقة». **افتراض A1**: المدير ومن هم في مستواه = المدير والمشرف العام. تحل محل `recitation.backdate` |
| `work.close_day` (حساسة) | G | G | — | — | — | — | — | إغلاق سجلات يوم (غير إلزامي) وفتحه |
| `work.correct_closed_day` (حساسة) | G | G | — | — | — | — | — | الكتابة في يوم مغلق |
| `juz.confirm_completion` | G | — | — | G | — | C | O | تأكيد إتمام الجزء وترحيل الفائض |

## سجل التغييرات
- v0.2 (المرحلة 3): أُضيف قسم «صلاحيات المرحلة 3». `recitation.backdate` لم تعد مستخدمة (A4 في 15-phase3-notes).
- v0.1: المسودة الأولى. **تفاصيل أُضيفت على مصفوفة الخطة**:
  - المحاسب يقرأ الطلاب لغرض المكافآت.
  - المعلم يقترح المكافآت ويرسل تعاميم لحلقاته.
  - ولي الأمر يعيد تعيين كلمة مرور ابنه (من تصميم الدخول 3.5).
  - إعادة فتح الفترة المالية وقراءة الرسائل للتحقيق بموافقة شخصين.

  كلها **تحتاج تأكيدك** ضمن مراجعة هذه الوثيقة.
