import type { NextConfig } from 'next';

const config: NextConfig = {
  // حاوية Docker بلا اعتماد على Vercel (الخطة 2.6): يضبط Dockerfile و CI المتغير NEXT_OUTPUT=standalone.
  // محلياً على ويندوز يفشل التجميع بسبب صلاحية الروابط الرمزية (EPERM)، فلا نفعّله افتراضياً.
  output: process.env.NEXT_OUTPUT === 'standalone' ? 'standalone' : undefined,
  poweredByHeader: false,
  reactStrictMode: true,
  async headers() {
    return [
      {
        source: '/(.*)',
        headers: [
          { key: 'X-Content-Type-Options', value: 'nosniff' },
          { key: 'X-Frame-Options', value: 'DENY' },
          { key: 'Referrer-Policy', value: 'strict-origin-when-cross-origin' },
        ],
      },
    ];
  },
};

export default config;
