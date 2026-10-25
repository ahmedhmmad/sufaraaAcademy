import { defineConfig } from 'vitest/config';
import { fileURLToPath } from 'node:url';

// اختبارات التكامل الفعلي: تتسلسل (حالة مشتركة)، وتحتاج Supabase المحلية والويب. تُشغَّل بـ scripts/e2e.sh
export default defineConfig({
  resolve: { alias: { '@': fileURLToPath(new URL('./', import.meta.url)) } },
  test: {
    include: ['e2e/**/*.e2e.test.ts'],
    fileParallelism: false,
    testTimeout: 60_000,
    hookTimeout: 120_000,
  },
});
