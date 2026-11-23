'use client';

import { Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

type Tone = 'neutral' | 'ok' | 'bad';
interface Option { value: string; label: string; tone: Tone; disabled?: boolean; title?: string }

const TONE_ON: Record<Tone, string> = {
  neutral: 'bg-navy text-white',
  ok: 'bg-ok-bg text-ok-fg ring-1 ring-inset ring-ok-bd',
  bad: 'bg-bad-bg text-bad-fg ring-1 ring-inset ring-bad-bd',
};

/** أزرار حالة متجاورة (افتراضي / ممنوحة / مسحوبة…)، تحفظ فور الضغط */
function StateButtons({ current, options, onPick, label }: { current: string; options: Option[]; onPick: (v: string) => Promise<unknown>; label: string }) {
  const { busy, error, ready, run } = useAction();
  return (
    <div className="flex flex-col items-start gap-1">
      <div role="radiogroup" aria-label={label} className="inline-flex overflow-hidden rounded-lg border border-line bg-white text-xs font-bold">
        {options.map((o) => {
          const on = o.value === current;
          return (
            <button
              key={o.value}
              type="button"
              role="radio"
              aria-checked={on}
              title={o.title}
              disabled={busy || !ready || o.disabled || on}
              onClick={() => run(() => onPick(o.value) as never)}
              className={`px-2.5 py-1.5 transition disabled:cursor-default ${on ? TONE_ON[o.tone] : o.disabled ? 'text-ink-muted/50' : 'text-navy hover:bg-navy-50'}`}
            >
              {o.label}
            </button>
          );
        })}
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

/** صلاحية دور: كما في المصفوفة، أو ممنوحة، أو مسحوبة */
export function RolePermControl({ role, perm, state, base, label, teacherLocked }: { role: string; perm: string; state: 'default' | 'grant' | 'revoke'; base: boolean; label: string; teacherLocked: boolean }) {
  const options: Option[] = [
    { value: 'default', label: base ? 'افتراضي (ممنوحة)' : 'افتراضي (غير ممنوحة)', tone: 'neutral' },
    base ? { value: 'revoke', label: 'سحب', tone: 'bad' } : { value: 'grant', label: 'منح', tone: 'ok', disabled: teacherLocked, title: teacherLocked ? 'تُمنح لمعلم بعينه من تبويب المستخدمين' : undefined },
  ];
  return <StateButtons label={label} current={state} options={options} onPick={(v) => rpc('set_role_permission', { p_role: role, p_perm: perm, p_state: v })} />;
}

/** ظهور شاشة لدور */
export function RoleScreenControl({ role, screen, hidden, label }: { role: string; screen: string; hidden: boolean; label: string }) {
  return (
    <StateButtons
      label={label}
      current={hidden ? 'hide' : 'show'}
      options={[{ value: 'show', label: 'ظاهرة', tone: 'ok' }, { value: 'hide', label: 'مخفية', tone: 'bad' }]}
      onPick={(v) => rpc('set_role_screen', { p_role: role, p_screen: screen, p_hidden: v === 'hide' })}
    />
  );
}

/** شاشة لمستخدم بعينه: كما في أدواره، أو إظهار، أو إخفاء */
export function UserScreenControl({ user, screen, state, label }: { user: string; screen: string; state: 'default' | 'show' | 'hide'; label: string }) {
  return (
    <StateButtons
      label={label}
      current={state}
      options={[{ value: 'default', label: 'كأدواره', tone: 'neutral' }, { value: 'show', label: 'إظهار', tone: 'ok' }, { value: 'hide', label: 'إخفاء', tone: 'bad' }]}
      onPick={(v) => rpc('set_user_screen', { p_user: user, p_screen: screen, p_state: v })}
    />
  );
}

/** صلاحية لمستخدم بعينه: كأدواره، أو منحة فردية، أو سحب */
export function UserPermControl({ user, perm, state, label }: { user: string; perm: string; state: 'default' | 'grant' | 'deny'; label: string }) {
  return (
    <StateButtons
      label={label}
      current={state}
      options={[{ value: 'default', label: 'كأدواره', tone: 'neutral' }, { value: 'grant', label: 'منح', tone: 'ok' }, { value: 'deny', label: 'سحب', tone: 'bad' }]}
      onPick={(v) => rpc('set_user_permission', { p_user: user, p_perm: perm, p_state: v })}
    />
  );
}
