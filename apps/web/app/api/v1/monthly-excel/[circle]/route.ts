// Excel التقرير الشهري لتطبيق المعلم (D162): المسار نفسه الذي يصدّره الويب، تحت /api/v1 لأن الوسيط يحوّل مسارات الصفحات بلا كوكي.
//   GET /api/v1/monthly-excel/<circle>?m=2026-10   (توكن التطبيق أو كوكي الويب)
export { GET } from '../../../../(app)/reports/export/[circle]/excel/route';
