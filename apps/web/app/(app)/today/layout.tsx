import { Suspense, type ReactNode } from 'react';
import { RefreshOnSwitch } from './RefreshOnSwitch';

export default function TodayLayout({ children }: { children: ReactNode }) {
  return <><Suspense><RefreshOnSwitch /></Suspense>{children}</>;
}
