import type { NextConfig } from 'next';
import { landingHosts } from './lib/landing-host';

const config: NextConfig = {
  // حاوية Docker بلا اعتماد على Vercel (الخطة 2.6): يضبط Dockerfile و CI المتغير NEXT_OUTPUT=standalone.
  // محلياً على ويندوز يفشل التجميع بسبب صلاحية الروابط الرمزية (EPERM)، فلا نفعّله افتراضياً.
  output: process.env.NEXT_OUTPUT === 'standalone' ? 'standalone' : undefined,
  // مولّد الشهادات (Chromium الخفي، D91): يُحمَّل من node_modules وقت التشغيل ويُضمَّن في الحزمة المستقلة
  serverExternalPackages: ['playwright-core', 'pdfjs-dist'],
  poweredByHeader: false,
  // على الـ VPS بلا نطاق إضافي: واجهات Supabase تُخدَم من أصل التطبيق نفسه (بلا CORS ولا شهادة ثانية). تُقرأ وقت البناء.
  async rewrites() {
    const target = process.env.SUPABASE_PROXY_TARGET;
    // صفحة الهبوط (D99): «/» على النطاق الرئيسي تعرض /landing. النطاق يُشتق من PUBLIC_APP_URL وقت البناء.
    const landing = landingHosts(process.env.PUBLIC_APP_URL).map((value) => ({
      source: '/',
      has: [{ type: 'host' as const, value }],
      destination: '/landing',
    }));
    return {
      // الدورة تُخدَم من صفحات الحلقة نفسها (D109)
      beforeFiles: [...landing, { source: '/courses/:path*', destination: '/circles/:path*' }],
      afterFiles: target
        ? [
            { source: '/auth/v1/:path*', destination: `${target}/auth/v1/:path*` },
            { source: '/rest/v1/:path*', destination: `${target}/rest/v1/:path*` },
          ]
        : [],
      fallback: [],
    };
  },
  // D85: الطلبيات عنصر مستقل (كانت تبويب «الاحتياجات» في المراسلات)
  async redirects() {
    return [
      { source: '/learn', destination: '/elrean', permanent: true },
      { source: '/learn/schedule', destination: '/elrean/schedule', permanent: true },
      { source: '/learn/my-courses', destination: '/elrean/my-courses', permanent: true },
      { source: '/correspondence/needs', destination: '/requests', permanent: false },
      { source: '/correspondence/needs/:id', destination: '/requests/:id', permanent: false },
    ];
  },
  reactStrictMode: true,
  async headers() {
    return [
      {
        source: '/reports/export',
        has: [{ type: 'header', key: 'rsc', value: '1' }],
        headers: [{ key: 'X-Accel-Buffering', value: 'no' }],
      },
      {
        source: '/(.*)',
        headers: [
          { key: 'X-Content-Type-Options', value: 'nosniff' },
          { key: 'Referrer-Policy', value: 'strict-origin-when-cross-origin' },
        ],
      },
      // منع التضمين في كل الصفحات، إلا عرض الكتاب داخل صفحة الاطلاع (D131): مساره يرسل SAMEORIGIN بنفسه،
      // واجتماع DENY معه كان يمنع المتصفح من عرضه مضمَّناً (D161 ب-8)
      {
        source: '/:path((?!api/v1/letters/[^/]+/view$).*)',
        headers: [{ key: 'X-Frame-Options', value: 'DENY' }],
      },
    ];
  },
};

export default config;
