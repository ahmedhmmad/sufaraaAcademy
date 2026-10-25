import { AuthShell } from '@/components/AuthShell';
import { LoginForm } from './LoginForm';

export default function LoginPage() {
  return (
    <AuthShell title="تسجيل الدخول" subtitle="أكاديمية سفراء القرآن">
      <LoginForm />
    </AuthShell>
  );
}
