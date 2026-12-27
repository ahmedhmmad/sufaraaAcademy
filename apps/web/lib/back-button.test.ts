import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

// زر «رجوع» (components/BackButton.tsx) يحذف آخر جزء من العنوان إن لم تعلن الصفحة مستواها الأعلى،
// فكل صفحة ليس فوقها صفحة يجب أن تعلنه (SetUp أو EntityHero) وإلا فتح الزر صفحة 404.
const root = join(dirname(fileURLToPath(import.meta.url)), '../app/(app)');
const pages = (readdirSync(root, { recursive: true }) as string[])
  .filter((f) => /(^|[\\/])page\.tsx$/.test(f))
  .map((f) => join(root, f));
const routeOf = (file: string) =>
  `/${relative(root, dirname(file)).split(/[\\/]/).filter((s) => s && !s.startsWith('(')).join('/')}`;
const routes = new Set(pages.map(routeOf));
// صفحات القائمة الجانبية التي لا يظهر فيها الزر (ROOTS في المكوّن)
const ROOTS = [/^\/sections\/[^/]+$/, /^\/reports\/[^/]+$/];

describe('زر «رجوع» لا يفتح صفحة غير موجودة', () => {
  it('كل صفحة ليس فوقها صفحة تعلن مستواها الأعلى', () => {
    const broken = pages
      .filter((file) => {
        const route = routeOf(file);
        const parts = route.split('/').filter(Boolean);
        if (parts.length < 2 || ROOTS.some((r) => r.test(route))) return false;
        return !routes.has(`/${parts.slice(0, -1).join('/')}`) && !/<(SetUp|EntityHero)\b/.test(readFileSync(file, 'utf8'));
      })
      .map(routeOf);
    expect(broken).toEqual([]);
  });
});
