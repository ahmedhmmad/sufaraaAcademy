import { useMemo, useState, type ReactNode } from "react";

type Tab = "today" | "students" | "reports" | "messages";
type View = "home" | "circle" | "work";
type Status = "present" | "late" | "absent" | "excused" | null;

const colors = {
  present: "#247A53",
  late: "#B86112",
  absent: "#B43A3A",
  excused: "#3568A8",
};

const studentsSeed = [
  { id: 1, name: "محمد علي", program: "تحفيظ · الجزء 27", status: "present" as Status },
  { id: 2, name: "عبدالرحمن خالد", program: "تحفيظ · الجزء 25", status: "late" as Status },
  { id: 3, name: "يوسف أحمد", program: "تحفيظ · الجزء 29", status: "present" as Status },
  { id: 4, name: "سلمان عمر", program: "تحفيظ · الجزء 26", status: "absent" as Status },
  { id: 5, name: "أنس محمود", program: "القاعدة النورانية · ص 14", status: "present" as Status },
  { id: 6, name: "زيد إبراهيم", program: "تحفيظ · الجزء 30", status: "excused" as Status },
];

function Icon({
  name,
  size = 22,
  strokeWidth = 1.8,
  className = "",
}: {
  name: string;
  size?: number;
  strokeWidth?: number;
  className?: string;
}) {
  const paths: Record<string, ReactNode> = {
    home: (
      <>
        <path d="M3 11.5 12 4l9 7.5" />
        <path d="M5.5 10v10h13V10M9 20v-6h6v6" />
      </>
    ),
    users: (
      <>
        <path d="M16 20v-1.8c0-2.3-2.1-4.2-4.7-4.2H7.7C5.1 14 3 15.9 3 18.2V20" />
        <circle cx="9.5" cy="7.5" r="3.5" />
        <path d="M17 11a3 3 0 0 0 0-6M19 14.5c1.3.7 2 1.9 2 3.5v2" />
      </>
    ),
    report: (
      <>
        <path d="M5 3h14v18H5z" />
        <path d="M9 8h6M9 12h6M9 16h3" />
      </>
    ),
    message: (
      <>
        <path d="M4 5h16v12H8l-4 3V5Z" />
        <path d="M8 9h8M8 13h5" />
      </>
    ),
    bell: (
      <>
        <path d="M18 9a6 6 0 0 0-12 0c0 7-3 7-3 7h18s-3 0-3-7" />
        <path d="M10 20h4" />
      </>
    ),
    chevron: <path d="m9 18 6-6-6-6" />,
    calendar: (
      <>
        <rect x="3" y="5" width="18" height="16" rx="2" />
        <path d="M16 3v4M8 3v4M3 10h18" />
      </>
    ),
    check: <path d="m5 12 4 4L19 6" />,
    book: (
      <>
        <path d="M4 5.5c4.2-.9 6.8.2 8 2v11c-1.2-1.8-3.8-2.9-8-2V5.5Z" />
        <path d="M20 5.5c-4.2-.9-6.8.2-8 2v11c1.2-1.8 3.8-2.9 8-2V5.5Z" />
      </>
    ),
    board: (
      <>
        <rect x="3" y="4" width="18" height="13" rx="2" />
        <path d="m8 21 4-4 4 4M8 9h8M8 12h5" />
      </>
    ),
    clock: (
      <>
        <circle cx="12" cy="12" r="9" />
        <path d="M12 7v5l3 2" />
      </>
    ),
    wifi: (
      <>
        <path d="M3 8.5a14 14 0 0 1 18 0M6.5 12a9 9 0 0 1 11 0M10 15.5a4 4 0 0 1 4 0" />
        <path d="m4 3 16 18" />
      </>
    ),
    arrow: (
      <>
        <path d="M20 12H5M11 18l-6-6 6-6" />
      </>
    ),
    close: <path d="m6 6 12 12M18 6 6 18" />,
    plus: <path d="M12 5v14M5 12h14" />,
    minus: <path d="M5 12h14" />,
    send: (
      <>
        <path d="m22 2-7 20-4-9-9-4Z" />
        <path d="M22 2 11 13" />
      </>
    ),
    edit: (
      <>
        <path d="m4 20 4.5-1 10-10-3.5-3.5-10 10L4 20Z" />
        <path d="m13.5 7 3.5 3.5" />
      </>
    ),
    trophy: (
      <>
        <path d="M8 4h8v5a4 4 0 0 1-8 0V4Z" />
        <path d="M8 6H4v2a4 4 0 0 0 4 4M16 6h4v2a4 4 0 0 1-4 4M12 13v4M8 21h8M9 17h6" />
      </>
    ),
  };
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={strokeWidth}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      aria-hidden="true"
    >
      {paths[name] ?? paths.home}
    </svg>
  );
}

function KindTag({ type = "hifz" }: { type?: "hifz" | "course" }) {
  return (
    <span className={`kind-tag ${type}`}>
      <Icon name={type === "hifz" ? "book" : "board"} size={15} />
      {type === "hifz" ? "حلقة تحفيظ" : "دورة"}
    </span>
  );
}

function AppHeader({ title, onBack }: { title: string; onBack?: () => void }) {
  return (
    <header className="app-header">
      <div className="header-row">
        <div className="brand-side">
          {onBack ? (
            <button className="icon-button header-back" onClick={onBack} aria-label="رجوع">
              <Icon name="chevron" />
            </button>
          ) : (
            <div className="brand-mark" aria-label="سفراء القرآن">
              <span>س</span>
            </div>
          )}
          <div>
            <span className="eyebrow">{onBack ? "أكاديمية سفراء القرآن" : "مرحباً بك"}</span>
            <h1>{title}</h1>
          </div>
        </div>
        {!onBack && (
          <button className="icon-button notification-button" aria-label="الإشعارات">
            <Icon name="bell" />
            <span className="notification-dot">3</span>
          </button>
        )}
      </div>
    </header>
  );
}

function BottomNav({ active, onChange }: { active: Tab; onChange: (tab: Tab) => void }) {
  const items: { id: Tab; label: string; icon: string; badge?: number }[] = [
    { id: "today", label: "يومي", icon: "home" },
    { id: "students", label: "طلابي", icon: "users" },
    { id: "reports", label: "التقارير", icon: "report" },
    { id: "messages", label: "الرسائل", icon: "message", badge: 2 },
  ];
  return (
    <nav className="bottom-nav" aria-label="التنقل الرئيسي">
      {items.map((item) => (
        <button
          key={item.id}
          className={active === item.id ? "active" : ""}
          onClick={() => onChange(item.id)}
        >
          <span className="nav-icon">
            <Icon name={item.icon} />
            {item.badge && <small>{item.badge}</small>}
          </span>
          {item.label}
        </button>
      ))}
    </nav>
  );
}

function TodayScreen({
  attended,
  setAttended,
  openCircle,
}: {
  attended: boolean;
  setAttended: (v: boolean) => void;
  openCircle: () => void;
}) {
  return (
    <>
      <AppHeader title="يومي" />
      <main className="screen-content today-screen">
        <section className="welcome-row">
          <div>
            <p className="greeting">السلام عليكم، أ. أحمد</p>
            <p className="muted">نتمنى لك يوماً تعليمياً مباركاً</p>
          </div>
          <button className="date-chip">
            <Icon name="calendar" size={18} />
            الأربعاء، 19 نوفمبر
            <Icon name="chevron" size={17} />
          </button>
        </section>

        {!attended ? (
          <section className="attendance-callout">
            <div className="callout-illustration">
              <span className="gold-ring">
                <Icon name="check" size={28} />
              </span>
              <span className="mini-dot one" />
              <span className="mini-dot two" />
            </div>
            <div className="callout-copy">
              <span className="section-kicker">بداية اليوم</span>
              <h2>أقرّ حضورك أولاً</h2>
              <p>بعد تسجيل حضورك ستظهر أسماء الطلاب، ويمكنك تحضيرهم ورصد أعمالهم.</p>
            </div>
            <button className="primary-button" onClick={() => setAttended(true)}>
              <Icon name="check" />
              أقرّ حضوري اليوم
            </button>
          </section>
        ) : (
          <div className="success-strip">
            <span className="success-icon">
              <Icon name="check" size={17} />
            </span>
            <div>
              <strong>تم تسجيل حضورك</strong>
              <small>اليوم الساعة 08:12</small>
            </div>
          </div>
        )}

        <section className={`circles-section ${!attended ? "disabled" : ""}`}>
          <div className="section-heading">
            <div>
              <span className="section-kicker">جدولك التعليمي</span>
              <h2>حلقات اليوم</h2>
            </div>
            <span className="count-badge">3 حلقات</span>
          </div>

          <button className="circle-card hifz" onClick={attended ? openCircle : undefined}>
            <div className="circle-card-main">
              <div className="card-title-row">
                <h3>حلقة الفرقان</h3>
                <KindTag />
              </div>
              <div className="meta-row">
                <span>
                  <Icon name="clock" size={17} /> من 16:00 إلى 18:00
                </span>
                <span>
                  <Icon name="users" size={17} /> 18 طالباً
                </span>
              </div>
              <div className="record-progress">
                <span>
                  <b>12</b> من 18 تم رصدهم
                </span>
                <span className="progress-track">
                  <i style={{ width: "67%" }} />
                </span>
              </div>
            </div>
            <span className="open-circle">
              <Icon name="chevron" />
            </span>
          </button>

          <button className="circle-card course">
            <div className="circle-card-main">
              <div className="card-title-row">
                <h3>دورة القاعدة النورانية</h3>
                <KindTag type="course" />
              </div>
              <div className="meta-row">
                <span>
                  <Icon name="clock" size={17} /> من 18:30 إلى 19:30
                </span>
                <span>
                  <Icon name="users" size={17} /> 11 طالباً
                </span>
              </div>
              <div className="record-progress">
                <span>لم يبدأ الرصد</span>
                <span className="progress-track">
                  <i style={{ width: "0%" }} />
                </span>
              </div>
            </div>
            <span className="open-circle">
              <Icon name="chevron" />
            </span>
          </button>

          <article className="circle-card cancelled">
            <div className="circle-card-main">
              <div className="card-title-row">
                <h3>حلقة الإتقان</h3>
                <KindTag />
              </div>
              <p className="cancel-reason">ملغاة اليوم: اختبارات المدرسة</p>
            </div>
          </article>
        </section>
      </main>
    </>
  );
}

function CircleScreen({
  onBack,
  openWork,
}: {
  onBack: () => void;
  openWork: (name: string) => void;
}) {
  const [students, setStudents] = useState(studentsSeed);
  const [saved, setSaved] = useState(false);
  const setStatus = (id: number, status: Status) =>
    setStudents((all) => all.map((s) => (s.id === id ? { ...s, status } : s)));
  const counts = useMemo(
    () => ({
      present: students.filter((s) => s.status === "present").length,
      late: students.filter((s) => s.status === "late").length,
      absent: students.filter((s) => s.status === "absent").length,
      excused: students.filter((s) => s.status === "excused").length,
    }),
    [students],
  );
  const labels: { id: Exclude<Status, null>; name: string }[] = [
    { id: "present", name: "حاضر" },
    { id: "late", name: "متأخر" },
    { id: "absent", name: "غائب" },
    { id: "excused", name: "معذور" },
  ];
  return (
    <>
      <AppHeader title="الحلقة اليوم" onBack={onBack} />
      <main className="screen-content circle-screen">
        <section className="circle-summary">
          <div className="circle-summary-top">
            <div>
              <span className="section-kicker">الأربعاء، 19 نوفمبر</span>
              <h2>حلقة الفرقان</h2>
            </div>
            <KindTag />
          </div>
          <div className="status-stats">
            {labels.map((s) => (
              <span key={s.id}>
                <i style={{ background: colors[s.id] }} /> {s.name} <b>{counts[s.id]}</b>
              </span>
            ))}
          </div>
        </section>
        <div className="list-tools">
          <div>
            <h2>تحضير الطلاب</h2>
            <p>{students.length} طلاب في الحلقة</p>
          </div>
          <button
            className="outline-button"
            onClick={() => setStudents((all) => all.map((s) => ({ ...s, status: "present" })))}
          >
            <Icon name="check" size={18} /> تحضير الكل
          </button>
        </div>
        <section className="student-list">
          {students.map((student, idx) => (
            <article className={`student-row ${idx % 2 ? "alt" : ""}`} key={student.id}>
              <div className="student-identity">
                <span className="avatar">
                  {student.name
                    .split(" ")
                    .map((x) => x[0])
                    .slice(0, 2)
                    .join("")}
                </span>
                <div>
                  <h3>{student.name}</h3>
                  <p>{student.program}</p>
                </div>
              </div>
              <div className="student-actions">
                <div className="status-control">
                  {labels.map((status) => (
                    <button
                      key={status.id}
                      onClick={() => setStatus(student.id, status.id)}
                      style={
                        student.status === status.id
                          ? {
                              background: colors[status.id],
                              borderColor: colors[status.id],
                              color: "#fff",
                            }
                          : {}
                      }
                    >
                      {status.name}
                    </button>
                  ))}
                </div>
                {(student.status === "present" || student.status === "late") && (
                  <button className="record-button" onClick={() => openWork(student.name)}>
                    رصد الأداء <Icon name="chevron" size={16} />
                  </button>
                )}
              </div>
            </article>
          ))}
        </section>
      </main>
      <div className="sticky-action">
        <button
          className="primary-button"
          onClick={() => {
            setSaved(true);
            setTimeout(() => setSaved(false), 2500);
          }}
        >
          <Icon name="check" /> حفظ حضور الطلاب
        </button>
      </div>
      {saved && (
        <div className="toast">
          <Icon name="check" size={19} /> حُفظ حضور {students.length} طلاب بنجاح
        </div>
      )}
    </>
  );
}

function WorkScreen({ student, onBack }: { student: string; onBack: () => void }) {
  const [kind, setKind] = useState("حفظ جديد");
  const [pages, setPages] = useState(1);
  const [saved, setSaved] = useState(false);
  return (
    <>
      <AppHeader title="رصد الطالب" onBack={onBack} />
      <main className="screen-content work-screen">
        <section className="student-progress-card">
          <div className="progress-avatar">
            {student
              .split(" ")
              .map((x) => x[0])
              .slice(0, 2)
              .join("")}
          </div>
          <div className="progress-copy">
            <span className="section-kicker">طالب التحفيظ</span>
            <h2>{student}</h2>
            <p>الجزء 27 · 14 من 20 صفحة</p>
          </div>
          <b>70%</b>
          <div className="gold-progress">
            <i />
          </div>
        </section>
        <section className="form-section">
          <label className="field-label">نوع العمل</label>
          <div className="work-types">
            {["حفظ جديد", "مراجعة", "واجب", "تثبيت", "قراءة"].map((k) => (
              <button className={kind === k ? "active" : ""} onClick={() => setKind(k)} key={k}>
                {k}
              </button>
            ))}
          </div>
        </section>
        <section className="form-section">
          <div className="label-row">
            <label className="field-label">الموضع القرآني</label>
            <span>يبدأ من بعد آخر حفظ</span>
          </div>
          <div className="position-grid">
            <button>
              <small>من</small>
              <strong>سورة النبأ · آية 1</strong>
              <Icon name="chevron" size={18} />
            </button>
            <button>
              <small>إلى</small>
              <strong>سورة النبأ · آية 16</strong>
              <Icon name="chevron" size={18} />
            </button>
          </div>
        </section>
        <section className="form-section">
          <label className="field-label">مقدار الصفحات</label>
          <div className="pages-card">
            <div className="stepper">
              <button onClick={() => setPages(Math.max(0.25, pages - 0.25))}>
                <Icon name="minus" />
              </button>
              <div>
                <strong>{pages}</strong>
                <span>{pages === 1 ? "صفحة" : "صفحة"}</span>
              </div>
              <button onClick={() => setPages(pages + 0.25)}>
                <Icon name="plus" />
              </button>
            </div>
            <div className="quick-values">
              {[0.25, 0.5, 0.75, 1, 1.5, 2].map((n) => (
                <button className={pages === n ? "active" : ""} onClick={() => setPages(n)} key={n}>
                  {n}
                </button>
              ))}
            </div>
            <div className="suggestion">
              <Icon name="book" size={17} /> المقترح من الآيات: <b>1 صفحة</b>
              <button onClick={() => setPages(1)}>استخدام المقترح</button>
            </div>
          </div>
        </section>
        <section className="assignment-card">
          <div className="assignment-icon">
            <Icon name="report" />
          </div>
          <div>
            <strong>واجب مفتوح</strong>
            <p>من 17 نوفمبر · 1 صفحة</p>
          </div>
          <label className="switch">
            <input type="checkbox" defaultChecked />
            <span />
          </label>
        </section>
        <section className="form-section">
          <label className="field-label" htmlFor="note">
            ملاحظة <span>(اختياري)</span>
          </label>
          <textarea id="note" placeholder="اكتب ملاحظة قصيرة عن أداء الطالب..." />
        </section>
        <section className="recent-work">
          <div className="section-heading">
            <div>
              <span className="section-kicker">سجل اليوم</span>
              <h2>الأعمال المرصودة</h2>
            </div>
            <span className="count-badge">عمل واحد</span>
          </div>
          <article>
            <span className="work-dot">
              <Icon name="check" size={16} />
            </span>
            <div>
              <b>مراجعة · 2 صفحة</b>
              <small>سورة المرسلات 1–30 · 04:25 م</small>
            </div>
            <button>
              <Icon name="edit" size={18} />
            </button>
          </article>
        </section>
      </main>
      <div className="work-actions">
        <button className="secondary-button" onClick={() => setSaved(true)}>
          حفظ فقط
        </button>
        <button className="primary-button" onClick={() => setSaved(true)}>
          <Icon name="check" /> حفظ والانتقال للتالي
        </button>
      </div>
      {saved && (
        <div className="toast">
          <Icon name="check" size={19} /> تم حفظ رصد {student}
        </div>
      )}
    </>
  );
}

function PlaceholderScreen({ tab }: { tab: Tab }) {
  if (tab === "messages") {
    const chats = [
      ["خالد العتيبي", "جزاكم الله خيراً، تم تحديث الموعد", "10:42", "2"],
      ["إدارة مركز النور", "نذكّركم باجتماع المعلمين غداً", "أمس", ""],
      ["عبدالله محمد", "السلام عليكم أستاذ أحمد", "الأحد", ""],
    ];
    return (
      <>
        <AppHeader title="الرسائل" />
        <main className="screen-content messages-screen">
          <div className="screen-intro">
            <div>
              <span className="section-kicker">تواصل الأكاديمية</span>
              <h2>المحادثات</h2>
            </div>
            <button className="compose-button">
              <Icon name="edit" size={19} /> رسالة جديدة
            </button>
          </div>
          {chats.map((c) => (
            <article className="chat-row" key={c[0]}>
              <span className="chat-avatar">
                {c[0]
                  .split(" ")
                  .map((x) => x[0])
                  .slice(0, 2)
                  .join("")}
              </span>
              <div>
                <h3>{c[0]}</h3>
                <p>{c[1]}</p>
              </div>
              <aside>
                <time>{c[2]}</time>
                {c[3] && <b>{c[3]}</b>}
              </aside>
            </article>
          ))}
        </main>
      </>
    );
  }
  if (tab === "reports") {
    return (
      <>
        <AppHeader title="التقارير" />
        <main className="screen-content reports-screen">
          <div className="screen-intro">
            <div>
              <span className="section-kicker">نوفمبر 2026</span>
              <h2>تقارير هذا الشهر</h2>
            </div>
            <button className="date-chip">
              <Icon name="calendar" size={18} /> تغيير الشهر
            </button>
          </div>
          <article className="report-card">
            <div className="report-icon">
              <Icon name="report" />
            </div>
            <div>
              <span>مسودة</span>
              <h3>التقرير الشهري · حلقة الفرقان</h3>
              <p>12 لقاء · 18 طالباً</p>
            </div>
            <Icon name="chevron" />
          </article>
          <article className="report-card">
            <div className="report-icon exam">
              <Icon name="trophy" />
            </div>
            <div>
              <span className="navy-chip">بانتظار الرصد</span>
              <h3>اختبار الجزء 30</h3>
              <p>الخميس، 20 نوفمبر · 8 طلاب</p>
            </div>
            <Icon name="chevron" />
          </article>
        </main>
      </>
    );
  }
  return (
    <>
      <AppHeader title="طلابي" />
      <main className="screen-content students-screen">
        <div className="screen-intro">
          <div>
            <span className="section-kicker">جميع الحلقات</span>
            <h2>تقدم الطلاب</h2>
          </div>
          <span className="count-badge">29 طالباً</span>
        </div>
        {studentsSeed.slice(0, 5).map((s, i) => (
          <article className="student-card" key={s.id}>
            <span className="avatar">
              {s.name
                .split(" ")
                .map((x) => x[0])
                .slice(0, 2)
                .join("")}
            </span>
            <div>
              <h3>{s.name}</h3>
              <p>{s.program}</p>
              <span className="mini-progress">
                <i style={{ width: `${82 - i * 9}%` }} />
              </span>
            </div>
            <Icon name="chevron" />
          </article>
        ))}
      </main>
    </>
  );
}

export default function App() {
  const [tab, setTab] = useState<Tab>("today");
  const [view, setView] = useState<View>("home");
  const [attended, setAttended] = useState(false);
  const [student, setStudent] = useState("محمد علي");
  const goTab = (next: Tab) => {
    setTab(next);
    setView("home");
  };

  return (
    <div className="app-shell" dir="rtl">
      <div className="phone-frame">
        {tab === "today" && view === "home" && (
          <TodayScreen
            attended={attended}
            setAttended={setAttended}
            openCircle={() => setView("circle")}
          />
        )}
        {tab === "today" && view === "circle" && (
          <CircleScreen
            onBack={() => setView("home")}
            openWork={(name) => {
              setStudent(name);
              setView("work");
            }}
          />
        )}
        {tab === "today" && view === "work" && (
          <WorkScreen student={student} onBack={() => setView("circle")} />
        )}
        {tab !== "today" && <PlaceholderScreen tab={tab} />}
        {view === "home" && <BottomNav active={tab} onChange={goTab} />}
      </div>
    </div>
  );
}
