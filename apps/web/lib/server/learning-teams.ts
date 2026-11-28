import { UUID_RE } from '@/lib/uuid';

const graph = 'https://graph.microsoft.com/v1.0';

export function teamsConfig() {
  const tenant = process.env.LEARNING_TEAMS_TENANT_ID?.trim() ?? '';
  const client = process.env.LEARNING_TEAMS_CLIENT_ID?.trim() ?? '';
  const secret = process.env.LEARNING_TEAMS_CLIENT_SECRET?.trim() ?? '';
  return UUID_RE.test(tenant) && UUID_RE.test(client) && secret ? { tenant, client, secret } : null;
}

export type TeamsJob = { id: string; host: string; start: string; end: string; course: string };

export function isTeamsJoinUrl(value: unknown): value is string {
  if (typeof value !== 'string' || !URL.canParse(value)) return false;
  const url = new URL(value);
  return ['https://teams.microsoft.com', 'https://teams.live.com'].includes(url.origin)
    && !url.username && !url.password && /^\/(l\/meetup-join\/|meet\/)[^/]/.test(url.pathname);
}

export async function provisionTeamsMeeting(config: NonNullable<ReturnType<typeof teamsConfig>>, job: TeamsJob): Promise<string | null> {
  if (!UUID_RE.test(job.host) || !UUID_RE.test(job.id)) return null;
  const options = { redirect: 'error', cache: 'no-store' } as const;
  try {
    const auth = await fetch(`https://login.microsoftonline.com/${config.tenant}/oauth2/v2.0/token`, {
      ...options,
      method: 'POST',
      body: new URLSearchParams({ client_id: config.client, client_secret: config.secret, grant_type: 'client_credentials', scope: 'https://graph.microsoft.com/.default' }),
      signal: AbortSignal.timeout(6000),
    });
    if (!auth.ok) return null;
    const token = (await auth.json())?.access_token;
    if (typeof token !== 'string' || !token) return null;
    const base = `${graph}/users/${job.host}/onlineMeetings`;
    const headers = { authorization: `Bearer ${token}`, 'content-type': 'application/json' };
    const meeting = await fetch(`${base}/createOrGet`, {
      ...options, headers, method: 'POST', signal: AbortSignal.timeout(8000),
      body: JSON.stringify({ externalId: job.id, subject: job.course, startDateTime: job.start, endDateTime: job.end }),
    });
    if (!meeting.ok) return null;
    const result = await meeting.json();
    if (typeof result?.id !== 'string' || !result.id || !isTeamsJoinUrl(result.joinWebUrl)) return null;
    const locked = await fetch(`${base}/${encodeURIComponent(result.id)}`, {
      ...options, headers, method: 'PATCH', signal: AbortSignal.timeout(8000),
      body: JSON.stringify({ allowedPresenters: 'organizer', lobbyBypassSettings: { scope: 'organizer', isDialInBypassEnabled: false } }),
    });
    return locked.ok ? result.joinWebUrl : null;
  } catch {
    return null;
  }
}
