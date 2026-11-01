'use client';

import { useState } from 'react';
import { btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** رأي الطالب في الدورة: تقييم من 1 إلى 5 وتعليق اختياري، مرة واحدة */
export function FeedbackForm({ courseId }: { courseId: string }) {
  const { busy, error, ready, run } = useAction();
  const [rating, setRating] = useState(0);
  const [comment, setComment] = useState('');
  return (
    <div className="space-y-2">
      <p className="text-sm font-bold text-navy">ما رأيك في الدورة؟</p>
      <div className="flex gap-1" role="radiogroup" aria-label="التقييم">
        {[1, 2, 3, 4, 5].map((n) => (
          <button
            key={n}
            type="button"
            role="radio"
            aria-checked={rating === n}
            aria-label={`${n} من 5`}
            onClick={() => setRating(n)}
            className={`text-2xl ${n <= rating ? 'text-gold' : 'text-line'}`}
          >
            ★
          </button>
        ))}
      </div>
      <input value={comment} onChange={(e) => setComment(e.target.value)} maxLength={2000} placeholder="تعليق (اختياري)" aria-label="تعليق" className={`${inputCls} w-full`} />
      <button type="button" className={btnPrimary} disabled={busy || !ready || rating === 0} onClick={() => run(() => rpc('submit_course_feedback', { p_course: courseId, p_rating: rating, p_comment: comment }))}>
        إرسال الرأي
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
