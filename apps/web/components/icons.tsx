import type { ReactNode } from 'react';

// أيقونات خطية 24px بسمك ثابت (لا مكتبة خارجية). تأخذ لون النص الحالي.
function Svg({ children, className = 'h-5 w-5' }: { children: ReactNode; className?: string }) {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" className={className} aria-hidden="true">
      {children}
    </svg>
  );
}

export const Icon = {
  shield: (c?: string) => (
    <Svg className={c}>
      <path d="M12 3 5 6v5.5c0 4.2 2.8 7.6 7 9 4.2-1.4 7-4.8 7-9V6l-7-3Z" />
      <path d="m9 12 2 2 4-4" />
    </Svg>
  ),
  home: (c?: string) => (
    <Svg className={c}>
      <path d="M3 11.5 12 4l9 7.5" />
      <path d="M5 10.5V20h14v-9.5" />
      <path d="M10 20v-5h4v5" />
    </Svg>
  ),
  today: (c?: string) => (
    <Svg className={c}>
      <rect x="3.5" y="5" width="17" height="15" rx="2.5" />
      <path d="M8 3v4M16 3v4M3.5 10h17" />
      <path d="m9 15 2 2 4-4" />
    </Svg>
  ),
  structure: (c?: string) => (
    <Svg className={c}>
      <path d="M4 20V9l8-5 8 5v11" />
      <path d="M9 20v-6h6v6" />
      <path d="M2.5 20h19" />
    </Svg>
  ),
  students: (c?: string) => (
    <Svg className={c}>
      <circle cx="9" cy="8" r="3.2" />
      <path d="M3 20c.4-3.4 3-5.5 6-5.5s5.6 2.1 6 5.5" />
      <path d="M16 5.2a3 3 0 0 1 0 5.6M18 14.8c1.8.6 3 2.2 3.3 4.6" />
    </Svg>
  ),
  staff: (c?: string) => (
    <Svg className={c}>
      <circle cx="12" cy="8" r="3.4" />
      <path d="M5 20c.5-3.6 3.3-6 7-6s6.5 2.4 7 6" />
      <path d="M9.5 3.5 12 5l2.5-1.5" />
    </Svg>
  ),
  exams: (c?: string) => (
    <Svg className={c}>
      <path d="M7 3.5h8l4 4V20a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V4.5a1 1 0 0 1 1-1z" />
      <path d="M15 3.5V8h4" />
      <path d="m9 14 2 2 4-4.5" />
    </Svg>
  ),
  import: (c?: string) => (
    <Svg className={c}>
      <path d="M12 4v11M7.5 10.5 12 15l4.5-4.5" />
      <path d="M4 17v2.5A1.5 1.5 0 0 0 5.5 21h13a1.5 1.5 0 0 0 1.5-1.5V17" />
    </Svg>
  ),
  mail: (c?: string) => (
    <Svg className={c}>
      <rect x="3" y="5" width="18" height="14" rx="2" />
      <path d="m3.5 7 8.5 6 8.5-6" />
    </Svg>
  ),
  clipboard: (c?: string) => (
    <Svg className={c}>
      <rect x="5" y="4" width="14" height="17" rx="2" />
      <path d="M9 4h6v3H9zM8.5 12h7M8.5 16h5" />
    </Svg>
  ),
  bell: (c?: string) => (
    <Svg className={c}>
      <path d="M6 16V11a6 6 0 0 1 12 0v5l1.5 2h-15z" />
      <path d="M10 20.5a2 2 0 0 0 4 0" />
    </Svg>
  ),
  plus: (c?: string) => (
    <Svg className={c}>
      <path d="M12 5v14M5 12h14" />
    </Svg>
  ),
  book: (c?: string) => (
    <Svg className={c}>
      <path d="M12 6.5C10 5 7 4.5 4 5v13c3-.5 6 0 8 1.5 2-1.5 5-2 8-1.5V5c-3-.5-6 0-8 1.5z" />
      <path d="M12 6.5v13" />
    </Svg>
  ),
  chart: (c?: string) => (
    <Svg className={c}>
      <path d="M4 20V10M10 20V4M16 20v-7M22 20H2" />
    </Svg>
  ),
  alert: (c?: string) => (
    <Svg className={c}>
      <path d="M12 4 3 19.5h18z" />
      <path d="M12 10v4.5M12 17.5v.01" />
    </Svg>
  ),
  menu: (c?: string) => (
    <Svg className={c}>
      <path d="M4 7h16M4 12h16M4 17h16" />
    </Svg>
  ),
  close: (c?: string) => (
    <Svg className={c}>
      <path d="m6 6 12 12M18 6 6 18" />
    </Svg>
  ),
  logout: (c?: string) => (
    <Svg className={c}>
      <path d="M10 4H6a1.5 1.5 0 0 0-1.5 1.5v13A1.5 1.5 0 0 0 6 20h4" />
      <path d="M15 8l4 4-4 4M19 12H9" />
    </Svg>
  ),
  arrow: (c?: string) => (
    <Svg className={c}>
      <path d="m14 6-6 6 6 6" />
    </Svg>
  ),
  clock: (c?: string) => (
    <Svg className={c}>
      <circle cx="12" cy="12" r="8.5" />
      <path d="M12 7.5V12l3 2" />
    </Svg>
  ),
  search: (c?: string) => (
    <Svg className={c}>
      <circle cx="11" cy="11" r="6.5" />
      <path d="m20 20-4.2-4.2" />
    </Svg>
  ),
  check: (c?: string) => (
    <Svg className={c}>
      <path d="m5 12.5 4.5 4.5L19 7.5" />
    </Svg>
  ),
  star: (c?: string) => (
    <Svg className={c}>
      <path d="m12 3.5 2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.9 6.8 19.6l1-5.8L3.5 9.7l5.9-.9z" />
    </Svg>
  ),
  user: (c?: string) => (
    <Svg className={c}>
      <circle cx="12" cy="8" r="3.6" />
      <path d="M5 20c.5-3.7 3.3-6 7-6s6.5 2.3 7 6" />
    </Svg>
  ),
  pin: (c?: string) => (
    <Svg className={c}>
      <path d="M12 21s6.5-5.7 6.5-11A6.5 6.5 0 0 0 5.5 10c0 5.3 6.5 11 6.5 11z" />
      <circle cx="12" cy="10" r="2.3" />
    </Svg>
  ),
  filter: (c?: string) => (
    <Svg className={c}>
      <path d="M4 6h16M7 12h10M10 18h4" />
    </Svg>
  ),
} as const;
