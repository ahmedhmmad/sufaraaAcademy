import type { Metadata, Viewport } from 'next';
import { Amiri, Tajawal } from 'next/font/google';
import './globals.css';

// الواجهة: Tajawal (الخط الرئيسي وفق نظام التصميم). العناوين الاحتفالية والترحيب: Amiri.
const ui = Tajawal({
  subsets: ['arabic', 'latin'],
  weight: ['400', '500', '700', '800'],
  variable: '--font-ui',
  display: 'swap',
});
const display = Amiri({
  subsets: ['arabic', 'latin'],
  weight: ['400', '700'],
  variable: '--font-display',
  display: 'swap',
});

export const metadata: Metadata = {
  title: { default: 'أكاديمية سفراء القرآن', template: '%s | أكاديمية سفراء القرآن' },
  description: 'نظام إدارة أكاديمية سفراء القرآن',
  icons: { icon: '/logo.jpg' },
};

export const viewport: Viewport = { width: 'device-width', initialScale: 1, themeColor: '#0f2352' };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="ar" dir="rtl" className={`${ui.variable} ${display.variable}`}>
      <body className="font-sans">{children}</body>
    </html>
  );
}
