import { afterEach, expect, it, vi } from 'vitest';
import { deliverAndroid } from './android-messaging';

const sender = { access: 'test', project: 'academy-test', expires: 0 };
const device = { token: 'device-token', device_id: 'device-id', notification_id: 'notification-id' };

afterEach(() => vi.unstubAllGlobals());

it('only sends opaque identifiers for non-message notifications', async () => {
  const fetchMock = vi.fn(async (_url: string, _init: RequestInit) => Response.json({ name: 'accepted' }));
  vi.stubGlobal('fetch', fetchMock);
  expect(await deliverAndroid(sender, device)).toBe('sent');
  const message = JSON.parse(String(fetchMock.mock.calls[0]?.[1].body)).message;
  expect(message.data).toEqual({ device_id: 'device-id', notification_id: 'notification-id' });
  expect(message.token).toBe(device.token);
  expect(message.android.restricted_package_name).toBe('com.sufaraaalquran.app');
});

it('delivers distinct alerts showing the subject without message text', async () => {
  const fetchMock = vi.fn(async (_url: string, _init: RequestInit) => Response.json({ name: 'accepted' }));
  vi.stubGlobal('fetch', fetchMock);
  for (const id of ['one', 'two']) {
    expect(await deliverAndroid(sender, { ...device, notification_id: id, message_title: 'عنوان المحادثة' })).toBe('sent');
  }
  const messages = fetchMock.mock.calls.map(call => JSON.parse(String(call[1].body)).message);
  expect(messages.map(m => m.data)).toEqual(['one','two'].map(notification_id => ({
    notification_id, device_id: device.device_id, title: 'عنوان المحادثة', conversation: '1',
  })));
  for (const message of messages) expect(message.android.collapse_key).toBeUndefined();
});

it('clears only tokens explicitly reported unregistered and retries temporary failures', async () => {
  const fetchMock = vi.fn()
    .mockResolvedValueOnce(Response.json({ error: { details: [{ errorCode: 'UNREGISTERED' }] } }, { status: 404 }))
    .mockResolvedValueOnce(Response.json({}, { status: 503 }))
    .mockRejectedValueOnce(new Error('timeout'));
  vi.stubGlobal('fetch', fetchMock);
  expect(await deliverAndroid(sender, device)).toBe('unregistered');
  expect(await deliverAndroid(sender, device)).toBe('retry');
  expect(await deliverAndroid(sender, device)).toBe('retry');
});
