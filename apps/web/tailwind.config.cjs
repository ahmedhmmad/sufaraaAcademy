// CommonJS عمداً: يُحمَّل بنفس الطريقة في Node (الأصلي) و jiti وبناء الإنتاج، ويدعم __dirname.
// رموز التصميم من stitch_/…/DESIGN.md (نظام «سفراء القرآن»): كحلي عميق وذهبي متدرج وورق دافئ، وخط Tajawal.
const path = require('node:path');

/** @type {import('tailwindcss').Config} */
module.exports = {
  // مسارات مطلقة: لا تتأثر بمجلد التشغيل (الخادم قد يُشغَّل من جذر المستودع)
  content: [path.join(__dirname, 'app/**/*.{ts,tsx}'), path.join(__dirname, 'components/**/*.{ts,tsx}')],
  theme: {
    extend: {
      colors: {
        // الأساسي: كحلي. primary للشريط الجانبي والأسطح الداكنة، و navy للنصوص والأزرار
        primary: { DEFAULT: '#000e33', container: '#0f2352' },
        navy: {
          DEFAULT: '#0f2352',
          50: '#eef2fb',
          100: '#dbe3f5',
          200: '#b9c7ea',
          300: '#8ea4d8',
          400: '#5c78bd',
          500: '#3a5aa3',
          600: '#27458a',
          700: '#1a3270',
          800: '#132962',
          900: '#0a1838',
        },
        gold: {
          DEFAULT: '#c9972b',
          50: '#fbf6e8',
          100: '#f7efd9',
          200: '#efdfb0',
          300: '#e6c373',
          400: '#d9ad49',
          500: '#c9972b',
          600: '#a87a1d',
          700: '#845c17',
          soft: '#f7efd9',
        },
        paper: 'rgb(var(--c-paper) / <alpha-value>)',
        // لون الإجراء الأساسي (أزرار): كحلي في القالب الكلاسيكي وأخضر في قالب Figma
        brand: { DEFAULT: 'rgb(var(--c-brand) / <alpha-value>)', hover: 'rgb(var(--c-brand-hover) / <alpha-value>)' },
        ink: { DEFAULT: '#16203a', muted: '#5b6478' },
        line: { DEFAULT: '#e6e2d6', soft: '#f1ece0' },
        // حالات الحضور والإتقان (DESIGN.md)
        ok: { fg: '#047857', bg: '#ecfdf5', bd: '#a7f3d0' },
        warn: { fg: '#b45309', bg: '#fffbeb', bd: '#fde68a' },
        bad: { fg: '#b91c1c', bg: '#fef2f2', bd: '#fecaca' },
        info: { fg: '#1d4ed8', bg: '#eff6ff', bd: '#bfdbfe' },
      },
      fontFamily: {
        sans: ['var(--font-ui)', 'Segoe UI', 'Tahoma', 'sans-serif'],
        display: ['var(--font-ui)', 'Segoe UI', 'Tahoma', 'sans-serif'],
      },
      borderRadius: { '2xl': '1rem', '3xl': '1.25rem' },
      boxShadow: {
        card: '0 2px 8px -1px rgba(15,35,82,0.05), 0 1px 3px -1px rgba(15,35,82,0.03)',
        lift: '0 10px 25px -4px rgba(15,35,82,0.10), 0 4px 10px -2px rgba(15,35,82,0.05)',
        hover: '0 8px 20px -2px rgba(15,35,82,0.09)',
      },
      backgroundImage: {
        'gold-gradient': 'linear-gradient(135deg, #e6c373 0%, #c9972b 52%, #a87a1d 100%)',
        'navy-gradient': 'var(--hero-bg)',
        side: 'var(--side-bg)',
      },
    },
  },
  plugins: [],
};
