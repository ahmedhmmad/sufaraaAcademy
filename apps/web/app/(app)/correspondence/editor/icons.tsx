import type { ReactNode } from 'react';

// أيقونات شريط أدوات محرّر الكتاب (spec/86): خطية 20px بلون النص الحالي، على نهج components/icons.tsx
function Svg({ children }: { children: ReactNode }) {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" className="h-5 w-5" aria-hidden="true">
      {children}
    </svg>
  );
}

export const EdIcon = {
  undo: (
    <Svg>
      <path d="M15 7H9a5 5 0 0 0 0 10h4" />
      <path d="m12 4 3 3-3 3" />
    </Svg>
  ),
  redo: (
    <Svg>
      <path d="M9 7h6a5 5 0 0 1 0 10h-4" />
      <path d="m12 4-3 3 3 3" />
    </Svg>
  ),
  bold: (
    <Svg>
      <path d="M7 5h6a3.5 3.5 0 0 1 0 7H7z" />
      <path d="M7 12h7a3.5 3.5 0 0 1 0 7H7z" />
    </Svg>
  ),
  underline: (
    <Svg>
      <path d="M7 4v7a5 5 0 0 0 10 0V4" />
      <path d="M5 20h14" />
    </Svg>
  ),
  center: (
    <Svg>
      <path d="M4 6h16M7 10h10M4 14h16M7 18h10" />
    </Svg>
  ),
  olist: (
    <Svg>
      <path d="M4 7h10M4 12h10M4 17h10" />
      <path d="M18 5.5 19.5 4.5V9.5M17.5 14.5a1.4 1.4 0 0 1 2.6.6c0 1-2.6 2.2-2.6 3.4h2.8" />
    </Svg>
  ),
  ulist: (
    <Svg>
      <path d="M4 7h11M4 12h11M4 17h11" />
      <circle cx="19" cy="7" r="1" fill="currentColor" />
      <circle cx="19" cy="12" r="1" fill="currentColor" />
      <circle cx="19" cy="17" r="1" fill="currentColor" />
    </Svg>
  ),
  table: (
    <Svg>
      <rect x="3.5" y="4.5" width="17" height="15" rx="2" />
      <path d="M3.5 9.5h17M3.5 14.5h17M9.5 9.5v10M14.5 9.5v10" />
    </Svg>
  ),
  image: (
    <Svg>
      <rect x="3.5" y="4.5" width="17" height="15" rx="2" />
      <circle cx="9" cy="9.5" r="1.6" />
      <path d="m4 17 5-4.5 4 3.5 3-2.5 4 3.5" />
    </Svg>
  ),
  file: (
    <Svg>
      <path d="M14 3.5H7a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8.5z" />
      <path d="M14 3.5v5h5M12 11.5v6M9.5 15l2.5 2.5 2.5-2.5" />
    </Svg>
  ),
  trash: (
    <Svg>
      <path d="M4.5 7h15M10 11v6M14 11v6M6.5 7l1 12.5h9l1-12.5M9.5 7V4.5h5V7" />
    </Svg>
  ),
  italic: (
    <Svg>
      <path d="M10 5h8M6 19h8M14.5 5 9.5 19" />
    </Svg>
  ),
  strike: (
    <Svg>
      <path d="M4 12h16M16.5 7.5C16 5.8 14.3 5 12 5c-2.8 0-4.5 1.3-4.5 3.2 0 1.3.8 2.3 2.5 2.8M8 16.5c.5 1.7 2.2 2.5 4.3 2.5 2.8 0 4.5-1.3 4.5-3.3 0-.9-.3-1.7-1-2.2" />
    </Svg>
  ),
  alignRight: (
    <Svg>
      <path d="M4 6h16M10 10h10M4 14h16M10 18h10" />
    </Svg>
  ),
  alignLeft: (
    <Svg>
      <path d="M4 6h16M4 10h10M4 14h16M4 18h10" />
    </Svg>
  ),
  justify: (
    <Svg>
      <path d="M4 6h16M4 10h16M4 14h16M4 18h16" />
    </Svg>
  ),
  // في اتجاه RTL: الإزاحة تزيد المسافة من اليمين
  indent: (
    <Svg>
      <path d="M4 6h16M4 10h10M4 14h10M4 18h16M20 9.5 17 12l3 2.5" />
    </Svg>
  ),
  outdent: (
    <Svg>
      <path d="M4 6h16M4 10h10M4 14h10M4 18h16M17 9.5l3 2.5-3 2.5" />
    </Svg>
  ),
  color: (
    <Svg>
      <path d="m7 16 5-12 5 12M8.7 12h6.6" />
    </Svg>
  ),
  highlight: (
    <Svg>
      <path d="m9 15 6-6 3 3-6 6H9zM13.5 10.5l3 3M4 20h16" />
    </Svg>
  ),
  clear: (
    <Svg>
      <path d="M6 5h12M12 5l-3 14M4 4l16 16" />
    </Svg>
  ),
  painter: (
    <Svg>
      <rect x="4" y="3.5" width="13" height="5" rx="1.5" />
      <path d="M17 6h2.5v5H11v3M10 14h2v6.5h-2z" />
    </Svg>
  ),
  hr: (
    <Svg>
      <path d="M3.5 12h17M7 7h10M7 17h10" strokeDasharray="0" />
    </Svg>
  ),
  pageBreak: (
    <Svg>
      <path d="M6 3.5v5h12v-5M6 20.5v-5h12v5M3 12h3M9 12h2M13 12h2M18 12h3" />
    </Svg>
  ),
  symbol: (
    <Svg>
      <path d="M8 19h3.5v-2.2A6 6 0 1 1 12.5 17v2H16" />
    </Svg>
  ),
  search: (
    <Svg>
      <circle cx="11" cy="11" r="6" />
      <path d="m20 20-4.5-4.5" />
    </Svg>
  ),
  expand: (
    <Svg>
      <path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5" />
    </Svg>
  ),
  collapse: (
    <Svg>
      <path d="M9 4v5H4M15 4v5h5M9 20v-5H4M15 20v-5h5" />
    </Svg>
  ),
  merge: (
    <Svg>
      <rect x="3.5" y="5.5" width="17" height="13" rx="2" />
      <path d="M8 12h8M10 10l-2 2 2 2M14 10l2 2-2 2" />
    </Svg>
  ),
  split: (
    <Svg>
      <rect x="3.5" y="5.5" width="17" height="13" rx="2" />
      <path d="M12 5.5v13" />
    </Svg>
  ),
};
