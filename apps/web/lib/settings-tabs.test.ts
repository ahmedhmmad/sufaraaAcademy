import { describe, expect, it } from 'vitest';
import { pickTab, settingsTabs } from './settings-tabs';

describe('أقسام الإعدادات (D302)', () => {
  it('الإدارة: الأقسام الخمسة بالترتيب', () => {
    expect(settingsTabs(true, true).map((t) => t.key)).toEqual(['tools', 'education', 'print', 'comms', 'admin']);
  });
  it('AC-SL2 صاحب الأدوات وحدها: قسم واحد', () => {
    expect(settingsTabs(true, false).map((t) => t.key)).toEqual(['tools']);
  });
  it('بلا شيء: لا أقسام', () => {
    expect(settingsTabs(false, false)).toEqual([]);
    expect(pickTab([], 'admin')).toBeNull();
  });
  it('AC-SL1 المجهول أو غير المسموح يعود إلى الأول', () => {
    expect(pickTab(settingsTabs(true, true), 'print')).toBe('print');
    expect(pickTab(settingsTabs(true, true), 'x')).toBe('tools');
    expect(pickTab(settingsTabs(true, false), 'admin')).toBe('tools');
    expect(pickTab(settingsTabs(false, true), undefined)).toBe('education');
  });
});
