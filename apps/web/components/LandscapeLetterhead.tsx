// ورق الأكاديمية الرسمي بالعرض (D153، طلب المالك 2026-11-23: «حافظ على نفس شكل التقرير ولكن بالعرض»):
// لا نسخة عرضية من الورق، فتُركَّب أجزاء الورق العمودي نفسه على صفحة A4 عرضية بمقياس واحد:
// الزخرفة في الزاوية اليسرى، والاسم والشعار يميناً، والزخرفة الخافتة أسفل اليمين، وخط التذييل الذهبي بماسته، وسطر الاتصال تحته.
import { LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import type { AcademyContacts } from '@/lib/contacts';

/** مقياس أجزاء الورق (ترويسته 66 مم في الأصل) */
const K = 0.8;
const PAGE_W = 297;
/** موضع خط التذييل من أعلى الصفحة العرضية */
export const LANDSCAPE_FOOTER_LINE = 189;
/** أعلى المنطقة الآمنة وأسفلها (مم) */
export const LANDSCAPE_SAFE = { top: 55, bottom: 210 - LANDSCAPE_FOOTER_LINE + 2 };

/** جزء من الورق الأصلي (x، y، العرض، الارتفاع بالمم على ورق 210×297) في موضع من الصفحة */
function Crop({ x, y, w, h, left, top, className = '' }: { x: number; y: number; w: number; h: number; left: number; top: number; className?: string }) {
  return (
    <span
      aria-hidden="true"
      className={`absolute bg-no-repeat ${className}`}
      style={{
        left: `${left}mm`,
        top: `${top}mm`,
        width: `${w * K}mm`,
        height: `${h * K}mm`,
        backgroundImage: `url(${LETTERHEAD_SRC})`,
        backgroundSize: `${210 * K}mm ${297 * K}mm`,
        backgroundPosition: `-${x * K}mm -${y * K}mm`,
      }}
    />
  );
}

/** حافة الورق اليمنى تبقى حافة الصفحة اليمنى: موضع جزء يبدأ عند x في الأصل */
const fromRight = (x: number) => PAGE_W - (210 - x) * K;

export function LandscapeLetterhead({ contacts }: { contacts: AcademyContacts | null }) {
  return (
    <>
      {/* الزخرفة الخافتة أسفل اليمين، فوق خط التذييل */}
      <Crop x={127} y={150} w={83} h={122} left={fromRight(127)} top={LANDSCAPE_FOOTER_LINE - 122 * K} />
      {/* الزاوية المزخرفة يساراً: جزآن حتى لا يدخلها طرف الاسم (يبدأ عند 51 مم من الأسفل) */}
      <Crop x={0} y={0} w={82} h={28} left={0} top={0} />
      <Crop x={0} y={28} w={48} h={28} left={0} top={28 * K} />
      {/* الاسم والسطر الإنجليزي، ثم الشعار يميناً */}
      <Crop x={50} y={24} w={96} h={42} left={fromRight(50)} top={24 * K} />
      <Crop x={145} y={0} w={65} h={66} left={fromRight(145)} top={0} />
      {/* خط التذييل الذهبي بماسته في الوسط كما في الورق */}
      <span aria-hidden="true" className="absolute inset-x-[10mm] flex items-center" style={{ top: `${LANDSCAPE_FOOTER_LINE}mm` }}>
        <span className="h-[0.35mm] flex-1 bg-gradient-to-l from-gold/30 via-gold to-gold" />
        <span className="mx-[1mm] h-[2.6mm] w-[2.6mm] rotate-45 bg-gold-gradient" />
        <span className="h-[0.35mm] flex-1 bg-gradient-to-r from-gold/30 via-gold to-gold" />
      </span>
      <LetterheadFooter contacts={contacts} top={`${LANDSCAPE_FOOTER_LINE + 3}mm`} />
    </>
  );
}
