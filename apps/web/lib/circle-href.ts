/** عنوان صفحة الحلقة أو الدورة (D109): الدورة /courses/<id> والحلقة /circles/<id>. `sub` مثل «/day» أو «/evaluation». */
export function circleHref(c: { id: string; type?: string | null }, sub = ''): string {
  return `${c.type === 'course' ? '/courses' : '/circles'}/${c.id}${sub}`;
}
