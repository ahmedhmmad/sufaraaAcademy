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
};
