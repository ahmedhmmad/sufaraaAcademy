// تقسيم ورقة Excel (أو CSV) إلى جداولها (spec/85، ملاحظة المالك 2026-11-28 على «رواتب مراكز غزة»):
// الورقة الواحدة قد تحمل عدة جداول، لكل منها سطر عنوان (خلية واحدة، مدمجة غالباً على عرض الجدول) ثم سطر رؤوس الأعمدة ثم البيانات،
// وبينها أسطر فارغة أو سطر مجموع. العنوان يصير عنواناً فوق جدوله، وسطر الرؤوس الحقيقي رأسَ الجدول الذهبي.

export interface GridRow {
  cells: string[];
  /** خلية وحيدة مدمجة على عمودين فأكثر (سطر عنوان) */
  span?: boolean;
  /** كل خلاياه غير الفارغة بخط عريض (سطر رؤوس غالباً) */
  bold?: boolean;
}

export interface Section {
  title: string;
  /** أول صف رأس الجدول؛ فارغ = عنوان بلا جدول */
  rows: string[][];
}

const filled = (r: GridRow) => r.cells.filter((c) => c).length;
const key = (cells: string[]) => cells.join('\u0001');

/** يحذف الأعمدة الفارغة تماماً في الجدول */
function trimCols(rows: string[][]): string[][] {
  const width = Math.max(0, ...rows.map((r) => r.length));
  const keep = Array.from({ length: width }, (_, c) => c).filter((c) => rows.some((r) => r[c]));
  return rows.map((r) => keep.map((c) => r[c] ?? ''));
}

export function splitSections(rows: GridRow[]): Section[] {
  const out: Section[] = [];
  let cur: { titles: string[]; header: string[] | null; rows: string[][] } | null = null;
  let blank = false;
  const close = () => {
    if (cur && (cur.header || cur.titles.length)) {
      out.push({ title: cur.titles.join(' — '), rows: cur.header ? trimCols([cur.header, ...cur.rows]) : [] });
    }
    cur = null;
  };
  const next = (i: number) => {
    for (let j = i + 1; j < rows.length; j++) if (filled(rows[j]!)) return rows[j]!;
    return null;
  };

  rows.forEach((r, i) => {
    const n = filled(r);
    if (!n) {
      blank = true;
      return;
    }
    const nx = next(i);
    // سطر عنوان: خلية واحدة يليها سطر رؤوس (خلايا عدة)، قبل أي جدول، أو مدمج، أو بعد فراغ، أو يليه سطر عريض.
    // سطر المجموع (خلية واحدة يليها عنوان أو لا شيء) يبقى في جدوله.
    const title = n === 1 && !!nx && filled(nx) >= 2 && (!cur?.header || !!r.span || blank || !!nx.bold);
    if (title) {
      if (cur?.header) close();
      cur ??= { titles: [], header: null, rows: [] };
      cur.titles.push(r.cells.find((c) => c)!);
    } else if (!cur?.header) {
      cur ??= { titles: [], header: null, rows: [] };
      cur.header = r.cells;
    } else if (key(r.cells) === key(cur.header) || (blank && !!r.bold && n >= 2)) {
      // سطر رؤوس مكرر، أو سطر عريض بعد فراغ: جدول جديد بلا عنوان
      close();
      cur = { titles: [], header: r.cells, rows: [] };
    } else cur.rows.push(r.cells);
    blank = false;
  });
  close();
  return out;
}
