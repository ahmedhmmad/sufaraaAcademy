import type { Metadata, Viewport } from 'next';
import { IBM_Plex_Sans_Arabic } from 'next/font/google';
import './globals.css';

const body = IBM_Plex_Sans_Arabic({
  subsets: ['arabic', 'latin'],
  weight: ['400', '500', '700'],
  variable: '--font-body',
  display: 'swap',
});

export const metadata: Metadata = {
  title: 'أكاديمية سفراء القرآن',
  description: 'نظام إدارة أكاديمية سفراء القرآن',
};

export const viewport: Viewport = { width: 'device-width', initialScale: 1, themeColor: '#13284f' };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="ar" dir="rtl" className={body.variable}>
      <body>{children}</body>
    </html>
  );
}
