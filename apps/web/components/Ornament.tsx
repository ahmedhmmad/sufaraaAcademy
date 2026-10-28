// زخارف الهوية البصرية (من الورقة الرسمية للأكاديمية): ركن كحلي بشبكة نجوم ذهبية وحافة ذهبية منحنية.
// SVG مضمَّن صغير (لا صور ولا طلبات إضافية) ويُزخرف الصفحة دون أن يثقلها.
export function CornerOrnament({ id, className = '', flip = false }: { id: string; className?: string; flip?: boolean }) {
  return (
    <svg viewBox="0 0 240 240" className={className} style={flip ? { transform: 'scaleX(-1)' } : undefined} aria-hidden="true" focusable="false">
      <defs>
        <pattern id={`${id}-p`} width="22" height="22" patternUnits="userSpaceOnUse">
          <path d="M11 1.5l2.6 6.9 6.9-2.6-4 6.2 4 6.2-6.9-2.6-2.6 6.9-2.6-6.9-6.9 2.6 4-6.2-4-6.2 6.9 2.6z" fill="none" stroke="#d9ad49" strokeWidth=".6" opacity=".75" />
        </pattern>
        <linearGradient id={`${id}-g`} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#e6c373" />
          <stop offset=".55" stopColor="#c9972b" />
          <stop offset="1" stopColor="#a87a1d" />
        </linearGradient>
      </defs>
      <path d="M0 0H206C186 24 164 44 132 56 92 70 66 98 56 138 48 166 26 186 0 194Z" fill="#16306d" />
      <path d="M0 0H206C186 24 164 44 132 56 92 70 66 98 56 138 48 166 26 186 0 194Z" fill={`url(#${id}-p)`} />
      <path d="M206 0C186 24 164 44 132 56 92 70 66 98 56 138 48 166 26 186 0 194" fill="none" stroke={`url(#${id}-g)`} strokeWidth="4" />
      <path d="M222 0C202 28 178 52 144 64 106 78 82 106 72 146 64 176 42 198 0 208" fill="none" stroke="#e6c373" strokeWidth="1.2" opacity=".7" />
    </svg>
  );
}

/** فاصل ذهبي بمعين في وسطه (كما في ذيل الورقة الرسمية) */
export function GoldDivider({ className = '' }: { className?: string }) {
  return (
    <div className={`flex items-center gap-2 ${className}`} aria-hidden="true">
      <span className="h-px flex-1 bg-gradient-to-l from-gold-400 to-transparent" />
      <span className="h-2 w-2 rotate-45 bg-gold-gradient" />
      <span className="h-px flex-1 bg-gradient-to-r from-gold-400 to-transparent" />
    </div>
  );
}
