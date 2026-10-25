import { fileURLToPath } from 'node:url';

// مسار Tailwind صريح: لا يعتمد على مجلد التشغيل (الخادم قد يُشغَّل من جذر المستودع)
export default {
  plugins: {
    tailwindcss: { config: fileURLToPath(new URL('./tailwind.config.cjs', import.meta.url)) },
    autoprefixer: {},
  },
};
