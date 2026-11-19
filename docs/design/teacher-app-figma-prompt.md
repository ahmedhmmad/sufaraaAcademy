# برومبت تصميم تطبيق المعلم في Figma

**الاستعمال**:
1. انسخ البرومبت في §1 كما هو إلى Figma (Figma Make أو First Draft).
2. بعدها أرسل البرومبتات الإضافية في §2 واحداً واحداً، لكل مجموعة شاشات، لأن البرومبت الواحد الطويل يُنتج شاشات أقل دقة.
3. البرومبت بالإنجليزية لأن أدوات Figma تفهمها أدق، **والنصوص داخل الشاشات عربية كما هي مكتوبة**.

**المرجع**: [50-teacher-app-plan.md](../spec/50-teacher-app-plan.md) §6 والهوية في `CLAUDE.md`. بعد التصميم تُعرض الشاشات للاعتماد قبل أي كود.

---

## 1. البرومبت الأساسي (النظام البصري + شاشة «يومي»)

```text
Design a native mobile app (iOS and Android, 390×844 frame) for teachers at "Sufaraa Al-Quran Academy" (أكاديمية سفراء القرآن), a Quran memorization academy with several centers. The whole UI is Arabic, right-to-left (RTL). Mirror every layout: back arrows point right, lists and labels align right, numbers stay Western digits (0-9).

USERS: Quran teachers, often non-technical, using the phone one-handed in a classroom, sometimes with weak internet. Priorities: big tap targets (min 48px), few taps per student, clear success feedback, readable at arm's length.

BRAND (use ONLY these colors, no generic blue/grey/yellow, no gradients except the gold one):
- navy #0F2352: titles, emphasized text, secondary buttons, table borders
- navy-900 #0A1838: dark surfaces, top app bar
- navy-50 #EEF2FB: alternating list rows, light hints
- gold #C9972B: highlights, active tab, distinguished borders
- gold gradient #E6C373 → #C9972B → #A87A1D: ONLY the main action button of each screen and celebratory badges (juz completed)
- gold-700 #845C17: field labels on white (e.g. "اسم الحلقة :")
- gold-soft #F7EFD9: soft gold backgrounds
- ink #16203A main text, ink-muted #5B6478 secondary text
- line #E6E2D6 card dividers
- paper #FBFAF6 app background (warm off-white)
- Status colors ONLY for status meaning: ok green (present, saved), warn orange (late), bad red (absent, error), info blue (excused/information). Never decorative.
FONT: Tajawal for everything (Regular 400, Medium 500, Bold 700). Title 22/30, section 18/26, body 16/24, caption 13/18.
SHAPES: cards radius 14, buttons radius 12, chips fully rounded. Subtle shadows only on floating elements.
CIRCLE KIND TAG (always used to tell the two circle types apart, never another badge):
- Hifz circle (حلقة تحفيظ): light gold chip (gold-soft bg, gold-700 text) with an open-Mushaf icon, plus a thin gold stripe on the card's right edge.
- Course (دورة): light navy chip (navy-50 bg, navy text) with a board/lesson icon, plus a thin navy stripe on the card's right edge.

NAVIGATION: bottom tab bar (RTL order from right): "يومي" (today, home icon), "طلابي" (my students), "التقارير" (reports), "الرسائل" (messages with unread badge). A bell icon with a badge sits in the top app bar for notifications. Top app bar: navy-900 with the academy logo mark at right, screen title in white.

FIRST SCREEN TO DESIGN: "يومي" (Today), in 4 states as separate frames:
1) Before attendance acknowledgment: greeting "السلام عليكم، أ. أحمد" , a date selector chip "اليوم: الأربعاء 19 نوفمبر" (tap opens a picker limited to the last 7 days), a large card explaining "أقرّ حضورك أولاً لتظهر أسماء الطلاب", and the main gold-gradient button "أقرّ حضوري اليوم". The circle list is shown collapsed/disabled.
2) After acknowledgment: a green confirmation strip "سُجّل حضورك 08:12", then cards for today's circles. Each card: circle name ("حلقة الفرقان")، KindTag, schedule time "من 16:00 إلى 18:00", student count "18 طالباً", a progress hint "سُجّل 12 من 18", and a chevron.
3) A circle cancelled today: card greyed with ink-muted text and reason "ملغاة: اختبارات المدرسة".
4) Day closed by supervisor: lock icon and "اليوم مغلق، التعديل للمشرف".
Also show an "offline" banner variant at the top: navy-50 bar with a cloud-off icon "لا اتصال بالإنترنت".
```

---

## 2. برومبتات الشاشات التالية (كل واحد على حدة، بعد الأساسي)

### 2-أ الحلقة اليوم (حضور الطلاب)
```text
Same app and design system as before. Design the screen "الحلقة اليوم" for circle "حلقة الفرقان" (hifz KindTag in the header).
- Header: circle name, KindTag, date chip, and a counter row: "حاضر 15 · متأخر 1 · غائب 2 · معذور 0" using status colors as small dots only.
- A wide outlined button "تحضير الكل" (mark everyone present) above the list.
- Student rows (alternating navy-50 / white): student name (Bold 16), program line in ink-muted ("تحفيظ - الجزء 27" or "قراءة عربية - القاعدة النورانية ص 14"), and a 4-option segmented control on the left side: حاضر / متأخر / غائب / معذور (selected option filled with its status color, white text). 
- After choosing present or late, the row shows a small gold "رصد" button that opens the student work sheet. Absent or excused rows show no "رصد" button (rule: no work for absent students).
- Sticky bottom bar: gold-gradient button "حفظ الحضور" and a success toast variant "حُفظ حضور 18 طالباً".
Provide frames: initial (no statuses), mixed statuses, saved.
```

### 2-ب رصد الطالب
```text
Same design system. Design a bottom sheet / full screen "رصد الطالب" for student "محمد علي" (program: تحفيظ). 
- Top: student name, current juz chip "الجزء 27 · 14 من 20 صفحة" with a thin gold progress bar.
- Work type selector as large chips: "حفظ جديد" / "مراجعة" / "واجب" / "تثبيت" / "قراءة" (reading only appears for book-based programs).
- Quran position: two pickers "من: سورة النبأ آية 1" and "إلى: سورة النبأ آية 16", prefilled by default to start right after the last memorized verse (show a small hint "يبدأ من بعد آخر حفظ").
- Pages amount: big stepper with quick chips ¼ ½ ¾ 1 1½ 2, current value "1 صفحة", and an "مقترح من الآيات: 1 صفحة" hint in gold-700 that the teacher can accept or change.
- Optional note field "ملاحظة (اختياري)".
- If the student has open assignments, show a card "واجب مفتوح من 17 نوفمبر: 1 صفحة" with a toggle "هذا الحفظ يُنجز الواجب".
- Today's recorded works for this student listed below as small cards with edit and cancel (cancel asks for a reason).
- Bottom: primary gold-gradient button "حفظ والانتقال للطالب التالي" and secondary navy outline "حفظ فقط".
- Celebration state: when the juz completes, show a dialog with a gold medal icon and a gold-gradient badge, text "أتمّ الطالب الجزء 27، وانتقل إلى الجزء 28". No emoji anywhere in the app.
- Error state: inline red message "لا يُرصد أداء لطالب غائب أو معذور".
```

### 2-ج تقدم الطالب وسجله
```text
Same design system. Design "تقدم الطالب" for "محمد علي".
- Header card: name, circle with KindTag, program, joined date.
- Juz map: a 5×6 grid of 30 juz tiles (RTL, juz 1 at top-right). Completed juz in gold, current juz half-filled gold with outline, not started in navy-50. Caption under the grid: "أتمّ 4 أجزاء · الحالي 27".
- Stats row of three small cards: "الحفظ هذا الشهر 12 صفحة", "المراجعة 30 صفحة", "الحضور 92%".
- Program progress bar for book programs: "القاعدة النورانية: 40 من 60 صفحة".
- Recent works list grouped by date with type chips (حفظ جديد / مراجعة / واجب) and the verse range "النبأ 1–16".
```

### 2-د التقارير (الشهري ورصد الاختبار)
```text
Same design system. Two screens.
1) "التقرير الشهري" for November 2026 for circle "حلقة الفرقان": header with month switcher; a summary card with a multiline field "الدروس المنجزة" and a number field "عدد اللقاءات" showing "مقترح من الحضور: 12" that the teacher can accept; then a student list with per-student totals (حفظ، مراجعة، حضور) and a "ملاحظة" button opening a note sheet. Status chip at top: "مسودة" (gold-soft) or "معتمد" (green, read-only lock).
2) "رصد اختبار" for exam "اختبار الجزء 30": examinee list; tapping one opens a score sheet with criteria rows (الحفظ من 60، التجويد من 20، الأداء من 20) as number inputs, plus mistakes and hints counters (- / +), and a live read-only total "المجموع 82 · جيد جداً" computed and labeled "يحسبه النظام". Button "حفظ الدرجات".
```

### 2-هـ الرسائل والإشعارات والحساب والحالات
```text
Same design system. Design:
1) "الرسائل": conversation list (avatar initials in navy circles, name, last message preview, time, unread gold dot) and a conversation screen with RTL chat bubbles (mine: navy with white text on the right; theirs: white with line border on the left), and a composer.
2) "الإشعارات": list grouped "اليوم" / "سابقاً", each with an icon by type, title, time, unread state with gold-soft background; a "تعليم الكل كمقروء" text button.
3) "الدخول": logo on top of a navy-900 header, fields "اسم المستخدم أو البريد" and "كلمة المرور", gold-gradient "دخول", and a note "نسيت كلمة المرور؟ تواصل مع مشرف المركز" (no email reset). Plus "تغيير كلمة المرور" forced screen and a 6-digit "رمز التحقق" screen.
4) "حسابي": name, center, role, change password, app version, logout.
5) System states as full screens or banners: "لا اتصال بالإنترنت", "يلزم تحديث التطبيق" with a store button, "انتهت الجلسة، سجّل الدخول من جديد", and (for a later version) "عمليات بانتظار الإرسال: 3" with a sync icon.
```

---

## 3. ما يُراجَع في التصميم قبل اعتماده
- الألوان من جدول الهوية **فقط**، بلا أزرق أو رمادي عام.
- الخط Tajawal، والاتجاه RTL في كل شاشة.
- `KindTag` هو الوحيد الذي يميز الحلقة من الدورة.
- ألوان الحالات للحالة فقط، لا للزينة.
- الوقت بصيغة «من 16:00 إلى 18:00».
- لا إيموجي.
- أهداف اللمس 48px على الأقل، والزر الرئيسي في متناول الإبهام.
- كل شاشة لها حالات: فارغة، وتحميل، وخطأ، ولا اتصال.
