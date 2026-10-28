import { useState, type ReactNode } from 'react'

type IconName =
  | 'home' | 'building' | 'book' | 'users' | 'teacher' | 'calendar' | 'test'
  | 'upload' | 'bell' | 'search' | 'plus' | 'arrow' | 'check' | 'clock'
  | 'alert' | 'menu' | 'close' | 'logout' | 'eye' | 'edit' | 'chevron'
  | 'phone' | 'lock' | 'user' | 'spark'

const paths: Record<IconName, ReactNode> = {
  home: <><path d="M3 11 12 3l9 8"/><path d="M5 10v10h14V10M9 20v-6h6v6"/></>,
  building: <><path d="M4 21V6l8-3 8 3v15"/><path d="M9 21v-4h6v4M8 9h.01M12 9h.01M16 9h.01M8 13h.01M12 13h.01M16 13h.01"/></>,
  book: <><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20V4H6.5A2.5 2.5 0 0 0 4 6.5z"/><path d="M4 6.5v13A2.5 2.5 0 0 0 6.5 22H20"/></>,
  users: <><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/></>,
  teacher: <><circle cx="9" cy="7" r="4"/><path d="M3 21v-2a6 6 0 0 1 12 0v2M16 11l2 2 4-4"/></>,
  calendar: <><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M16 3v4M8 3v4M3 10h18M8 14h.01M12 14h.01M16 14h.01M8 18h.01M12 18h.01"/></>,
  test: <><path d="M9 5h10v16H5V9z"/><path d="M9 5v4H5M9 13h6M9 17h6"/></>,
  upload: <><path d="M12 16V4M7 9l5-5 5 5"/><path d="M20 16v4H4v-4"/></>,
  bell: <><path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4"/></>,
  search: <><circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/></>,
  plus: <path d="M12 5v14M5 12h14"/>,
  arrow: <path d="m9 18 6-6-6-6"/>,
  check: <path d="m5 12 4 4L19 6"/>,
  clock: <><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></>,
  alert: <><path d="M12 3 2.5 20h19z"/><path d="M12 9v4M12 17h.01"/></>,
  menu: <path d="M4 6h16M4 12h16M4 18h16"/>,
  close: <path d="m6 6 12 12M18 6 6 18"/>,
  logout: <><path d="M10 17l5-5-5-5M15 12H3"/><path d="M14 3h7v18h-7"/></>,
  eye: <><path d="M2 12s3.5-6 10-6 10 6 10 6-3.5 6-10 6S2 12 2 12"/><circle cx="12" cy="12" r="2.5"/></>,
  edit: <><path d="m4 20 4.5-1 10-10-3.5-3.5-10 10z"/><path d="m13.5 7 3.5 3.5"/></>,
  chevron: <path d="m9 18 6-6-6-6"/>,
  phone: <><path d="M6 2h12v20H6z"/><path d="M10 18h4"/></>,
  lock: <><rect x="4" y="10" width="16" height="11" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3"/></>,
  user: <><circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0 1 16 0"/></>,
  spark: <path d="m12 3 1.7 5.3L19 10l-5.3 1.7L12 17l-1.7-5.3L5 10l5.3-1.7z"/>,
}

function Icon({ name, size = 20 }: { name: IconName; size?: number }) {
  return <svg className="icon" width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">{paths[name]}</svg>
}

function Button({ children, variant = 'primary', icon, onClick, className = '' }: { children: ReactNode; variant?: 'primary'|'gold'|'secondary'|'danger'|'ghost'; icon?: IconName; onClick?: () => void; className?: string }) {
  return <button className={`btn btn-${variant} ${className}`} onClick={onClick}>{icon && <Icon name={icon} size={18}/>}<span>{children}</span></button>
}

function Badge({ children, tone = 'navy' }: { children: ReactNode; tone?: 'navy'|'green'|'amber'|'red'|'gray'|'gold' }) {
  return <span className={`badge badge-${tone}`}><span className="badge-dot"/>{children}</span>
}

function Progress({ value, label }: { value: number; label?: string }) {
  return <div className="progress-wrap">{label && <div className="progress-label"><span>{label}</span><b>{value}%</b></div>}<div className="progress"><span style={{ width: `${value}%` }}/></div></div>
}

function Logo({ compact = false }: { compact?: boolean }) {
  return <div className={`brand ${compact ? 'brand-compact' : ''}`}>
    <div className="logo-mark"><span>۞</span></div>
    {!compact && <div><strong>أكاديمية سفراء القرآن</strong><small>لتحفيظ القرآن الكريم وعلومه</small></div>}
  </div>
}

const menu = [
  { id: 'dashboard', label: 'الرئيسية', icon: 'home' as IconName },
  { group: 'الأكاديمية' },
  { id: 'centers', label: 'المراكز والحلقات', icon: 'building' as IconName },
  { id: 'students', label: 'الطلاب', icon: 'users' as IconName },
  { id: 'staff', label: 'الطاقم والحضور', icon: 'teacher' as IconName },
  { group: 'التعليم' },
  { id: 'daily', label: 'سجل الحفظ اليومي', icon: 'calendar' as IconName },
  { id: 'exams', label: 'الاختبارات والتقييم', icon: 'test' as IconName },
  { id: 'import', label: 'استيراد Excel', icon: 'upload' as IconName },
]

function Sidebar({ page, setPage, open, close, logout }: { page: string; setPage: (p:string)=>void; open:boolean; close:()=>void; logout:()=>void }) {
  return <>
    {open && <button className="drawer-backdrop" aria-label="إغلاق القائمة" onClick={close}/>}
    <aside className={`sidebar ${open ? 'open' : ''}`}>
      <div className="side-top"><Logo/><button className="mobile-close" onClick={close} aria-label="إغلاق"><Icon name="close"/></button></div>
      <nav>
        {menu.map((item, i) => item.group
          ? <div className="nav-group" key={i}>{item.group}</div>
          : <button key={item.id} className={`nav-item ${page === item.id ? 'active' : ''}`} onClick={() => { setPage(item.id!); close() }}><Icon name={item.icon!}/><span>{item.label}</span></button>
        )}
      </nav>
      <div className="side-user">
        <div className="avatar">م س</div>
        <div><b>محمود سعيد</b><small>مدير الأكاديمية</small></div>
        <button onClick={logout} title="تسجيل الخروج"><Icon name="logout" size={19}/></button>
      </div>
    </aside>
  </>
}

function Header({ title, openMenu }: { title: string; openMenu:()=>void }) {
  return <header className="topbar">
    <div className="mobile-brand"><button className="icon-btn" onClick={openMenu} aria-label="فتح القائمة"><Icon name="menu"/></button><Logo compact/></div>
    <div className="breadcrumbs"><span>أكاديمية سفراء القرآن</span><Icon name="chevron" size={14}/><b>{title}</b></div>
    <div className="top-actions"><button className="icon-btn has-dot" aria-label="الإشعارات"><Icon name="bell"/></button><div className="top-avatar">م س</div></div>
  </header>
}

function PageTitle({ title, desc, actions }: { title:string; desc:string; actions?:ReactNode }) {
  return <div className="page-title"><div><h1>{title}</h1><div className="gold-line"/><p>{desc}</p></div>{actions && <div className="page-actions">{actions}</div>}</div>
}

const stats = [
  ['المراكز', '4', 'building', '+1 هذا العام'],
  ['الحلقات والدورات', '18', 'book', '14 منعقدة اليوم'],
  ['الطلاب النشطون', '326', 'users', '+12 هذا الشهر'],
  ['المعلمون', '28', 'teacher', '24 حاضرون اليوم'],
]

function Dashboard({ go }: { go:(p:string)=>void }) {
  return <div className="page">
    <section className="welcome">
      <div className="welcome-pattern"/>
      <div className="welcome-copy"><span className="date">الأحد، 15 ديسمبر 2024 · 13 جمادى الآخرة 1446</span><h1>السلام عليكم ورحمة الله،<br/><b>الشيخ محمود سعيد</b></h1><p>مدير الأكاديمية · نسأل الله لكم يوماً مباركاً وعطاءً متقبلاً</p>
      <div className="quick-actions"><Button variant="gold" icon="calendar" onClick={()=>go('daily')}>متابعة أعمال اليوم</Button><Button variant="secondary" icon="plus" onClick={()=>go('students')}>إضافة طالب</Button></div></div>
      <div className="verse"><span>﴿</span><p>وَرَتِّلِ الْقُرْآنَ تَرْتِيلًا</p><span>﴾</span><small>سورة المزمل · 4</small></div>
    </section>
    <div className="stat-grid">{stats.map(([label,value,icon,note])=><article className="stat-card" key={label}><div className="stat-icon"><Icon name={icon as IconName}/></div><div><span>{label}</span><strong>{value}</strong><small>{note}</small></div></article>)}</div>
    <div className="dashboard-grid">
      <section className="card today-card"><div className="card-head"><div><h2>ملخص اليوم</h2><p>نظرة سريعة على سير العمل</p></div><Badge tone="green">يسير بشكل جيد</Badge></div>
        <div className="today-list">
          <div><span className="ring">14</span><p><b>حلقة منعقدة</b><small>من أصل 16 حلقة مجدولة</small></p><strong>88%</strong></div>
          <div><span className="ring">24</span><p><b>معلماً أقرّ حضوره</b><small>من أصل 26 معلماً</small></p><strong>92%</strong></div>
          <div><span className="ring">187</span><p><b>عملاً سُجّل</b><small>حفظ ومراجعة وواجبات</small></p><strong className="muted">حتى الآن</strong></div>
        </div>
      </section>
      <section className="card follow-card"><div className="card-head"><div><h2>يحتاج متابعتك</h2><p>إجراءات تنتظر المراجعة</p></div><span className="count">7</span></div>
        <div className="follow-list">
          <button onClick={()=>go('exams')}><span className="follow-icon amber"><Icon name="test"/></span><p><b>3 اختبارات قيد الرصد</b><small>منذ أكثر من يومين</small></p><Icon name="arrow"/></button>
          <button><span className="follow-icon green"><Icon name="check"/></span><p><b>نتيجتان بانتظار الاعتماد</b><small>اختبار الجزء الثالث</small></p><Icon name="arrow"/></button>
          <button onClick={()=>go('daily')}><span className="follow-icon gold"><Icon name="spark"/></span><p><b>طالبان بلغا حد الجزء</b><small>بانتظار تأكيد المعلم</small></p><Icon name="arrow"/></button>
        </div>
      </section>
      <section className="card distribution"><div className="card-head"><div><h2>توزيع الطلاب حسب المركز</h2><p>إجمالي 326 طالباً نشطاً</p></div><Button variant="ghost" onClick={()=>go('centers')}>عرض المراكز</Button></div>
        {[['مركز النور','112',88],['مركز الفرقان','86',67],['مركز الهدى','74',58],['مركز البيان','54',42]].map(([n,v,p])=><div className="bar-row" key={n}><div><b>{n}</b><span>{v} طالباً</span></div><Progress value={Number(p)}/></div>)}
      </section>
      <section className="card recent"><div className="card-head"><div><h2>آخر الاختبارات</h2><p>التحديثات الأخيرة</p></div><Button variant="ghost" onClick={()=>go('exams')}>عرض الكل</Button></div>
        {[['اختبار الجزء الخامس','حلقة الفجر','قيد الرصد','amber'],['إتقان سورة البقرة','حلقة الهدى','معتمد','green'],['مراجعة الجزء الثلاثين','براعم النور','مجدول','navy']].map((r)=><div className="recent-row" key={r[0]}><span className="doc-icon"><Icon name="test"/></span><div><b>{r[0]}</b><small>{r[1]}</small></div><Badge tone={r[3] as 'green'}>{r[2]}</Badge></div>)}
      </section>
    </div>
  </div>
}

type DailyRecord = {
  id:number; name:string; initials:string; level:string; surah:string; from:string; to:string;
  review:string; rating:string; note:string; status:'مسجّل'|'غير مسجّل'|'متابعة'
}

const initialDailyRecords: DailyRecord[] = [
  { id:1,name:'عبدالرحمن خالد',initials:'ع خ',level:'المستوى الثالث',surah:'البقرة',from:'142',to:'149',review:'البقرة · 121-141',rating:'ممتاز',note:'تلاوة متقنة وثبات جيد',status:'مسجّل' },
  { id:2,name:'يزن محمد العتيبي',initials:'ي م',level:'المستوى الثالث',surah:'البقرة',from:'150',to:'156',review:'البقرة · 130-149',rating:'جيد جدًا',note:'يحتاج تثبيت الآية 153',status:'مسجّل' },
  { id:3,name:'أسامة عبدالله',initials:'أ ع',level:'المستوى الثالث',surah:'آل عمران',from:'1',to:'8',review:'البقرة · 278-286',rating:'يحتاج إلى إعادة',note:'إعادة التسميع غدًا',status:'متابعة' },
  { id:4,name:'سلمان فهد',initials:'س ف',level:'المستوى الثالث',surah:'البقرة',from:'183',to:'187',review:'—',rating:'جيد',note:'',status:'غير مسجّل' },
  { id:5,name:'عمر سعد الحربي',initials:'ع س',level:'المستوى الثالث',surah:'البقرة',from:'188',to:'195',review:'البقرة · 165-182',rating:'جيد جدًا',note:'',status:'مسجّل' },
  { id:6,name:'محمد أنس القحطاني',initials:'م أ',level:'المستوى الثالث',surah:'البقرة',from:'196',to:'202',review:'—',rating:'جيد',note:'',status:'غير مسجّل' },
]

const previousRecords = [
  ['الأحد، 14 ديسمبر','البقرة · 134-141','البقرة · 121-133','ممتاز','ثبات ممتاز في مواضع التشابه'],
  ['الخميس، 12 ديسمبر','البقرة · 128-133','البقرة · 110-127','جيد جدًا','تنبيه واحد في الآية 126'],
  ['الأربعاء، 11 ديسمبر','البقرة · 121-127','آل عمران · 190-200','جيد جدًا','تحسن واضح في أحكام المد'],
  ['الثلاثاء، 10 ديسمبر','البقرة · 115-120','البقرة · 100-114','جيد','يحتاج مراجعة خواتيم الآيات'],
]

function Daily() {
  const [records,setRecords]=useState(initialDailyRecords)
  const [query,setQuery]=useState('')
  const [filter,setFilter]=useState('الكل')
  const [selectedId,setSelectedId]=useState<number|null>(null)
  const [historyId,setHistoryId]=useState<number|null>(null)
  const [saved,setSaved]=useState(false)
  const selected=records.find(r=>r.id===selectedId)
  const visible=records.filter(r=>(filter==='الكل'||r.status===filter)&&r.name.includes(query))
  const registered=records.filter(r=>r.status==='مسجّل').length
  const follow=records.filter(r=>r.status==='متابعة').length
  const update=(id:number,key:keyof DailyRecord,value:string)=>setRecords(rows=>rows.map(r=>r.id===id?{...r,[key]:value}:r))
  const save=(next=false)=>{
    if(selectedId) setRecords(rows=>rows.map(r=>r.id===selectedId?{...r,status:r.rating==='يحتاج إلى إعادة'?'متابعة':'مسجّل'}:r))
    setSaved(true); window.setTimeout(()=>setSaved(false),2200)
    if(next&&selectedId){const index=records.findIndex(r=>r.id===selectedId);setSelectedId(records[(index+1)%records.length].id)}
  }
  return <div className="daily-page">
    {saved&&<div className="save-toast"><Icon name="check"/><div><b>تم حفظ التسجيل بنجاح</b><span>حُدّث سجل الطالب لهذا اليوم</span></div></div>}
    <section className="daily-hero">
      <div><span className="eyebrow">متابعة الحلقة اليومية</span><h1>سجل الحفظ اليومي</h1><p>متابعة الحفظ والمراجعة وتقييم أداء الطلاب</p></div>
      <div className="teacher-context"><span className="teacher-avatar">أ غ</span><div><small>المعلم</small><b>الشيخ أحمد الغامدي</b><span>حلقة الفجر المتقدمة</span></div></div>
    </section>

    <section className="daily-toolbar">
      <label><span>التاريخ</span><div className="control-icon"><Icon name="calendar"/><input type="date" defaultValue="2024-12-15"/></div></label>
      <label><span>الحلقة</span><select><option>حلقة الفجر المتقدمة</option><option>حلقة الإتقان</option></select></label>
      <label><span>المستوى</span><select><option>المستوى الثالث</option><option>المستوى الثاني</option></select></label>
      <label className="daily-search"><span>البحث عن طالب</span><div className="control-icon"><Icon name="search"/><input value={query} onChange={e=>setQuery(e.target.value)} placeholder="اكتب اسم الطالب..."/></div></label>
      <label><span>حالة التسجيل</span><select value={filter} onChange={e=>setFilter(e.target.value)}><option>الكل</option><option>مسجّل</option><option>غير مسجّل</option><option>متابعة</option></select></label>
    </section>

    <div className="daily-stats">
      <article><span className="daily-stat-icon total"><Icon name="users"/></span><div><strong>{records.length}</strong><p>إجمالي الطلاب</p></div></article>
      <article><span className="daily-stat-icon complete"><Icon name="check"/></span><div><strong>{registered}</strong><p>تم تسجيلهم اليوم</p></div><small>{Math.round(registered/records.length*100)}%</small></article>
      <article><span className="daily-stat-icon pending"><Icon name="clock"/></span><div><strong>{records.length-registered-follow}</strong><p>لم يُسجّلوا بعد</p></div></article>
      <article><span className="daily-stat-icon follow"><Icon name="alert"/></span><div><strong>{follow}</strong><p>يحتاجون متابعة</p></div></article>
    </div>

    <section className="daily-sheet">
      <div className="sheet-head"><div><h2>طلاب الحلقة</h2><p>اضغط على صف الطالب لإكمال التسجيل، أو عدّل التقييم مباشرة.</p></div><div><span className="autosave"><i/> الحفظ التلقائي مفعّل</span><Button variant="secondary" icon="upload">تصدير السجل</Button><button className="daily-primary" onClick={()=>setSelectedId(records.find(r=>r.status==='غير مسجّل')?.id||1)}><Icon name="plus"/> تسجيل الحفظ اليومي</button></div></div>
      {visible.length===0?<div className="daily-empty"><Icon name="search" size={30}/><b>لا توجد نتائج مطابقة</b><span>جرّب تغيير كلمة البحث أو حالة التسجيل.</span></div>:<>
      <div className="daily-table-wrap"><table className="daily-table"><thead><tr><th>الطالب</th><th>الحفظ الجديد</th><th>المقدار</th><th>المراجعة</th><th>مستوى الإتقان</th><th>ملاحظات المعلم</th><th>الحالة</th><th></th></tr></thead>
      <tbody>{visible.map(r=><tr key={r.id} className={r.status==='غير مسجّل'?'pending-row':''} onClick={()=>setSelectedId(r.id)}>
        <td><div className="daily-student"><span>{r.initials}</span><div><b>{r.name}</b><small>{r.level}</small></div></div></td>
        <td><b>سورة {r.surah}</b><small>من آية {r.from} إلى {r.to}</small></td>
        <td><span className="verse-count">{Number(r.to)-Number(r.from)+1} آيات</span></td>
        <td>{r.review==='—'?<span className="cell-muted">لم تُسجّل</span>:<><b>{r.review.split(' · ')[0]}</b><small>الآيات {r.review.split(' · ')[1]}</small></>}</td>
        <td onClick={e=>e.stopPropagation()}><select className={`rating-select rating-${r.rating.replaceAll(' ','-')}`} value={r.rating} onChange={e=>update(r.id,'rating',e.target.value)}><option>ممتاز</option><option>جيد جدًا</option><option>جيد</option><option>يحتاج إلى إعادة</option></select></td>
        <td><span className={r.note?'note-text':'cell-muted'}>{r.note||'إضافة ملاحظة'}</span></td>
        <td><span className={`record-status status-${r.status.replace(' ','-')}`}>{r.status==='مسجّل'?<Icon name="check" size={14}/>:r.status==='متابعة'?<Icon name="alert" size={14}/>:<Icon name="clock" size={14}/>} {r.status}</span></td>
        <td><button className="edit-record" aria-label={`تعديل سجل ${r.name}`}><Icon name="edit" size={17}/></button></td>
      </tr>)}</tbody></table></div>
      <div className="daily-mobile-list">{visible.map(r=><article key={r.id} onClick={()=>setSelectedId(r.id)}>
        <div className="mobile-student-head"><div className="daily-student"><span>{r.initials}</span><div><b>{r.name}</b><small>{r.level}</small></div></div><span className={`record-status status-${r.status.replace(' ','-')}`}>{r.status}</span></div>
        <div className="mobile-record-grid"><div><small>الحفظ الجديد</small><b>سورة {r.surah} · {r.from}-{r.to}</b></div><div><small>الإتقان</small><b>{r.rating}</b></div><div><small>المراجعة</small><b>{r.review}</b></div></div>
        <button><Icon name="edit" size={16}/> فتح التسجيل</button>
      </article>)}</div></>}
      <div className="sheet-footer"><span>تم تسجيل {registered} من أصل {records.length} طلاب</span><div><Progress value={Math.round(registered/records.length*100)}/><b>{Math.round(registered/records.length*100)}%</b></div><button className="daily-primary" onClick={()=>save()}><Icon name="check"/> حفظ التغييرات</button></div>
    </section>

    {(selected||historyId)&&<button className="panel-backdrop" aria-label="إغلاق اللوحة" onClick={()=>{setSelectedId(null);setHistoryId(null)}}/>}
    {selected&&<aside className="record-panel">
      <div className="panel-head"><button onClick={()=>setSelectedId(null)} aria-label="إغلاق"><Icon name="close"/></button><div><span>تسجيل أداء الطالب</span><h2>{selected.name}</h2><p>{selected.level} · الجزء الثالث</p></div><span className="teacher-avatar">{selected.initials}</span></div>
      <div className="panel-progress"><span>التقدم في خطة الجزء</span><b>12 من 20 صفحة</b><Progress value={60}/></div>
      <div className="panel-body">
        <div className="form-section"><div className="form-section-title"><span>1</span><div><b>الحفظ الجديد</b><small>حدّد السورة ونطاق الآيات</small></div></div>
          <label><span>السورة</span><select value={selected.surah} onChange={e=>update(selected.id,'surah',e.target.value)}><option>الفاتحة</option><option>البقرة</option><option>آل عمران</option><option>النساء</option><option>المائدة</option></select></label>
          <div className="ayah-grid"><label><span>من آية</span><input type="number" value={selected.from} onChange={e=>update(selected.id,'from',e.target.value)}/></label><label><span>إلى آية</span><input type="number" value={selected.to} onChange={e=>update(selected.id,'to',e.target.value)}/></label><div><span>المقدار</span><b>{Math.max(0,Number(selected.to)-Number(selected.from)+1)} آيات</b></div></div>
        </div>
        <div className="form-section"><div className="form-section-title"><span>2</span><div><b>المراجعة اليومية</b><small>آخر نطاق مقترح حسب خطة الطالب</small></div></div>
          <label><span>السورة ونطاق الآيات</span><input value={selected.review} onChange={e=>update(selected.id,'review',e.target.value)}/></label><button className="suggestion" onClick={()=>update(selected.id,'review','البقرة · 121-141')}><Icon name="spark"/> استخدام المقترح: البقرة 121-141</button>
        </div>
        <div className="form-section"><div className="form-section-title"><span>3</span><div><b>تقييم التسميع</b><small>اختر التقييم الأقرب لأداء الطالب</small></div></div>
          <div className="rating-options">{['ممتاز','جيد جدًا','جيد','يحتاج إلى إعادة'].map(x=><button key={x} className={selected.rating===x?'selected':''} onClick={()=>update(selected.id,'rating',x)}>{selected.rating===x&&<Icon name="check" size={15}/>} {x}</button>)}</div>
          <label><span>ملاحظات المعلم</span><textarea value={selected.note} onChange={e=>update(selected.id,'note',e.target.value)} placeholder="دوّن ملاحظة مفيدة للمتابعة القادمة..."/></label>
        </div>
        <button className="history-link" onClick={()=>{setHistoryId(selected.id);setSelectedId(null)}}><Icon name="clock"/> عرض سجل الطالب السابق <Icon name="arrow" size={16}/></button>
      </div>
      <div className="panel-actions"><Button variant="secondary" onClick={()=>setSelectedId(null)}>إلغاء</Button><button className="daily-secondary-save" onClick={()=>save()}><Icon name="check"/> حفظ التسجيل</button><button className="daily-primary" onClick={()=>save(true)}>حفظ والطالب التالي <Icon name="arrow"/></button></div>
    </aside>}
    {historyId&&<aside className="record-panel history-panel">
      <div className="panel-head"><button onClick={()=>setHistoryId(null)} aria-label="إغلاق"><Icon name="close"/></button><div><span>السجل السابق</span><h2>{records.find(r=>r.id===historyId)?.name}</h2><p>آخر 30 يوماً · 12 جلسة تسميع</p></div><span className="teacher-avatar">{records.find(r=>r.id===historyId)?.initials}</span></div>
      <div className="history-filter"><button className="active">آخر 30 يوماً</button><button>هذا الفصل</button><button>تحديد فترة</button></div>
      <div className="history-timeline">{previousRecords.map((h,i)=><article key={h[0]}><span className={`timeline-dot ${i===0?'latest':''}`}><Icon name={i===3?'alert':'check'} size={14}/></span><div className="history-card"><div><b>{h[0]}</b><Badge tone={h[3]==='ممتاز'?'green':h[3]==='جيد'?'amber':'navy'}>{h[3]}</Badge></div><dl><div><dt>الحفظ</dt><dd>{h[1]}</dd></div><div><dt>المراجعة</dt><dd>{h[2]}</dd></div></dl><p>{h[4]}</p></div></article>)}</div>
    </aside>}
  </div>
}

const students = [
  ['أحمد عبدالله القحطاني','ahmad.a','مركز النور','حلقة الفجر','نشط'],
  ['يزن محمد العتيبي','yazan.m','مركز النور','حلقة الإتقان','نشط'],
  ['سلمان فهد العمري','salman.f','مركز الفرقان','براعم القرآن','نشط'],
  ['عمر سعد الحربي','omar.s','مركز الهدى','حلقة التلاوة','موقوف مؤقتاً'],
  ['عبدالرحمن خالد','abdulrahman.k','مركز البيان','حلقة الحفاظ','نشط'],
]

function Students() {
  return <div className="page"><PageTitle title="الطلاب" desc="إدارة بيانات الطلاب وتسجيلاتهم ومتابعة تقدمهم" actions={<><Button variant="secondary" icon="upload">استيراد Excel</Button><Button variant="gold" icon="plus">إضافة طالب</Button></>}/>
    <div className="tabs"><button className="active">قائمة الطلاب <span>326</span></button><button>طلبات التسجيل <span>8</span></button><button>استيراد Excel</button></div>
    <section className="card table-card"><div className="filters"><div className="search-field"><Icon name="search"/><input placeholder="ابحث بالاسم أو اسم الدخول..." /></div><select><option>كل المراكز</option><option>مركز النور</option><option>مركز الفرقان</option></select><select><option>كل الحالات</option><option>نشط</option><option>موقوف مؤقتاً</option></select><Button variant="secondary">تصفية</Button></div>
      <div className="table-scroll"><table><thead><tr><th>الطالب</th><th>اسم الدخول</th><th>المركز</th><th>الحلقات</th><th>الحالة</th><th>آخر نشاط</th><th></th></tr></thead><tbody>{students.map((s,i)=><tr key={s[0]}><td><div className="name-cell"><span>{s[0].split(' ').slice(0,2).map(x=>x[0]).join('')}</span><b>{s[0]}</b></div></td><td className="ltr">{s[1]}</td><td>{s[2]}</td><td>{s[3]}</td><td><Badge tone={s[4]==='نشط'?'green':'amber'}>{s[4]}</Badge></td><td>{i+1} يوم</td><td><button className="row-action"><Icon name="eye"/></button></td></tr>)}</tbody></table></div>
      <div className="pagination"><span>عرض 1-5 من 326 طالباً</span><div><button disabled>السابق</button><button className="active">1</button><button>2</button><button>3</button><button>التالي</button></div></div>
    </section>
  </div>
}

function Centers() {
  const circles=[['حلقة الفجر المتقدمة','تحفيظ','الشيخ أحمد الغامدي','14 / 16','نشطة'],['حلقة الإتقان','تحفيظ','الشيخ محمود السيد','12 / 14','نشطة'],['براعم القرآن','تحفيظ','الأستاذ عبدالله علي','18 / 20','نشطة'],['دورة أحكام التجويد','دورة','الشيخ ياسر محمد','22 / 25','متوقفة مؤقتاً']]
  return <div className="page"><PageTitle title="المراكز والحلقات" desc="إدارة فروع الأكاديمية والحلقات والدورات التعليمية" actions={<Button variant="gold" icon="plus">إضافة حلقة</Button>}/><div className="tabs"><button>المراكز <span>4</span></button><button className="active">الحلقات والدورات <span>18</span></button></div>
  <div className="mini-stats"><div><Icon name="book"/><b>18</b><span>إجمالي الحلقات</span></div><div><Icon name="check"/><b>16</b><span>حلقة نشطة</span></div><div><Icon name="users"/><b>254</b><span>طالباً مسجلاً</span></div><div><Icon name="teacher"/><b>22</b><span>معلماً رئيسياً</span></div></div>
  <section className="card table-card"><div className="filters"><div className="search-field"><Icon name="search"/><input placeholder="ابحث عن حلقة أو دورة..." /></div><select><option>كل المراكز</option></select><select><option>كل الأنواع</option></select></div><div className="table-scroll"><table><thead><tr><th>الاسم</th><th>النوع</th><th>المعلم الرئيسي</th><th>المسجلون / السعة</th><th>الحالة</th><th></th></tr></thead><tbody>{circles.map(c=><tr key={c[0]}><td><div className="name-cell"><span className="navy"><Icon name="book"/></span><b>{c[0]}</b></div></td><td>{c[1]}</td><td>{c[2]}</td><td><b>{c[3]}</b></td><td><Badge tone={c[4]==='نشطة'?'green':'amber'}>{c[4]}</Badge></td><td><Button variant="ghost">التفاصيل</Button></td></tr>)}</tbody></table></div></section></div>
}

function Staff() {
  const rows=[['الأحد، 15 ديسمبر','حاضر','7:42 ص','إقرار ذاتي'],['السبت، 14 ديسمبر','ليس يوم عمل','—','حسب الجدول'],['الخميس، 12 ديسمبر','معذور','—','عذر معتمد'],['الأربعاء، 11 ديسمبر','حاضر','7:38 ص','إقرار ذاتي'],['الثلاثاء، 10 ديسمبر','لم يُسجَّل','—','يحتاج تصحيحاً']]
  return <div className="page"><PageTitle title="الطاقم وحضور المعلمين" desc="إدارة المعلمين والمشرفين ومراجعة سجل الحضور" actions={<Button variant="gold" icon="plus">إضافة عضو</Button>}/><div className="tabs"><button>الطاقم <span>34</span></button><button className="active">حضور المعلمين</button></div>
  <section className="card profile-strip"><div className="student-avatar large">أ غ</div><div><h2>الشيخ أحمد الغامدي</h2><p>معلم رئيسي · مركز النور · حلقتان نشطتان</p></div><div className="attendance-score"><strong>94%</strong><span>نسبة الحضور خلال 30 يوماً</span></div></section>
  <section className="card table-card"><div className="card-head padded"><div><h2>سجل الحضور</h2><p>ديسمبر 2024</p></div><select><option>آخر 30 يوماً</option></select></div><div className="table-scroll"><table><thead><tr><th>التاريخ</th><th>الحالة</th><th>وقت الإقرار</th><th>المصدر</th><th></th></tr></thead><tbody>{rows.map(r=><tr key={r[0]}><td><b>{r[0]}</b></td><td><Badge tone={r[1]==='حاضر'?'green':r[1]==='لم يُسجَّل'?'red':r[1]==='معذور'?'amber':'gray'}>{r[1]}</Badge></td><td>{r[2]}</td><td>{r[3]}</td><td><Button variant="ghost" icon="edit">تصحيح إداري</Button></td></tr>)}</tbody></table></div></section></div>
}

function Exams() {
 const exams=[['اختبار الجزء الخامس','اختبار جزء','حلقة الفجر','18 ديسمبر، 8:00 ص','مجدول','navy'],['إتقان سورة البقرة','سورة','حلقة الإتقان','15 ديسمبر، 4:30 م','قيد الرصد','amber'],['مراجعة الجزء الثلاثين','مراجعة','براعم القرآن','12 ديسمبر، 6:00 م','بانتظار الاعتماد','gold'],['اختبار منتصف الفصل','شامل','حلقة الحفاظ','8 ديسمبر، 5:00 م','معتمد','green']]
 return <div className="page"><PageTitle title="الاختبارات والتقييم" desc="جدولة الاختبارات ورصد الدرجات واعتماد النتائج" actions={<Button variant="gold" icon="plus">اختبار جديد</Button>}/><div className="tabs"><button className="active">الاختبارات <span>24</span></button><button>قوالب التقييم <span>6</span></button></div>
 <div className="workflow"><span className="done"><Icon name="check"/> مجدول</span><i/><span className="active"><b>2</b> قيد الرصد</span><i/><span><b>3</b> بانتظار الاعتماد</span><i/><span><b>4</b> معتمد</span></div>
 <section className="card table-card"><div className="filters"><div className="search-field"><Icon name="search"/><input placeholder="ابحث في الاختبارات..." /></div><select><option>كل الحالات</option></select><select><option>كل الحلقات</option></select></div><div className="table-scroll"><table><thead><tr><th>عنوان الاختبار</th><th>النوع</th><th>الحلقة</th><th>الموعد</th><th>الحالة</th><th></th></tr></thead><tbody>{exams.map(r=><tr key={r[0]}><td><div className="name-cell"><span className="navy"><Icon name="test"/></span><b>{r[0]}</b></div></td><td>{r[1]}</td><td>{r[2]}</td><td>{r[3]}</td><td><Badge tone={r[5] as 'navy'}>{r[4]}</Badge></td><td><Button variant="ghost">{r[4]==='قيد الرصد'?'متابعة الرصد':'عرض'}</Button></td></tr>)}</tbody></table></div></section></div>
}

function ImportPage() {
 return <div className="page"><PageTitle title="استيراد البيانات من Excel" desc="أضف مجموعة من الطلاب أو المعلمين بسهولة باستخدام القالب المعتمد"/>
 <div className="steps"><div className="active"><b>1</b><span>اختيار النوع</span></div><i/><div><b>2</b><span>رفع الملف</span></div><i/><div><b>3</b><span>التحقق</span></div><i/><div><b>4</b><span>النتيجة</span></div></div>
 <section className="card import-card"><div className="import-heading"><span><Icon name="upload" size={28}/></span><div><h2>جهّز ملف الاستيراد</h2><p>اختر نوع البيانات والمركز، ثم نزّل القالب وأكمل البيانات المطلوبة.</p></div></div>
 <div className="form-grid"><label><span>نوع البيانات</span><select><option>الطلاب</option><option>المعلمون</option></select></label><label><span>المركز</span><select><option>مركز النور</option><option>مركز الفرقان</option></select></label></div>
 <div className="template-box"><div><Icon name="test"/><p><b>قالب استيراد الطلاب</b><span>ملف Excel يحتوي الأعمدة المطلوبة ومثالاً توضيحياً</span></p></div><Button variant="secondary" icon="upload">تنزيل القالب</Button></div>
 <label className="dropzone"><Icon name="upload" size={32}/><b>اسحب ملف Excel إلى هنا</b><span>أو اضغط لاختيار ملف · الحد الأقصى 10 ميجابايت</span><input type="file" accept=".xlsx,.xls"/></label>
 <div className="info-alert compact"><Icon name="alert"/><div><b>قبل رفع الملف</b><span>لا تغيّر أسماء الأعمدة في القالب، وتأكد من استخدام الأرقام اللاتينية في أرقام الجوال.</span></div></div>
 <div className="form-actions"><Button variant="gold" icon="arrow">متابعة والتحقق</Button></div></section></div>
}

function Login({ enter }:{enter:()=>void}) {
 const [mode,setMode]=useState<'login'|'verify'>('login')
 return <main className="login-page" dir="rtl"><div className="login-decoration"/><section className="login-card"><div className="login-gold"/><Logo/><div className="login-title"><span>مرحباً بعودتك</span><h1>{mode==='login'?'سجّل دخولك إلى الأكاديمية':'التحقق بخطوتين'}</h1><p>{mode==='login'?'أدخل بياناتك للوصول إلى لوحة التحكم':'أرسلنا رمزاً من 6 خانات إلى رقم جوالك المنتهي بـ 4821'}</p></div>
 {mode==='login'?<div className="login-form"><label><span>اسم المستخدم أو الجوال أو البريد</span><div className="input-icon"><Icon name="user"/><input defaultValue="mahmoud.saeed" /></div></label><label><span>كلمة المرور</span><div className="input-icon"><Icon name="lock"/><input type="password" defaultValue="12345678"/><Icon name="eye"/></div></label><Button variant="gold" icon="arrow" onClick={()=>setMode('verify')}>دخول آمن</Button></div>
 :<div className="login-form"><div className="otp" dir="ltr">{[1,2,3,4,5,6].map((x,i)=><input key={x} maxLength={1} defaultValue={i<5?String(i+2):''}/>)}</div><Button variant="gold" icon="check" onClick={enter}>تحقق ودخول</Button><button className="resend">لم يصلك الرمز؟ <b>إعادة الإرسال</b></button></div>}
 <div className="login-help"><Icon name="phone"/><span>نسيت كلمة المرور؟ <b>تواصل مع مشرف مركزك</b></span></div></section><p className="copyright">جميع الحقوق محفوظة لأكاديمية سفراء القرآن © 2024</p></main>
}

const pageNames:Record<string,string>={dashboard:'الرئيسية',centers:'المراكز والحلقات',students:'الطلاب',staff:'الطاقم والحضور',daily:'سجل الحفظ اليومي',exams:'الاختبارات والتقييم',import:'استيراد Excel'}

export default function App() {
  const [loggedIn,setLoggedIn]=useState(true)
  const [page,setPage]=useState('daily')
  const [drawer,setDrawer]=useState(false)
  if(!loggedIn) return <Login enter={()=>setLoggedIn(true)}/>
  const content = page==='dashboard'?<Dashboard go={setPage}/>:page==='daily'?<Daily/>:page==='students'?<Students/>:page==='centers'?<Centers/>:page==='staff'?<Staff/>:page==='exams'?<Exams/>:<ImportPage/>
  return <div className="app" dir="rtl"><Sidebar page={page} setPage={setPage} open={drawer} close={()=>setDrawer(false)} logout={()=>setLoggedIn(false)}/><div className="main-shell"><Header title={pageNames[page]} openMenu={()=>setDrawer(true)}/><main className="content">{content}</main></div></div>
}
