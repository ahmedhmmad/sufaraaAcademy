// يجعل فشل استعلام الصفحة ظاهراً (حدّ الخطأ) بدل فراغ صامت (انظر N26).
export async function checkedAll<T extends readonly unknown[] | []>(queries: T): Promise<{ -readonly [K in keyof T]: Awaited<T[K]> }> {
  const results = await Promise.all(queries);
  for (const r of results) {
    const err = (r as { error?: { message: string; code?: string } | null } | null)?.error;
    if (err) throw new Error(`${err.code ?? 'query'}: ${err.message}`);
  }
  return results as { -readonly [K in keyof T]: Awaited<T[K]> };
}
