// CommonJS عمداً: يُحمَّل بنفس الطريقة في Node (الأصلي) و jiti وبناء الإنتاج، ويدعم __dirname.
// الهوية البصرية من الشعار: كحلي عميق وذهبي متدرج وأبيض، مع قوس المحراب.
const path = require('node:path');

/** @type {import('tailwindcss').Config} */
module.exports = {
  // مسارات مطلقة: لا تتأثر بمجلد التشغيل (الخادم قد يُشغَّل من جذر المستودع)
  content: [path.join(__dirname, 'app/**/*.{ts,tsx}'), path.join(__dirname, 'components/**/*.{ts,tsx}')],
  theme: {
    extend: {
      colors: {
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
        paper: '#f6f3ea',
      },
      fontFamily: {
        sans: ['var(--font-ui)', 'Segoe UI', 'Tahoma', 'sans-serif'],
        display: ['var(--font-display)', 'var(--font-ui)', 'serif'],
      },
      boxShadow: {
        card: '0 1px 2px rgba(15,35,82,0.04), 0 4px 16px rgba(15,35,82,0.06)',
        lift: '0 2px 4px rgba(15,35,82,0.06), 0 12px 28px rgba(15,35,82,0.12)',
      },
      backgroundImage: {
        'gold-gradient': 'linear-gradient(135deg, #e6c373 0%, #c9972b 55%, #a87a1d 100%)',
        'navy-gradient': 'linear-gradient(160deg, #132962 0%, #0f2352 55%, #0a1838 100%)',
      },
    },
  },
  plugins: [],
};
