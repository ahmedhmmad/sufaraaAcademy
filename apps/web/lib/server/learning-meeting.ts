import { sign } from 'node:crypto';
import type { MeetingProvider } from '@/lib/learning-meeting-provider';
import { teamsConfig } from './learning-teams';

type NewProvider = Exclude<MeetingProvider, 'teams'>;
export type MeetingJob = { id: string; attempt: string; host: string; course: string; start: string; end: string; provider: NewProvider };
type ProvisionResult = { status: 'ready'; url: string; ref: string } | { status: 'retry' | 'review' };

const tokenEndpoint = 'https://oauth2.googleapis.com/token';
const createSpaceScope = 'https://www.googleapis.com/auth/meetings.space.created';
const requestOptions = { redirect: 'error', cache: 'no-store' } as const;

function env(name: string) {
  return process.env[name]?.trim() ?? '';
}

export function meetingProvidersConfigured(): Record<MeetingProvider, boolean> {
  return {
    google_meet: Boolean(env('LEARNING_GOOGLE_SERVICE_EMAIL') && env('LEARNING_GOOGLE_PRIVATE_KEY')),
    zoom: Boolean(env('LEARNING_ZOOM_ACCOUNT_ID') && env('LEARNING_ZOOM_CLIENT_ID') && env('LEARNING_ZOOM_CLIENT_SECRET')),
    teams: Boolean(teamsConfig()),
  };
}

async function googleToken(host: string): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const encode = (data: object) => Buffer.from(JSON.stringify(data)).toString('base64url');
  const claim = `${encode({ alg: 'RS256', typ: 'JWT' })}.${encode({
    iss: env('LEARNING_GOOGLE_SERVICE_EMAIL'), sub: host, aud: tokenEndpoint, scope: createSpaceScope, iat: now, exp: now + 300,
  })}`;
  const signature = sign('RSA-SHA256', Buffer.from(claim), env('LEARNING_GOOGLE_PRIVATE_KEY').replace(/\\n/g, '\n')).toString('base64url');
  const response = await fetch(tokenEndpoint, {
    ...requestOptions, method: 'POST', signal: AbortSignal.timeout(7000),
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${claim}.${signature}` }),
  });
  return response.ok ? String((await response.json()).access_token ?? '') : '';
}

async function zoomToken(): Promise<string> {
  const url = new URL('https://zoom.us/oauth/token');
  url.search = new URLSearchParams({ grant_type: 'account_credentials', account_id: env('LEARNING_ZOOM_ACCOUNT_ID') }).toString();
  const credentials = Buffer.from(`${env('LEARNING_ZOOM_CLIENT_ID')}:${env('LEARNING_ZOOM_CLIENT_SECRET')}`).toString('base64');
  const response = await fetch(url, {
    ...requestOptions, method: 'POST', signal: AbortSignal.timeout(7000), headers: { authorization: `Basic ${credentials}` },
  });
  return response.ok ? String((await response.json()).access_token ?? '') : '';
}

function participantUrl(provider: NewProvider, raw: unknown): raw is string {
  if (typeof raw !== 'string' || raw.length > 2048 || !URL.canParse(raw)) return false;
  const url = new URL(raw);
  if (url.protocol !== 'https:' || url.port || url.username || url.password) return false;
  if (provider === 'google_meet') return /^https:\/\/meet\.google\.com\/[a-z]{3}-[a-z]{4}-[a-z]{3}$/.test(raw);
  return /^https:\/\/([a-zA-Z0-9-]+\.)*zoom\.us\/j\/[0-9]+(\?|$)/.test(raw);
}

export async function provisionLearningMeeting(job: MeetingJob): Promise<ProvisionResult> {
  const google = job.provider === 'google_meet';
  let token: string;
  try {
    token = await (google ? googleToken(job.host) : zoomToken());
  } catch {
    return { status: 'retry' };
  }
  if (!token) return { status: 'retry' };
  try {
    const response = await fetch(google ? 'https://meet.googleapis.com/v2/spaces'
      : `https://api.zoom.us/v2/users/${encodeURIComponent(job.host)}/meetings`, {
      ...requestOptions, method: 'POST', signal: AbortSignal.timeout(12000),
      headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
      body: JSON.stringify(google
        ? { config: { accessType: 'RESTRICTED', entryPointAccess: 'ALL' } }
        : {
          topic: job.course, type: 2, start_time: new Date(job.start).toISOString(),
          duration: Math.round((Date.parse(job.end) - Date.parse(job.start)) / 60000), timezone: 'UTC',
          settings: { waiting_room: true, join_before_host: false, meeting_authentication: false },
        }),
    });
    if ([401, 403, 429].includes(response.status)) return { status: 'retry' };
    if (!response.ok) return { status: 'review' };
    const data = await response.json();
    const url = google ? data.meetingUri : data.join_url;
    const ref = google ? data.name : data.id;
    const guestPolicy = google ? data.config?.accessType === 'RESTRICTED'
      : data.settings?.waiting_room === true && data.settings?.meeting_authentication !== true;
    if (!guestPolicy || !participantUrl(job.provider, url) || !['string', 'number'].includes(typeof ref) || !String(ref)) {
      return { status: 'review' };
    }
    return { status: 'ready', url, ref: String(ref) };
  } catch {
    // The request may have created a room. Require reconciliation instead of creating a second room.
    return { status: 'review' };
  }
}
