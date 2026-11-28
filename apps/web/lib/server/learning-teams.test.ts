import { afterEach, expect, it, vi } from 'vitest';
import { isTeamsJoinUrl, provisionTeamsMeeting } from './learning-teams';

const job = {
  id: '97000000-0000-4000-a000-000000000001', host: '97000000-0000-4000-a000-000000000002',
  start: '2026-11-29T12:00:00Z', end: '2026-11-29T14:00:00Z', course: 'Reading',
};
const join = 'https://teams.microsoft.com/l/meetup-join/example';
const config = { tenant: job.id, client: job.id, secret: 'fake' };
afterEach(() => vi.unstubAllGlobals());

it('keeps a stable external ID and applies the meeting lobby before returning the URL', async () => {
  const fake = vi.fn()
    .mockResolvedValueOnce(Response.json({ access_token: 'token' }))
    .mockResolvedValueOnce(Response.json({ id: 'meeting/id', joinWebUrl: join }))
    .mockResolvedValueOnce(Response.json({}));
  vi.stubGlobal('fetch', fake);
  expect(await provisionTeamsMeeting(config, job)).toBe(join);
  expect(JSON.parse(fake.mock.calls[1]?.[1].body)).toMatchObject({ externalId: job.id, endDateTime: job.end });
  expect(fake.mock.calls[2]?.[0]).toContain('meeting%2Fid');
  expect(JSON.parse(fake.mock.calls[2]?.[1].body)).toMatchObject({ lobbyBypassSettings: { scope: 'organizer' } });
});

it('rejects an unexpected link and withholds the meeting when lobby setup fails', async () => {
  expect(isTeamsJoinUrl('https://teams.microsoft.com.example.org/meet/fake')).toBe(false);
  const fake = vi.fn()
    .mockResolvedValueOnce(Response.json({ access_token: 'token' }))
    .mockResolvedValueOnce(Response.json({ id: 'meeting/id', joinWebUrl: join }))
    .mockResolvedValueOnce(new Response(null, { status: 403 }));
  vi.stubGlobal('fetch', fake);
  expect(await provisionTeamsMeeting(config, job)).toBeNull();
});
