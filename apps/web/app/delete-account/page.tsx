// رابط حذف الحساب لمتجر Google Play (D177): يحوّل إلى قسم «طلب حذف الحساب» في سياسة الخصوصية العامة.
import { redirect } from 'next/navigation';

export default function DeleteAccountPage() {
  redirect('/privacy#delete-account');
}
