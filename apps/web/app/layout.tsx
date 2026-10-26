import type { Metadata, Viewport } from 'next';
import { Amiri, Cairo } from 'next/font/google';
import './globals.css';

// الواجهة: Cairo (خط واضح للقوائم والجداول والنماذج). العناوين المميزة والترحيب: Amiri (نسخ عربي تقليدي يناسب هوية القرآن).
const ui = Cairo({
  subsets: ['arabic', 'latin'],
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
