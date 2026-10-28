import type { Metadata, Viewport } from 'next';
import { Tajawal } from 'next/font/google';
import './globals.css';

// الواجهة: Tajawal وحده (خط واحد بثلاثة أوزان: أسرع تحميلاً من إضافة خط للعناوين).
const ui = Tajawal({
  subsets: ['arabic', 'latin'],
  weight: ['400', '700', '800'],
  variable: '--font-ui',
  display: 'swap',
});

export const metadata: Metadata = {
  title: { default: 'أكاديمية سفراء القرآن', template: '%s | أكاديمية سفراء القرآن' },
  description: 'نظام إدارة أكاديمية سفراء القرآن',
  icons: { icon: '/logo-96.webp' },
};

export const viewport: Viewport = { width: 'device-width', initialScale: 1, themeColor: '#fbfaf6' };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="ar" dir="rtl" className={ui.variable}>
      <body className="font-sans">{children}</body>
    </html>
  );
}
