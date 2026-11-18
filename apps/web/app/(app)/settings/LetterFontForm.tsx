'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnDanger, btnPrimary, Notice } from '@/components/ui';

/** خط الكتب الرسمية (D124): عادي، وعريض اختياري. بلا خط مرفوع: Times New Roman إن وُجد على الخادم، وإلا Amiri */
export function LetterFontForm({ names }: { names: { regular: string | null; bold: string | null } }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);

  async function send(weight: 400 | 700, file: File | null) {
    setBusy(true);
    setMsg(null);
    try {
      let res: Response;
      if (file) {
        const fd = new FormData();
        fd.set('file', file);
        fd.set('weight', String(weight));
        res = await fetch('/api/v1/settings/letter-font', { method: 'POST', body: fd });
      } else {
        res = await fetch(`/api/v1/settings/letter-font?weight=${weight}`, { method: 'DELETE' });
      }
      const j = (await res.json().catch(() => ({}))) as { message_ar?: string };
      setMsg(res.ok ? { ok: true, text: file ? 'حُفظ الخط، ويُستعمل في الكتب التي تصدر من الآن' : 'أُزيل الخط' } : { ok: false, text: j.message_ar ?? 'تعذّر الحفظ' });
      router.refresh();
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="space-y-3 text-sm">
      <p className="text-ink-muted">
        ارفع ملف الخط (TTF أو OTF أو WOFF2) ليُستعمل في الكتب الرسمية والتعاميم، مثل Times New Roman من جهازك إن كان ترخيصه يسمح بذلك.
        بلا خط مرفوع يُستعمل Times New Roman إن وُجد على الخادم، وإلا Amiri.
      </p>
      {([[400, 'الخط العادي', names.regular], [700, 'الخط العريض (اختياري: للعناوين)', names.bold]] as const).map(([w, label, name]) => (
        <div key={w} className="flex flex-wrap items-center gap-3 rounded-xl border border-line p-3">
          <b className="text-gold-700">{label} :</b>
          <span className="font-bold text-navy" dir="ltr">{name ?? '—'}</span>
          <label className={`${btnPrimary} cursor-pointer`}>
            {name ? 'تغيير' : 'رفع'}
            <input type="file" accept=".ttf,.otf,.woff,.woff2" className="hidden" disabled={busy} onChange={(e) => { const f = e.target.files?.[0]; if (f) void send(w, f); e.target.value = ''; }} />
          </label>
          {name ? <button type="button" className={btnDanger} disabled={busy} onClick={() => void send(w, null)}>إزالة</button> : null}
        </div>
      ))}
      {msg ? <Notice kind={msg.ok ? 'success' : 'error'}>{msg.text}</Notice> : null}
    </div>
  );
}
