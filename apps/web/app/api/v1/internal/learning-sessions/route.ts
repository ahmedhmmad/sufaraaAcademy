import { timingSafeEqual } from 'node:crypto';
import { NextResponse } from 'next/server';
import { siteBase } from '@/lib/letter-message';
import { createAdminClient } from '@/lib/server/admin-client';
import { provisionTeamsMeeting, teamsConfig, type TeamsJob } from '@/lib/server/learning-teams';
import { meetingProvidersConfigured, provisionLearningMeeting, type MeetingJob } from '@/lib/server/learning-meeting';
import { getBatch, sendBatch, sendWhatsConfig } from '@/lib/server/sendwhats';

export const runtime = 'nodejs';
export const maxDuration = 60;

type WhatsAppJob = {
  id: string; phone: string; timezone: string; batch: string; attempt: number;
  kind: 'subscription' | 'teacher_hour' | 'student_hour' | 'manual'; course: string; start: string | null;
};

function reminderText(job: WhatsAppJob) {
  if (!job.start) return `تم تفعيل اشتراكك في «${job.course}» في أكاديمية سفراء القرآن.\n${siteBase()}/elrean/my-courses`;
  const start = new Intl.DateTimeFormat('ar', { timeZone: job.timezone, dateStyle: 'full', timeStyle: 'short' }).format(new Date(job.start));
  return `تذكير من أكاديمية سفراء القرآن بموعد حصة «${job.course}» يوم ${start} (${job.timezone}).\n${siteBase()}/elrean/schedule`;
}

async function runWhatsApp(admin: ReturnType<typeof createAdminClient>) {
  const config = sendWhatsConfig();
  if (!config) return 'unconfigured';
  const { data, error } = await admin.rpc('admin_learning_whatsapp_claim');
  if (error) return 'database_error';
  const job = data as WhatsAppJob | null;
  if (!job) return 'idle';

  let status: 'accepted' | 'retry' | 'failed' = 'retry';
  const existing = job.attempt > 1 ? await getBatch(config, job.batch) : null;
  const message = existing?.find((item) => item.externalId === job.batch);
  if (message) {
    status = ['failed', 'cancelled', 'canceled', 'rejected'].includes(message.status.toLowerCase()) ? 'failed' : 'accepted';
  } else {
    const result = await sendBatch(config, job.batch, [{ externalId: job.batch, phone: job.phone, text: reminderText(job) }]);
    if (result.ok) {
      if (result.rejected.some((item) => item.externalId === job.batch)) status = 'failed';
      else if (result.queued + result.alreadyKnown > 0) status = 'accepted';
    }
  }
  const finished = await admin.rpc('admin_learning_whatsapp_finish', { p_id: job.id, p_attempt: job.attempt, p_status: status });
  return finished.error ? 'database_error' : status;
}

async function runTeams(admin: ReturnType<typeof createAdminClient>) {
  const config = teamsConfig();
  if (!config) return 'unconfigured';
  const { data, error } = await admin.rpc('admin_learning_teams_claim');
  if (error) return 'database_error';
  const job = data as TeamsJob | null;
  if (!job) return 'idle';
  const link = await provisionTeamsMeeting(config, job);
  if (!link) return 'retry';
  const finished = await admin.rpc('admin_learning_teams_finish', { p_slot: job.id, p_url: link });
  return finished.error ? 'database_error' : 'ready';
}

async function runMeeting(admin: ReturnType<typeof createAdminClient>, provider: MeetingJob['provider'], configured: boolean) {
  if (!configured) return 'unconfigured';
  const { data, error } = await admin.rpc('admin_learning_meeting_claim', { p_provider: provider });
  if (error) return 'database_error';
  const job = data as MeetingJob | null;
  if (!job) return 'idle';
  const result = await provisionLearningMeeting(job);
  const finished = await admin.rpc('admin_learning_meeting_finish', {
    p_id: job.id, p_attempt: job.attempt, p_status: result.status,
    p_url: result.status === 'ready' ? result.url : null, p_ref: result.status === 'ready' ? result.ref : null,
  });
  return finished.error ? 'database_error' : result.status;
}

export async function POST(request: Request) {
  const secret = Buffer.from(process.env.SUBSCRIPTION_EMAIL_CRON_SECRET?.trim() ?? '');
  const provided = Buffer.from(request.headers.get('x-cron-secret') ?? '');
  if (secret.length < 24 || provided.length !== secret.length || !timingSafeEqual(secret, provided)) {
    return NextResponse.json({ code: 'forbidden' }, { status: 403 });
  }
  const admin = createAdminClient();
  const configured = meetingProvidersConfigured();
  const [teams, google, zoom, whatsapp] = await Promise.all([
    runTeams(admin),
    runMeeting(admin, 'google_meet', configured.google_meet),
    runMeeting(admin, 'zoom', configured.zoom),
    Promise.all(Array.from({ length: 5 }, () => runWhatsApp(admin))),
  ]);
  return NextResponse.json({ teams, google, zoom, whatsapp }, { status: [teams, google, zoom, ...whatsapp].includes('database_error') ? 500 : 200 });
}
