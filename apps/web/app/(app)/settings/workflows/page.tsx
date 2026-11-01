import { Badge, Card, Notice, PageHeader } from '@/components/ui';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { RequestTypesEditor, WorkflowEditor, type Definition } from './WorkflowForms';

/** مسارات الاعتماد (workflows.manage، للمدير) وأنواع الطلبيات (المدير والسكرتير). spec/20 7د و7ز، D83 */
export default async function WorkflowsPage() {
  const { supabase, me } = await requireSession();
  const manageFlows = can(me, 'workflows.manage');
  const { data: manageTypes } = await supabase.rpc('can_manage_request_types');
  if (!manageFlows && manageTypes !== true) {
    return (
      <>
        <PageHeader title="مسارات الاعتماد" />
        <Notice kind="error">هذه الصفحة للإدارة (المدير والمشرف العام والسكرتير).</Notice>
      </>
    );
  }
  const [defs, { data: types }] = await Promise.all([
    manageFlows ? supabase.rpc('list_workflow_definitions', { p_entity_type: 'request' }) : Promise.resolve({ data: [], error: null }),
    supabase.from('request_types').select('id, name, has_financial_value, active').order('name'),
  ]);
  if (defs.error) throw new Error(defs.error.message);
  const list = (defs.data ?? []) as Definition[];

  return (
    <>
      <PageHeader title="مسارات الاعتماد" subtitle="من يعتمد الطلبيات وبأي ترتيب، وأنواع الطلبيات" />
      <div className="space-y-5">
        {manageFlows ? (
          <>
            <Notice kind="info">
              تعديل المسار يسري على الطلبيات المرسلة بعده فقط؛ الجارية تكمل بخطواتها التي بدأت بها. وإن لم يوجد معتمِد مؤهل لخطوة تُصعَّد إلى المشرف العام.
              ولا يعتمد صاحب الطلب طلبه، ولا يعتمد الشخص نفسه خطوتين إلا إذا سمحت الخطوة بذلك.
            </Notice>
            {list.map((d) => (
              <Card key={d.id} title={d.name} action={<Badge tone={d.active ? 'green' : 'gray'}>{d.active ? `نشط · الأولوية ${d.priority}` : 'موقوف'}</Badge>}>
                <WorkflowEditor initial={d} />
              </Card>
            ))}
            <Card title="مسار جديد للطلبيات">
              <p className="mb-3 text-sm text-ink-muted">مثلاً مسار بخطوة إضافية للطلبيات التي يتجاوز مبلغها حداً معيناً، بأولوية أعلى من المسار العام.</p>
              <WorkflowEditor />
            </Card>
          </>
        ) : null}
        {manageTypes === true ? (
          <Card title="أنواع الطلبيات">
            <RequestTypesEditor types={(types ?? []) as { id: string; name: string; has_financial_value: boolean; active: boolean }[]} />
          </Card>
        ) : null}
      </div>
    </>
  );
}
