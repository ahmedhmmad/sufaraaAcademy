// صفحات القائمة الجانبية وتبويباتها وإن كان عنوانها من جزأين: لا يظهر فيها زر «رجوع»
// (أقسام الحلقات، والتقارير، وأقسام «الأرشيف» تحت /correspondence وليست تحت «المراسلات»)
export const BACK_ROOTS = [/^\/sections\/[^/]+$/, /^\/reports\/[^/]+$/, /^\/correspondence\/(minutes|circulars|whatsapp)$/];
