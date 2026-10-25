// CommonJS عمداً: يُحمَّل بنفس الطريقة في Node (الأصلي) و jiti وبناء الإنتاج، ويدعم __dirname.
// الهوية من الشعار: كحلي وذهبي.
const path = require('node:path');

/** @type {import('tailwindcss').Config} */
module.exports = {
  // مسارات مطلقة: لا تتأثر بمجلد التشغيل (الخادم قد يُشغَّل من جذر المستودع)
  content: [path.join(__dirname, 'app/**/*.{ts,tsx}'), path.join(__dirname, 'components/**/*.{ts,tsx}')],
  theme: {
    extend: {
      colors: {
        navy: { DEFAULT: '#13284f', 700: '#1b3566', 900: '#0c1a36' },
        gold: { DEFAULT: '#b48a2c', soft: '#f3ead3' },
      },
      fontFamily: { sans: ['var(--font-body)', 'Segoe UI', 'Tahoma', 'sans-serif'] },
    },
  },
  plugins: [],
};
