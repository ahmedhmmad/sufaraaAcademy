// D160: كتالوج الشاشات التي يُتحكَّم في ظهورها من «الصلاحيات» (يطابق private.screen_codes() في القاعدة).
// الإخفاء عرض وتنقل فقط؛ ما تفعله الشاشة تفرضه الصلاحيات في القاعدة.

export interface Screen {
  code: string;
  label: string;
  group: string;
  prefixes: readonly string[];
}

export const SCREENS: readonly Screen[] = [
  { code: 'centers', label: 'المراكز والحلقات والبرامج', group: 'المراكز', prefixes: ['/centers', '/circles', '/sections', '/programs'] },
  { code: 'students', label: 'الطلاب وسجل حضورهم', group: 'المراكز', prefixes: ['/students', '/student-attendance'] },
  { code: 'staff', label: 'المعلمون والطاقم وسجل حضورهم', group: 'المراكز', prefixes: ['/staff', '/attendance'] },
  { code: 'exams', label: 'الاختبارات وقوالب التقييم', group: 'التقييم والإنجاز', prefixes: ['/exams', '/evaluation-templates'] },
  { code: 'certificates', label: 'الشهادات', group: 'التقييم والإنجاز', prefixes: ['/certificates'] },
  { code: 'reports', label: 'التقارير', group: 'التقييم والإنجاز', prefixes: ['/reports'] },
  { code: 'requests', label: 'الطلبيات', group: 'الإدارة والتواصل', prefixes: ['/requests', '/settings/workflows'] },
  { code: 'finance', label: 'المالية', group: 'الإدارة والتواصل', prefixes: ['/finance'] },
  { code: 'correspondence', label: 'المراسلات', group: 'الإدارة والتواصل', prefixes: ['/correspondence'] },
  { code: 'archive', label: 'الأرشيف (المحاضر والتعاميم والواتساب)', group: 'الإدارة والتواصل', prefixes: ['/correspondence/minutes', '/correspondence/circulars', '/correspondence/whatsapp'] },
  { code: 'import', label: 'الاستيراد من Excel', group: 'الأدوات', prefixes: ['/import'] },
  { code: 'sync', label: 'مرفوضات التطبيق', group: 'الأدوات', prefixes: ['/sync-rejections'] },
  { code: 'settings', label: 'الإعدادات', group: 'الأدوات', prefixes: ['/settings'] },
  { code: 'audit', label: 'سجل التعديلات', group: 'الأدوات', prefixes: ['/audit-log'] },
];

/** مسارات لا تُخفى أبداً (شاشة الصلاحيات نفسها، فلا يُقفل المدير عنها) */
const NEVER_HIDDEN = ['/settings/permissions'];

const under = (path: string, prefix: string) => path === prefix || path.startsWith(`${prefix}/`) || path.startsWith(`${prefix}?`);

/** الشاشة التي يقع فيها المسار (بأطول بادئة مطابقة)، أو null لما لا يُتحكَّم فيه */
export function screenOfPath(path: string): string | null {
  if (NEVER_HIDDEN.some((p) => under(path, p))) return null;
  let best: { code: string; len: number } | null = null;
  for (const s of SCREENS) {
    for (const p of s.prefixes) {
      if (under(path, p) && (!best || p.length > best.len)) best = { code: s.code, len: p.length };
    }
  }
  return best?.code ?? null;
}
