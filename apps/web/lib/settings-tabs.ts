// D302 (spec/134): أقسام صفحة «الإعدادات». العرض فقط؛ الصلاحيات تفرضها القاعدة.
const TABS = [
  { key: 'tools', label: 'الأدوات' },
  { key: 'education', label: 'التعليم والحلقات' },
  { key: 'print', label: 'المطبوعات والمظهر' },
  { key: 'comms', label: 'التواصل والتكامل' },
  { key: 'admin', label: 'الإدارة والأمان' },
] as const;

export type SettingsTab = (typeof TABS)[number];

/** الأدوات لمن له أداة، وبقية الأقسام لمن يدير إعدادات الأكاديمية */
export function settingsTabs(hasTools: boolean, manages: boolean): SettingsTab[] {
  return TABS.filter((t) => (t.key === 'tools' ? hasTools : manages));
}

export function pickTab(tabs: SettingsTab[], requested: string | undefined): SettingsTab['key'] | null {
  return tabs.find((t) => t.key === requested)?.key ?? tabs[0]?.key ?? null;
}
