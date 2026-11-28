export type MeetingProvider = 'google_meet' | 'zoom' | 'teams';

export const meetingProviderName: Record<MeetingProvider, string> = {
  google_meet: 'Google Meet',
  zoom: 'Zoom',
  teams: 'Microsoft Teams',
};
