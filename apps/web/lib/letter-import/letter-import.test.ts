// spec/85: استيراد Word وExcel وCSV وPDF إلى نص الكتاب. الملفات تُبنى في الاختبار نفسه (لا ملفات ثنائية في المستودع).
import ExcelJS from 'exceljs';
import JSZip from 'jszip';
import { describe, expect, it } from 'vitest';
import { LETTER_LIMITS, letterBodyHtml, letterBodyText, parseLetterBody } from '@/lib/letters';
import { constantCols, defaultChoice, finalizeImport, splitText } from './finalize';
import { detectKind, importFile } from './index';
import { toBlocks, toLines } from './pdf';
import { cleanText, ImportError } from './types';
import { fmtNum, parseCsv } from './xlsx';
import { parseXml } from './xml';

const W = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"';
const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');

const run = (t: string, rpr = '') => `<w:r>${rpr ? `<w:rPr>${rpr}</w:rPr>` : ''}<w:t xml:space="preserve">${t}</w:t></w:r>`;
const para = (inner: string, ppr = '') => `<w:p>${ppr ? `<w:pPr>${ppr}</w:pPr>` : ''}${inner}</w:p>`;

async function docx(body: string, extra: (z: JSZip) => void = () => {}): Promise<Buffer> {
  const z = new JSZip();
  z.file('[Content_Types].xml', '<?xml version="1.0"?><Types/>');
  z.file('word/document.xml', `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document ${W}><w:body>${body}<w:sectPr/></w:body></w:document>`);
  z.file(
    'word/styles.xml',
    `<w:styles ${W}><w:style w:type="paragraph" w:styleId="1"><w:name w:val="heading 1"/></w:style><w:style w:type="paragraph" w:styleId="Normal"><w:name w:val="Normal"/></w:style></w:styles>`,
  );
  z.file(
    'word/numbering.xml',
    `<w:numbering ${W}><w:abstractNum w:abstractNumId="0"><w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/></w:lvl></w:abstractNum><w:abstractNum w:abstractNumId="1"><w:lvl w:ilvl="0"><w:numFmt w:val="decimal"/></w:lvl></w:abstractNum><w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num><w:num w:numId="2"><w:abstractNumId w:val="1"/></w:num></w:numbering>`,
  );
  z.file(
    'word/_rels/document.xml.rels',
    `<Relationships><Relationship Id="rId9" Target="media/image1.png"/><Relationship Id="rId10" Target="media/image2.emf"/><Relationship Id="rId11" Target="http://evil.example/x.png" TargetMode="External"/></Relationships>`,
  );
  z.file('word/media/image1.png', PNG);
  z.file('word/media/image2.emf', Buffer.from('xx'));
  extra(z);
  return z.generateAsync({ type: 'nodebuffer' });
}

/** PDF نصي بسيط بخط Helvetica: كل سطر بموضعه العمودي */
function pdf(pages: { y: number; t: string }[][]): Buffer {
  const objs: string[] = ['<< /Type /Catalog /Pages 2 0 R >>', ''];
  const kids: number[] = [];
  const fontId = 3;
  objs.push('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  for (const lines of pages) {
    const content = lines.map((l) => `BT /F1 12 Tf 72 ${l.y} Td (${l.t}) Tj ET`).join('\n');
    objs.push(`<< /Length ${content.length} >>\nstream\n${content}\nendstream`);
    const cid = objs.length;
    objs.push(`<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents ${cid} 0 R /Resources << /Font << /F1 ${fontId} 0 R >> >> >>`);
    kids.push(objs.length);
  }
  objs[1] = `<< /Type /Pages /Kids [${kids.map((k) => `${k} 0 R`).join(' ')}] /Count ${kids.length} >>`;
  let s = '%PDF-1.4\n';
  const off: number[] = [];
  objs.forEach((o, i) => {
    off.push(s.length);
    s += `${i + 1} 0 obj\n${o}\nendobj\n`;
  });
  const x = s.length;
  s += `xref\n0 ${objs.length + 1}\n0000000000 65535 f \n${off.map((o) => `${String(o).padStart(10, '0')} 00000 n \n`).join('')}trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n${x}\n%%EOF`;
  return Buffer.from(s, 'latin1');
}

describe('Word (.docx)', () => {
  it('العنوان والعريض والتسطير والتوسيط والقوائم والجدول المدمج والصورة', async () => {
    const buf = await docx(
      [
        para(run('تعميم بشأن الدوام'), '<w:pStyle w:val="1"/>'),
        para(run('نص ') + run('عريض', '<w:b/>') + run(' و') + run('مسطّر', '<w:u w:val="single"/>') + run(' وعادي')),
        para(run('بسم الله', '<w:bCs/>') + run(' الرحمن الرحيم'), '<w:jc w:val="center"/>'),
        para(run('بند نقطي'), '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr>'),
        para(run('بند مرقم'), '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="2"/></w:numPr>'),
        para(run('ملاحظة مهمة', '<w:b/>')),
        para(run('أ|ب ______ **x**')),
        `<w:tbl><w:tr><w:tc><w:p>${run('الاسم')}</w:p></w:tc><w:tc><w:tcPr><w:gridSpan w:val="2"/></w:tcPr><w:p>${run('المركز')}</w:p></w:tc></w:tr>` +
          `<w:tr><w:tc><w:tcPr><w:vMerge w:val="restart"/></w:tcPr><w:p>${run('أحمد')}</w:p></w:tc><w:tc><w:p>${run('الرمال')}</w:p></w:tc><w:tc><w:p>${run('غزة')}</w:p></w:tc></w:tr>` +
          `<w:tr><w:tc><w:tcPr><w:vMerge/></w:tcPr><w:p/></w:tc><w:tc><w:p>${run('الدرج')}</w:p></w:tc><w:tc><w:p/></w:tc></w:tr></w:tbl>`,
        para(`<w:r><w:drawing><a:graphic><a:blip r:embed="rId9"/></a:graphic></w:drawing></w:r>`),
        para(`<w:r><w:drawing><a:blip r:embed="rId10"/></w:drawing></w:r>`),
        para(`<w:r><w:drawing><a:blip r:embed="rId11"/></w:drawing></w:r>`),
        para(`<w:del><w:r><w:delText>محذوف</w:delText></w:r></w:del>` + run('سطر1') + '<w:r><w:br/></w:r>' + run('سطر2')),
      ].join(''),
    );
    const r = await importFile(buf, 'x.docx');
    expect(r.kind).toBe('docx');
    expect(r.blocks).toEqual([
      { t: 'h', x: 'تعميم بشأن الدوام' },
      { t: 'p', x: 'نص **عريض** و__مسطّر__ وعادي' },
      { t: 'p', x: '**بسم الله** الرحمن الرحيم', align: 'center' },
      { t: 'ul', x: 'بند نقطي' },
      { t: 'li', x: 'بند مرقم' },
      { t: 'h', x: 'ملاحظة مهمة' },
      { t: 'p', x: 'أ｜ب …… *x*' },
      { t: 'tbl', rows: [['الاسم', 'المركز', ''], ['أحمد', 'الرمال', 'غزة'], ['', 'الدرج', '']] },
      { t: 'img', k: 1 },
      { t: 'p', x: 'سطر1' },
      { t: 'p', x: 'سطر2' },
    ]);
    expect(r.images).toHaveLength(1);
    expect(r.images[0]).toMatchObject({ k: 1, ext: 'png', mime: 'image/png' });
    expect(Buffer.from(r.images[0]!.data, 'base64').equals(PNG)).toBe(true);
    expect(r.warnings.join(' ')).toContain('صيغة غير مدعومة');
  });

  it('سطر عنوان مدمج فوق جدول Word يصير عنوانه', async () => {
    const cell = (t: string, span = 1) => `<w:tc>${span > 1 ? `<w:tcPr><w:gridSpan w:val="${span}"/></w:tcPr>` : ''}<w:p>${run(t)}</w:p></w:tc>`;
    const r = await importFile(
      await docx(`<w:tbl><w:tr>${cell('كشف العاملين', 2)}</w:tr><w:tr>${cell('الاسم')}${cell('المركز')}</w:tr><w:tr>${cell('أحمد')}${cell('أ')}</w:tr></w:tbl>`),
      'x.docx',
    );
    expect(r.blocks).toEqual([{ t: 'tbl', title: 'كشف العاملين', heading: true, rows: [['الاسم', 'المركز'], ['أحمد', 'أ']] }]);
  });

  it('نص فيه HTML يبقى نصاً مهرَّباً حتى الرسم', async () => {
    const r = await importFile(await docx(para(run('&lt;script&gt;alert(1)&lt;/script&gt;'))), 'x.docx');
    const blocks = parseLetterBody(letterBodyText(finalizeImport(r.blocks, new Map(), new Map()).blocks));
    expect(letterBodyHtml(blocks)).toBe('<p>&lt;script&gt;alert(1)&lt;/script&gt;</p>');
  });
});

describe('Excel (.xlsx) وCSV', () => {
  it('ورقتان: القيم كما تظهر، والمخفي والفارغ يُحذف، والمعادلة بنتيجتها', async () => {
    const wb = new ExcelJS.Workbook();
    const a = wb.addWorksheet('الطلاب');
    a.addRow([]);
    a.addRow(['', 'الاسم', 'سري', 'التاريخ', 'النسبة', 'المبلغ', 'المجموع']);
    a.addRow(['', 'أحمد', 'x', new Date(Date.UTC(2026, 10, 18)), 0.875, 1234.5, { formula: 'F3*2', result: 2469 }]);
    a.getColumn(3).hidden = true;
    a.getCell('E3').numFmt = '0.0%';
    a.getCell('F3').numFmt = '#,##0.00';
    a.getCell('D3').numFmt = 'dd/mm/yyyy';
    a.addRow(['', 'مخفي']).hidden = true;
    const b = wb.addWorksheet('المراكز');
    b.addRow(['المركز', 'العدد']);
    b.addRow(['الرمال', 12]);
    b.mergeCells('A3:B3');
    b.getCell('A3').value = 'المجموع';
    wb.addWorksheet('مخفية', { state: 'hidden' }).addRow(['لا']);
    const buf = Buffer.from(await wb.xlsx.writeBuffer());
    const r = await importFile(buf, 'x.xlsx');
    expect(r.kind).toBe('xlsx');
    expect(r.blocks).toEqual([
      { t: 'tbl', title: 'الطلاب', heading: true, rows: [['الاسم', 'التاريخ', 'النسبة', 'المبلغ', 'المجموع'], ['أحمد', '18/11/2026', '87.5%', '1,234.50', '2469']] },
      { t: 'tbl', title: 'المراكز', heading: true, rows: [['المركز', 'العدد'], ['الرمال', '12'], ['المجموع', '']] },
    ]);
  });

  // ملاحظة المالك 2026-11-28 («رواتب مراكز غزة»): عدة جداول في ورقة واحدة، لكل منها عنوان مدمج على عرضه
  // ثم رؤوس عريضة ثم البيانات ثم سطر مجموع بخلية واحدة وأسطر فارغة، وفي آخرها جدول إجمالي صغير
  it('ورقة فيها عدة جداول: العنوان فوق جدوله، والرؤوس رأسه، والمجموع يبقى فيه', async () => {
    const wb = new ExcelJS.Workbook();
    const ws = wb.addWorksheet('ورقة1');
    const head = ['اسم المركز', 'القسم', 'الاسم', 'هوية', 'المكافأة'];
    const block = (title: string, center: string, people: string[], total: number) => {
      const t = ws.addRow([title]);
      ws.mergeCells(t.number, 1, t.number, 5);
      t.getCell(1).font = { bold: true };
      const h = ws.addRow(head);
      h.eachCell((c) => (c.font = { bold: true }));
      people.forEach((p, i) => ws.addRow([center, 'قسم التحفيظ', p, `‏‪40000000${i}‬‏`, 300]));
      ws.addRow([center, 'عام', 'إكرام للمركز', null, 50]);
      ws.addRow([null, null, null, null, total]).getCell(5).font = { bold: true };
      ws.addRow([]);
    };
    block('كشف العاملين بمركز أ', 'مركز أ', ['ب', 'ج'], 650);
    block('كشف العاملين بمركز د', 'مركز د', ['هـ'], 350);
    ws.addRow([]);
    const s = ws.addRow([null, 'إجمالي الرواتب']);
    ws.mergeCells(s.number, 2, s.number, 3);
    ws.addRow([null, 'المركز', 'الإجمالي']);
    ws.addRow([null, 'مركز أ', 650]);
    ws.addRow([null, 'المجموع', 1000]);
    const r = await importFile(Buffer.from(await wb.xlsx.writeBuffer()), 'x.xlsx');
    expect(r.blocks).toEqual([
      {
        t: 'tbl',
        title: 'كشف العاملين بمركز أ',
        heading: true,
        rows: [head, ['مركز أ', 'قسم التحفيظ', 'ب', '400000000', '300'], ['مركز أ', 'قسم التحفيظ', 'ج', '400000001', '300'], ['مركز أ', 'عام', 'إكرام للمركز', '', '50'], ['', '', '', '', '650']],
      },
      { t: 'tbl', title: 'كشف العاملين بمركز د', heading: true, rows: [head, ['مركز د', 'قسم التحفيظ', 'هـ', '400000000', '300'], ['مركز د', 'عام', 'إكرام للمركز', '', '50'], ['', '', '', '', '350']] },
      { t: 'tbl', title: 'إجمالي الرواتب', heading: true, rows: [['المركز', 'الإجمالي'], ['مركز أ', '650'], ['المجموع', '1000']] },
    ]);
  });

  it('رأس مكرر بلا عنوان يبدأ جدولاً جديداً، والسطر الفارغ داخل الجدول لا يقسمه', async () => {
    const csv = 'الاسم,المركز\nأحمد,أ\n\nمحمد,أ\nالاسم,المركز\nعلي,ب\n';
    const r = await importFile(Buffer.from(csv, 'utf8'), 'x.csv');
    expect(r.blocks).toEqual([
      { t: 'tbl', rows: [['الاسم', 'المركز'], ['أحمد', 'أ'], ['محمد', 'أ']] },
      { t: 'tbl', rows: [['الاسم', 'المركز'], ['علي', 'ب']] },
    ]);
  });

  it('عمود واحد يبقى جدولاً لا عناوين', async () => {
    const r = await importFile(Buffer.from('الأسماء\nأحمد\nمحمد\n', 'utf8'), 'x.csv');
    expect(r.blocks).toEqual([{ t: 'tbl', rows: [['الأسماء'], ['أحمد'], ['محمد']] }]);
  });

  it('تنسيق الأرقام', () => {
    expect(fmtNum(0.1 + 0.2, 'General')).toBe('0.3');
    expect(fmtNum(5, '0%')).toBe('500%');
    expect(fmtNum(1234567, '#,##0')).toBe('1,234,567');
    expect(fmtNum(2.5, '"₪"0.00')).toBe('2.50');
  });

  it('CSV بالعربية بعلامات اقتباس وفاصل منقوطة وBOM', async () => {
    expect(parseCsv('a;"b;c"\n"x ""y""";z')).toEqual([['a', 'b;c'], ['x "y"', 'z']]);
    const r = await importFile(Buffer.from('﻿الاسم,المركز\r\nأحمد,الرمال\r\n,\r\n', 'utf8'), 'x.csv');
    expect(r.blocks).toEqual([{ t: 'tbl', rows: [['الاسم', 'المركز'], ['أحمد', 'الرمال']] }]);
  });
});

describe('PDF', () => {
  it('الأسطر فقرات بالمسافات، والترويسة المكررة وأرقام الصفحات تُحذف', async () => {
    const page = (n: number) => [
      { y: 760, t: 'Academy Header' },
      { y: 700, t: `First line of page ${n} continues` },
      { y: 686, t: `on the next line ${n}.` },
      { y: 640, t: `New paragraph ${n}` },
      { y: 40, t: String(n) },
    ];
    const r = await importFile(pdf([page(1), page(2), page(3)]), 'x.pdf');
    expect(r.kind).toBe('pdf');
    expect(r.blocks.slice(0, 2)).toEqual([
      { t: 'p', x: 'First line of page 1 continues on the next line 1.' },
      { t: 'p', x: 'New paragraph 1' },
    ]);
    expect(r.blocks).toHaveLength(6);
    expect(r.warnings[0]).toContain('تقريبي');
  });

  it('PDF بلا نص يُبلَّغ به', async () => {
    const r = await importFile(pdf([[]]), 'scan.pdf');
    expect(r.blocks).toEqual([]);
    expect(r.warnings[0]).toContain('لا نص');
  });

  it('السطر العربي من اليمين لليسار، وأشكال الحروف المعروضة تُطبَّع', () => {
    const lines = toLines([
      { str: 'العالم', x: 100, y: 500, w: 40, h: 12 },
      { str: 'مرحبا', x: 150, y: 500, w: 35, h: 12 },
      { str: 'ﻻ', x: 150, y: 480, w: 10, h: 12 },
    ]);
    expect(lines.map((l) => l.text)).toEqual(['مرحبا العالم', 'لا']);
    expect(toBlocks([lines])).toEqual([{ t: 'p', x: 'مرحبا العالم لا' }]);
  });
});

describe('نوع الملف والأمان', () => {
  it('النوع من المحتوى لا من الامتداد', async () => {
    await expect(detectKind(Buffer.from('%PDF-1.4 ...'), 'x.docx')).resolves.toBe('pdf');
    await expect(detectKind(Buffer.from([0xd0, 0xcf, 0x11, 0xe0, 0, 0]), 'old.doc')).rejects.toThrow('صيغة قديمة');
    await expect(detectKind(Buffer.from('MZ\0\0binary'), 'x.csv')).rejects.toBeInstanceOf(ImportError);
    const zip = await new JSZip().file('a.txt', 'x').generateAsync({ type: 'nodebuffer' });
    await expect(detectKind(zip, 'x.docx')).rejects.toThrow('المدعومة');
  });

  it('ملف يكبر جداً بعد فك ضغطه مرفوض (zip bomb)', async () => {
    const z = new JSZip().file('word/document.xml', 'a'.repeat(101 * 1024 * 1024));
    const bomb = await z.generateAsync({ type: 'nodebuffer', compression: 'DEFLATE' });
    await expect(importFile(bomb, 'x.docx')).rejects.toThrow('بعد فك ضغطه');
  }, 30_000);

  it('XML: الكيانات الخارجية لا تُفك', () => {
    const x = parseXml('<!DOCTYPE x [<!ENTITY e SYSTEM "file:///etc/passwd">]><w:t>&e;&amp;&#1576;</w:t>');
    expect(x.c[0]!.c[0]!.t).toBe('&e;&ب');
  });

  it('تنظيف النص', () => {
    expect(cleanText('a|b\u0007 __x__ ** \n c')).toBe('a｜b ……x…… * c');
  });
});

describe('الاختيار والحدود', () => {
  const wide = [Array.from({ length: 20 }, (_, i) => `ع${i + 1}`), Array.from({ length: 20 }, (_, i) => String(i + 1))];

  it('الأعمدة المختارة فقط، والجدول المستبعد لا يُدرج، والصورة برقمها في الكتاب', () => {
    const out = finalizeImport(
      [{ t: 'p', x: 'مقدمة' }, { t: 'tbl', rows: wide, title: 'ورقة', heading: true }, { t: 'tbl', rows: [['x'], ['y']] }, { t: 'img', k: 1 }, { t: 'img', k: 2 }],
      new Map([
        [1, { include: true, cols: [19, 0, 5] }],
        [2, { include: false, cols: [0] }],
      ]),
      new Map([[1, 7]]),
    );
    expect(out.blocks).toEqual([
      { t: 'p', x: 'مقدمة' },
      { t: 'h', x: 'ورقة' },
      { t: 'tbl', rows: [['ع1', 'ع6', 'ع20'], ['1', '6', '20']] },
      { t: 'img', n: 7 },
    ]);
  });

  it('الافتراضي أول 15 عموداً، والجدول الطويل يُقسَّم برأسه، والخلية الطويلة تُقتطع، و«-» لا يصير فاصلاً', () => {
    const rows = [['الاسم', 'ملاحظة'], ...Array.from({ length: 650 }, (_, i) => [`ط${i}`, i === 0 ? 'خ'.repeat(600) : '-'])];
    const out = finalizeImport([{ t: 'tbl', rows: wide }, { t: 'tbl', rows }], new Map(), new Map());
    expect((out.blocks[0] as { rows: string[][] }).rows[0]).toHaveLength(15);
    const parts = out.blocks.slice(1) as { rows: string[][] }[];
    expect(parts.map((p) => p.rows.length)).toEqual([300, 300, 53]);
    expect(parts.every((p) => p.rows[0]![0] === 'الاسم')).toBe(true);
    expect(parts[0]!.rows[1]![1]).toHaveLength(LETTER_LIMITS.cell);
    expect(parts[0]!.rows[2]![1]).toBe('—');
    expect(out.warnings.join(' ')).toContain('قُسِّم');
    // الجداول المتتالية تبقى منفصلة بعد تحويلها نصاً وقراءتها
    const back = parseLetterBody(letterBodyText(out.blocks));
    expect(back.map((b) => (b.t === 'tbl' ? b.rows.length : 0))).toEqual([2, 300, 300, 53]);
    expect(back[2]).toEqual(parts[1]);
  });

  it('الفقرة الطويلة تُقسَّم، والنص فوق حد الكتاب يُقتطع بتنبيه', () => {
    const long = 'كلمة '.repeat(1500).trim();
    expect(splitText(long).every((x) => x.length <= LETTER_LIMITS.text)).toBe(true);
    expect(splitText(long).join(' ')).toBe(long);
    const many = Array.from({ length: 10 }, (_, i) => ({ t: 'p' as const, x: `ف${i}` }));
    const out = finalizeImport(many, new Map(), new Map(), 4);
    expect(out.blocks).toHaveLength(4);
    expect(out.warnings.join(' ')).toContain('حد الكتاب');
  });
});

describe('العمود المكرر الذي يذكره العنوان (ملاحظة المالك 2026-11-28)', () => {
  const rows = [
    ['اسم المركز', 'الاسم', 'النظام', 'المكافأة'],
    ['فاطمة أم الدرداء (نساء)', 'أ', 'شهريًا', '800'],
    ['فاطمة أم الدرداء (نساء)', 'ب', 'شهريًا', '600'],
    ['', '', '', '1400'],
  ];
  const title = 'كشف العاملين بمركز فاطمة أم الدرداء للنساء';
  it('اسم المركز يُخفى افتراضياً، و«النظام» المتكرر يبقى (معلومة لا يذكرها العنوان)، وسطر المجموع الفارغ لا يمنع', () => {
    expect(constantCols(rows, title)).toEqual([0]);
    expect(defaultChoice(rows, title).cols).toEqual([1, 2, 3]);
  });
  it('بلا عنوان أو بصف بيانات واحد: لا يُخفى شيء', () => {
    expect(defaultChoice(rows).cols).toEqual([0, 1, 2, 3]);
    expect(constantCols(rows.slice(0, 2), title)).toEqual([]);
  });
});
