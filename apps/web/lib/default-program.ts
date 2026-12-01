// spec/99 ب: البرنامج المختار مسبقاً عند تسجيل طالب في حلقة تحفيظ = افتراضي الحلقة إن كان من برامجها، وإلا «تحفيظ»، وإلا أولها
// (القاعدة نفسها في private.enrollments_program_check حين لا يُرسل برنامج).
export function defaultProgramOf(programs: readonly string[], defaultProgram?: string | null): string {
  if (defaultProgram && programs.includes(defaultProgram)) return defaultProgram;
  return programs.includes('hifz') ? 'hifz' : programs[0] ?? '';
}
