import { useMemo, useState } from 'react'

type IconName =
  | 'home'
  | 'calendar'
  | 'users'
  | 'menu'
  | 'bell'
  | 'search'
  | 'book'
  | 'check'
  | 'clock'
  | 'chart'
  | 'arrow'
  | 'plus'
  | 'chevron'
  | 'message'
  | 'pen'
  | 'shield'
  | 'close'

function Icon({ name, size = 22 }: { name: IconName; size?: number }) {
  const paths: Record<IconName, React.ReactNode> = {
    home: <><path d="m3 11 9-8 9 8"/><path d="M5 10v10h14V10M9 20v-6h6v6"/></>,
    calendar: <><rect x="3" y="5" width="18" height="16" rx="3"/><path d="M8 3v4m8-4v4M3 10h18"/><path d="m9 15 2 2 4-4"/></>,
    users: <><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/></>,
    menu: <><path d="M4 6h16M4 12h16M4 18h16"/></>,
    bell: <><path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9"/><path d="M10 21h4"/></>,
    search: <><circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/></>,
    book: <><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2Z"/><path d="M8 7h8M8 11h6"/></>,
    check: <path d="m5 12 4 4L19 6"/>,
    clock: <><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></>,
    chart: <><path d="M4 20V10m6 10V4m6 16v-7m5 7H2"/></>,
    arrow: <><path d="M19 12H5m6-6-6 6 6 6"/></>,
    plus: <path d="M12 5v14M5 12h14"/>,
    chevron: <path d="m9 18 6-6-6-6"/>,
    message: <><path d="M21 15a4 4 0 0 1-4 4H8l-5 3V7a4 4 0 0 1 4-4h10a4 4 0 0 1 4 4Z"/><path d="M8 9h8M8 13h5"/></>,
    pen: <><path d="m15 5 4 4L8 20l-5 1 1-5Z"/><path d="m13 7 4 4"/></>,
    shield: <><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10Z"/><path d="m9 12 2 2 4-4"/></>,
    close: <path d="m6 6 12 12M18 6 6 18"/>,
  }
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      {paths[name]}
    </svg>
  )
}

const students = [
  { name: 'آلاء الطناني', level: 'الجزء الأول', progress: 78, initial: 'أ' },
  { name: 'آمال حمدي محارب', level: 'الجزء الأول', progress: 61, initial: 'آ' },
  { name: 'آية أحمد محمود', level: 'الجزء الثاني', progress: 84, initial: 'أ' },
  { name: 'أميمة الله أحمد', level: 'الجزء الأول', progress: 46, initial: 'أ' },
  { name: 'إيمان صلاح عودة', level: 'الجزء الثاني', progress: 72, initial: 'إ' },
]

function Header({ title, onQuick }: { title: string; onQuick: () => void }) {
  return (
    <header className="topbar">
      <div className="brand-mark"><Icon name="book" size={21} /></div>
      <div className="brand-copy">
        <span>سفراء القرآن</span>
        <small>{title}</small>
      </div>
      <button className="round-button" aria-label="الإشعارات"><Icon name="bell" size={20}/><i /></button>
      <button className="avatar" onClick={onQuick} aria-label="الإجراءات السريعة">إ</button>
    </header>
  )
}

function Home({ onNavigate }: { onNavigate: (page: string) => void }) {
  return (
    <main className="page home-page">
      <section className="welcome-card">
        <div className="welcome-top">
          <span className="date-chip"><Icon name="calendar" size={15}/> الاثنين، 23 نوفمبر</span>
          <span className="sun">✦</span>
        </div>
        <p>السلام عليكم ورحمة الله وبركاته</p>
        <h1>أهلًا بك، أستاذ إسلام</h1>
        <span className="sub">نسأل الله لك يومًا مباركًا مع طلابك</span>
        <div className="session-row">
          <div><Icon name="clock" size={19}/><span>موعد الحلقة<small>اليوم، 9:00 صباحًا</small></span></div>
          <button onClick={() => onNavigate('students')}><Icon name="check" size={18}/> تسجيل الطلاب</button>
        </div>
      </section>

      <button className="next-card" onClick={() => onNavigate('students')}>
        <span className="next-icon"><Icon name="book" /></span>
        <span><small>خطوتك التالية</small><strong>ابدأ حلقة اليوم</strong></span>
        <Icon name="chevron" size={19}/>
      </button>

      <section>
        <div className="section-heading">
          <div><span>نظرة سريعة</span><h2>أداء الحلقة</h2></div>
          <button>هذا الشهر</button>
        </div>
        <div className="stats-grid">
          <article className="stat-card">
            <span className="stat-icon blue"><Icon name="users" size={20}/></span>
            <strong>22</strong><p>الطلاب المسجلون</p><small>3 نشطون هذا الشهر</small>
          </article>
          <article className="stat-card">
            <span className="stat-icon green"><Icon name="chart" size={20}/></span>
            <strong>80%</strong><p>نسبة الحضور</p><small>أعلى من الشهر الماضي</small>
          </article>
        </div>
      </section>

      <section className="progress-card">
        <div className="card-title">
          <span className="stat-icon gold"><Icon name="book" size={20}/></span>
          <div><small>إنجاز هذا الشهر</small><h3>مسار الحفظ والمراجعة</h3></div>
          <b>68%</b>
        </div>
        <div className="progress-track"><i style={{ width: '68%' }} /></div>
        <div className="progress-info">
          <div><span>الحفظ الجديد</span><strong>10 صفحات وثلاثة أرباع</strong></div>
          <div><span>المراجعة</span><strong>ثلاثة أرباع صفحة</strong></div>
        </div>
      </section>

      <section className="students-preview">
        <div className="section-heading">
          <div><span>بحاجة إلى انتباهك</span><h2>متابعة الطلاب</h2></div>
          <button onClick={() => onNavigate('students')}>عرض الكل</button>
        </div>
        <button className="student-alert">
          <span className="student-avatar">آ</span>
          <span><strong>آية أحمد محمود جندية</strong><small>خطة تحتاج إلى مراجعة</small></span>
          <span className="review-label">مراجعة الآن</span>
        </button>
      </section>
      <p className="verse">﴿ وَرَتِّلِ الْقُرْآنَ تَرْتِيلًا ﴾</p>
    </main>
  )
}

function Messages() {
  const [tab, setTab] = useState('الواردة')
  return (
    <main className="page">
      <div className="page-title"><span>التواصل</span><h1>المراسلات</h1><p>تابع رسائل المركز والتعاميم المهمة</p></div>
      <div className="message-tabs">
        {['الواردة', 'المرسلة'].map((item) => <button className={tab === item ? 'active' : ''} onClick={() => setTab(item)} key={item}>{item}</button>)}
      </div>
      {tab === 'الواردة' ? (
        <div className="inbox-list">
          <article className="mail-card unread"><span className="mail-icon"><Icon name="message" size={20}/></span><div><strong>تحديث موعد الحلقة الأسبوعية</strong><p>تم تعديل موعد حلقة يوم الخميس إلى الساعة التاسعة صباحًا.</p><small>إدارة مركز أم الدرداء · منذ ساعتين</small></div><i /></article>
          <article className="mail-card"><span className="mail-icon"><Icon name="book" size={20}/></span><div><strong>تعميم خطة الحفظ لشهر ديسمبر</strong><p>يرجى الاطلاع على الخطة الجديدة وتحديث أهداف الطلاب.</p><small>الإدارة الأكاديمية · أمس</small></div></article>
          <article className="mail-card"><span className="mail-icon"><Icon name="calendar" size={20}/></span><div><strong>تذكير بالاجتماع الشهري</strong><p>الاجتماع القادم يوم السبت بعد صلاة العصر.</p><small>إدارة المركز · 20 نوفمبر</small></div></article>
        </div>
      ) : <div className="empty-state"><Icon name="message" size={30}/><strong>لا توجد رسائل مرسلة</strong><span>ستظهر رسائلك هنا بعد إرسالها</span></div>}
      <button className="floating-compose" onClick={() => alert('سيتم فتح نموذج رسالة جديدة')}><Icon name="pen" size={19}/> رسالة جديدة</button>
    </main>
  )
}

function Students({ onRecord }: { onRecord: (name: string) => void }) {
  const [query, setQuery] = useState('')
  const filtered = useMemo(() => students.filter((student) => student.name.includes(query)), [query])
  const shareProgress = (student: typeof students[number]) => {
    const text = `السلام عليكم، نشارككم تقدم الطالب ${student.name}: أتم ${student.progress}% من خطة الشهر، وهو الآن في ${student.level}. بارك الله في جهوده.`
    window.open(`https://wa.me/?text=${encodeURIComponent(text)}`, '_blank', 'noopener,noreferrer')
  }
  return (
    <main className="page">
      <div className="page-title students-title">
        <span>حلقة إسلام عمر</span><h1>طلابي</h1><p>تابع تقدم طلابك وخططهم اليومية</p>
      </div>
      <label className="search-box"><Icon name="search" size={19}/><input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="ابحث عن طالب بالاسم..." /></label>
      <div className="filter-row"><button className="active">الكل 22</button><button>يحتاج مراجعة 3</button><button>نشطون</button></div>
      <div className="student-list directory">
        {filtered.map((student) => (
          <article className="directory-item" key={student.name}>
            <div className="student-line">
              <span className="student-avatar">{student.initial}</span>
              <span><strong>{student.name}</strong><small>{student.level} · نشط</small></span>
              <Icon name="chevron" size={18}/>
            </div>
            <div className="student-progress"><span>تقدم خطة الشهر</span><strong>{student.progress}%</strong></div>
            <div className="progress-track thin"><i style={{ width: `${student.progress}%` }} /></div>
            <div className="student-actions">
              <button className="record-button" onClick={() => onRecord(student.name)}><Icon name="book" size={16}/> تسجيل الحفظ</button>
              <button className="whatsapp-button" onClick={() => shareProgress(student)}><Icon name="message" size={16}/> إرسال لولي الأمر</button>
            </div>
          </article>
        ))}
      </div>
      <button className="floating-add"><Icon name="plus" size={22}/> إضافة طالب</button>
    </main>
  )
}

function Memorization({ studentName, onBack }: { studentName: string; onBack: () => void }) {
  const [attendance, setAttendance] = useState('حاضر')
  const [amount, setAmount] = useState('نصف صفحة')
  const [saved, setSaved] = useState(false)
  return (
    <main className="page form-page">
      <button className="back-button" onClick={onBack}><Icon name="arrow" size={18}/> العودة للطلاب</button>
      <section className="student-record-head">
        <span className="student-avatar">{studentName[0]}</span>
        <div><h1>{studentName}</h1><p>الجزء الأول · تقدم الخطة <b>66%</b></p></div>
      </section>
      <div className="record-tabs"><button className="active">تسجيل اليوم</button><button>السجل السابق (3)</button></div>
      <section className="last-record"><strong>آخر ما سُجّل للطالب</strong><span>الحفظ: الفاتحة 1-7 · نصف صفحة وربع</span><em>الحفظ التالي يبدأ من: البقرة 1</em></section>

      <div className="field-label">حضور اليوم</div>
      <div className="attendance-options">
        {['حاضر','متأخر','غائب','معذور'].map((item) => <button key={item} className={attendance === item ? `active ${item}` : ''} onClick={() => setAttendance(item)}><i />{item}</button>)}
      </div>

      <RecordSection title="الحفظ الجديد" icon="book" defaultSurah="2. البقرة (286)" amount={amount} onAmount={setAmount}/>
      <RecordSection title="المراجعة" icon="chart" defaultSurah="اختر السورة" amount={amount} onAmount={setAmount} optional/>

      <label className="note-field"><span>ملاحظة المعلم <small>(اختيارية)</small></span><textarea placeholder="تنبيه على التجويد أو الوقف..." /></label>
      {saved && <div className="success-note"><Icon name="check" size={17}/> تم حفظ سجل {studentName} بنجاح</div>}
      <div className="save-actions">
        <button className="secondary" onClick={() => setSaved(true)}>حفظ فقط</button>
        <button className="primary" onClick={() => setSaved(true)}><Icon name="check" size={18}/> حفظ والانتقال للطالب التالي</button>
      </div>
    </main>
  )
}

function RecordSection({ title, icon, defaultSurah, amount, onAmount, optional = false }: { title: string; icon: IconName; defaultSurah: string; amount: string; onAmount: (amount: string) => void; optional?: boolean }) {
  const amounts = ['ربع صفحة','نصف صفحة','صفحة','صفحة ونصف','صفحتان','3 صفحات']
  return <section className="record-section">
    <div className="record-section-title"><Icon name={icon} size={18}/><strong>{title}</strong>{optional && <small>(السورة والآيات اختيارية)</small>}</div>
    <label><span>السورة</span><select defaultValue={defaultSurah}><option>{defaultSurah}</option><option>1. الفاتحة (7)</option><option>2. البقرة (286)</option><option>3. آل عمران (200)</option></select></label>
    <div className="verse-fields"><label><span>من الآية</span><input inputMode="numeric" defaultValue={optional ? '' : '1'}/></label><label><span>إلى الآية</span><input inputMode="numeric"/></label></div>
    <p>يمتد إلى سورة أخرى</p>
    <label><span>عدد الصفحات <small>(مثل 0.5 أو 1)</small></span><input inputMode="decimal"/></label>
    <div className="amount-grid">{amounts.map((item) => <button key={item} className={amount === item ? 'active' : ''} onClick={() => onAmount(item)}>{item}</button>)}</div>
  </section>
}

function Signature({ onBack }: { onBack: () => void }) {
  const [signature, setSignature] = useState(false)
  const [twoFactor, setTwoFactor] = useState(false)
  return <main className="page form-page">
    <button className="back-button" onClick={onBack}><Icon name="arrow" size={18}/> العودة</button>
    <div className="page-title"><span>أمان الحساب</span><h1>التوقيع والتحقق</h1><p>احمِ حسابك واعتمد مستنداتك بتوقيعك الشخصي</p></div>
    <section className="security-card"><span className="stat-icon blue"><Icon name="shield" size={21}/></span><div><strong>التحقق بخطوتين</strong><p>أضف طبقة حماية إضافية إلى حسابك عند تسجيل الدخول.</p></div><button className={twoFactor ? 'enabled' : ''} onClick={() => setTwoFactor(!twoFactor)}>{twoFactor ? 'مفعّل' : 'تفعيل'}</button></section>
    <section className="signature-card">
      <div className="signature-heading"><span className="stat-icon gold"><Icon name="pen" size={21}/></span><div><strong>توقيعي</strong><p>يظهر في الكتب والمحاضر التي تعتمدها أنت فقط.</p></div></div>
      <div className={`signature-pad ${signature ? 'signed' : ''}`}>{signature ? <span>إسلام عمر</span> : <><Icon name="pen" size={26}/><small>ارسم توقيعك داخل المساحة</small></>}</div>
      <div className="signature-controls"><button className="secondary" onClick={() => setSignature(false)}>مسح الرسم</button><button className="primary" onClick={() => setSignature(true)}>رسم توقيع تجريبي</button></div>
      <label className="password-field"><span>كلمة المرور لتأكيد الحفظ</span><input type="password" placeholder="••••••••"/></label>
      <button className="primary wide" onClick={() => alert('تم حفظ التوقيع بأمان')}><Icon name="check" size={18}/> حفظ التوقيع</button>
    </section>
  </main>
}

function More({ onNavigate }: { onNavigate: (page: string) => void }) {
  const links: [IconName, string, string][] = [
    ['chart', 'التقارير', 'تقارير الحفظ والحضور'],
    ['book', 'الأرشيف', 'التعاميم والكتب'],
    ['calendar', 'الطلبات', 'الطلبات الإدارية'],
    ['shield', 'أمان الحساب والتوقيع', 'التحقق بخطوتين وإدارة توقيعك'],
  ]
  return <main className="page"><div className="page-title"><span>إدارة حسابك</span><h1>المزيد</h1><p>كل أدواتك في مكان واحد</p></div><div className="more-list">{links.map(([icon,title,desc])=><button key={title} onClick={() => title.includes('أمان') && onNavigate('signature')}><span className="stat-icon gold"><Icon name={icon} size={21}/></span><span><strong>{title}</strong><small>{desc}</small></span><Icon name="chevron" size={19}/></button>)}</div><div className="profile-card"><div className="avatar large">إ</div><div><strong>إسلام جهاد عيسى عمر</strong><small>معلم · مركز أم الدرداء</small></div></div><button className="logout">تسجيل الخروج</button></main>
}

function BottomNav({ page, onChange }: { page: string; onChange: (page: string) => void }) {
  const items: [string, IconName, string][] = [['home','home','الرئيسية'],['messages','message','المراسلات'],['students','users','الطلاب'],['more','menu','المزيد']]
  return <nav className="bottom-nav">{items.map(([key,icon,label])=><button key={key} className={page===key?'active':''} onClick={()=>onChange(key)}><Icon name={icon} size={22}/><span>{label}</span></button>)}</nav>
}

export default function App() {
  const [page, setPage] = useState('home')
  const [quick, setQuick] = useState(false)
  const [selectedStudent, setSelectedStudent] = useState(students[0].name)
  const title = page === 'home' ? 'مركز أم الدرداء' : page === 'messages' ? 'المراسلات' : page === 'students' || page === 'memorization' ? 'الطلاب' : 'حسابي'
  const detailPage = page === 'memorization' || page === 'signature'
  const openRecord = (name: string) => { setSelectedStudent(name); setPage('memorization') }
  return (
    <div className="app-shell" dir="rtl">
      <div className="mobile-app">
        <Header title={title} onQuick={() => setQuick(true)} />
        {page === 'home' && <Home onNavigate={setPage}/>}
        {page === 'messages' && <Messages/>}
        {page === 'students' && <Students onRecord={openRecord}/>}
        {page === 'memorization' && <Memorization studentName={selectedStudent} onBack={() => setPage('students')}/>}
        {page === 'signature' && <Signature onBack={() => setPage('more')}/>}
        {page === 'more' && <More onNavigate={setPage}/>}
        {!detailPage && <BottomNav page={page} onChange={setPage}/>}
        {quick && <div className="sheet-backdrop" onClick={()=>setQuick(false)}><div className="quick-sheet" onClick={(e)=>e.stopPropagation()}><div className="sheet-handle"/><button className="close-sheet" onClick={()=>setQuick(false)}><Icon name="close" size={20}/></button><span>إجراء سريع</span><h2>ماذا تريد أن تنجز؟</h2><div className="quick-grid"><button onClick={()=>{openRecord(students[0].name);setQuick(false)}}><Icon name="book"/><span>تسجيل حفظ طالب</span></button><button onClick={()=>{setPage('students');setQuick(false)}}><Icon name="users"/><span>إضافة طالب</span></button><button onClick={()=>{setPage('messages');setQuick(false)}}><Icon name="message"/><span>إرسال رسالة</span></button><button><Icon name="chart"/><span>عرض تقرير</span></button></div></div></div>}
      </div>
    </div>
  )
}
