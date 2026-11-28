import { generateKeyPairSync } from 'node:crypto';
import { afterEach, expect, it, vi } from 'vitest';
import { provisionLearningMeeting, type MeetingJob } from './learning-meeting';

const job: MeetingJob = {
  id: 'slot', attempt: 'attempt', host: 'teacher@example.test', course: 'Reading',
  start: '2026-11-29T12:00:00Z', end: '2026-11-29T14:00:00Z', provider: 'google_meet',
};
afterEach(() => { vi.unstubAllGlobals(); vi.unstubAllEnvs(); });

it('creates a restricted Meet space as the teacher with only the create-space scope', async () => {
  const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048, privateKeyEncoding: { format: 'pem', type: 'pkcs8' },
    publicKeyEncoding: { format: 'pem', type: 'spki' } });
  vi.stubEnv('LEARNING_GOOGLE_PRIVATE_KEY', privateKey);
  vi.stubEnv('LEARNING_GOOGLE_SERVICE_EMAIL', 'service@example.test');
  const fake = vi.fn()
    .mockResolvedValueOnce(Response.json({ access_token: 'token' }))
    .mockResolvedValueOnce(Response.json({ name: 'spaces/room', meetingUri: 'https://meet.google.com/abc-defg-hij',
      config: { accessType: 'RESTRICTED' } }));
  vi.stubGlobal('fetch', fake);
  expect(await provisionLearningMeeting(job)).toMatchObject({ status: 'ready', ref: 'spaces/room' });
  const assertion = fake.mock.calls[0]?.[1].body.get('assertion').split('.')[1];
  expect(JSON.parse(Buffer.from(assertion, 'base64url').toString())).toMatchObject({
    sub: job.host, scope: 'https://www.googleapis.com/auth/meetings.space.created',
  });
  expect(JSON.parse(fake.mock.calls[1]?.[1].body)).toMatchObject({ config: { accessType: 'RESTRICTED' } });
});

it('requests a two-hour Zoom meeting with a waiting room and only publishes the participant URL', async () => {
  const link = 'https://us02web.zoom.us/j/12345?pwd=private';
  const fake = vi.fn()
    .mockResolvedValueOnce(Response.json({ access_token: 'token' }))
    .mockResolvedValueOnce(Response.json({ id: 12345, join_url: link, start_url: 'https://zoom.us/s/12345',
      settings: { waiting_room: true, meeting_authentication: false } }));
  vi.stubGlobal('fetch', fake);
  expect(await provisionLearningMeeting({ ...job, provider: 'zoom' })).toEqual({ status: 'ready', url: link, ref: '12345' });
  expect(JSON.parse(fake.mock.calls[1]?.[1].body)).toMatchObject({ duration: 120, settings: { meeting_authentication: false } });
});

it('sends an uncertain creation to review instead of retrying it', async () => {
  const fake = vi.fn().mockResolvedValueOnce(Response.json({ access_token: 'token' })).mockRejectedValueOnce(new Error('network'));
  vi.stubGlobal('fetch', fake);
  expect(await provisionLearningMeeting({ ...job, provider: 'zoom' })).toEqual({ status: 'review' });
  expect(fake).toHaveBeenCalledTimes(2);
});
