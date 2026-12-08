# اختبار البرنامج بلجنة وشهادته على مستويين — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A teacher creates a program exam with a committee; any member records marks; passing ends the sub-program and requests a certificate that the center supervisor and then the academy director approve as one list; it replaces the D250 teacher-only program exam.

**Architecture:** Reuse D93 exams (`exams`, `exam_candidates`, `exam_results`, `submit_exam_scores`, `compute_exam_result`, `evaluation_templates`) with a new kind `program_final`, a committee table, and a per-program template. Reuse `certificates` with a new first approval level (`pending_center`) before the existing `pending_signatures` level. Program switch on pass uses D237 periods (as D250 did) and is reverted on rejection.

**Tech Stack:** Supabase/Postgres + pgTAP; Next.js (apps/web); Flutter (apps/mobile).

**Spec:** `docs/spec/107-program-committee-exam-plan.md` (approved 2026-12-08: A, B, C and the 7 questions as recommended).

## Global Constraints
- Owner decisions (spec/107 §1, §3, §4): committee of one or more teachers of the **same center** (creator included); creation needs **no** supervisor approval; **any** member records a mark (no average); grade from the program's template bands; pass ⇒ program ends at the exam date and the teacher-chosen next program starts (D237 period); fail ⇒ stays in program, can sit a new exam; the passed list goes as **one list** to the center supervisor (approve all / reject a student with a reason), then to the academy director (same); center-supervisor approval = result + certificate approval (one step); **rejected at either level ⇒ the student returns to the tested program** (period reverted) and can sit a new exam; after the director approves, certificates show for the center manager, the teacher and the student; creation and marking in web **and** app, approvals in web; notifications to the committee on creation, the supervisor then the director with the list, the teacher with the result.
- Replaces D250 for hifz circles in **all** sub-programs: `record_program_exam` refuses (`invalid_state`, reason `program_exam_replaced_by_committee`); the D250 form and the «له اختبار نهائي» toggle are removed; `program_exam_results` stays readable (history).
- Brand rules of `CLAUDE.md` (Tailwind tokens / `BRAND`, no raw hex, no generic Tailwind colors, `KindTag` for circle kind); Arabic UI text.
- Migrations: `supabase/migrations/20261209000101_program_committee_exam.sql` (schema+RPCs) and, if permissions change, a new phase in `scripts/gen-permissions.mjs` `OUT_BY_PHASE` → `supabase/migrations/20261209000102_seed_permissions_committee.sql` (`npm run gen:permissions`, `npm run check:permissions`).
- pgTAP file `supabase/tests/database/135_program_committee_exam.test.sql`. Run DB tests one suite at a time: `CONTAINER_RT=podman bash scripts/db-test.sh`. Web `cd apps/web && pnpm typecheck && pnpm test`. App `flutter test && flutter analyze` (known red on main: pgTAP `131_weekly_recording` #26, flutter `error_dictionary_test`).
- Commit only touched files by name; messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Decision number at merge (D198); use `D-TBD` meanwhile.

## Review Focus
- A member of another center, or a non-member teacher, cannot see or mark the exam; a student/guardian sees nothing before the director's approval.
- Two committee members mark the same student (online, or one offline): last write wins with `stale_version` → existing conflict review, never two results.
- Rejection after the program switched: the student is back in the tested program from the exam date, no orphan period, no live certificate, and can be put in a new exam.
- A student who passes while a later period was already scheduled (D237 future period) — the switch and the revert must not delete the scheduled one.
- Re-sending a list / double-click on approve does not create duplicate certificates (`certificates_once_uq`) or duplicate notifications.

---

### Task 1: DB — program exam with committee (create, score, list)

**Files:** Create `supabase/migrations/20261209000101_program_committee_exam.sql`; Test `supabase/tests/database/135_program_committee_exam.test.sql`.

**Interfaces (produces):**
- `exams.kind` and `evaluation_templates.kind` accept `'program_final'` (alter both CHECKs; update hard-coded lists in `private.create_exam`, `private.upsert_evaluation_template`; `exam_qualifier('program_final')='hifz'`).
- `exams.program text references hifz_programs(code)` (required when kind = `program_final`).
- `exam_candidates.next_program text references hifz_programs(code)` (required for `program_final`).
- `public.exam_committee(exam_id uuid references exams, user_id uuid references profiles, primary key(exam_id,user_id))`, RLS select for those who can read the exam.
- `hifz_programs.exam_template_id uuid references evaluation_templates(id)` (program has an exam ⇔ not null).
- `public.set_program_exam_template(p_code text, p_pass_mark numeric, p_grade_bands jsonb) returns uuid` — `settings.manage`; upserts an `evaluation_templates` row `name = 'program:'||code`, kind `program_final`, criteria `{items:[{key:'mark',label:'الدرجة',weight:100,max:100}], penalties:{mistake:0,hesitation:0}, pass_mark:p_pass_mark}`, given bands (lower-bound format `[{min,label}]`, as today), and sets `exam_template_id`. `p_grade_bands = null` ⇒ remove the exam (`exam_template_id = null`).
- `public.create_program_exam(p_circle uuid, p_title text, p_candidates jsonb /*[{student_id,next_program}]*/, p_committee uuid[], p_exam_date date default null, p_client_op_id uuid default null) returns jsonb` — caller teaches the circle (`teaches_circle_for`) or has `exams.create` at its center; hifz circle; each candidate actively enrolled in the circle, all in the **same current program** which has a template (`exam.program`); `next_program` ≠ program, in `circles.programs`, active; committee non-empty, each an active member of the circle's center (creator may be included); `examiner_id` = creator; status `scoring` directly; idempotent on `client_op_id`.
- `private.can_score_exam(p_exam, p_actor)`: existing rule OR actor in `exam_committee`. `submit_exam_scores` and `my_exams_to_score` and `exam_staff_access` (read) use it. For `program_final`, items may carry only `scores.mark` (0–100).
- `my_exams_to_score` returns committee exams (with `program`, candidate count, scored count).

- [ ] Step 1: pgTAP (fail first): template set/removed; create validations (other-center member refused, mixed programs refused, next = program refused, non-teacher refused); exam is `scoring`; committee member B (not creator) scores, grade/passed from bands and pass_mark; non-member refused; member of another center cannot read; `record_program_exam` refused with the new reason.
- [ ] Step 2: run 135, see it fail. Step 3: implement. Step 4: run 135 then 13_exams, 133_exam_results, 57_hifz_programs alone; pass. Step 5: commit.

### Task 2: DB — send the list, two-level approval, revert on rejection, notifications

**Files:** Modify the Task 1 migration (same file, branch not shipped); extend test 135; permissions yaml + generated seed if needed.

**Interfaces (produces):**
- `public.submit_program_exam(p_exam uuid, p_expected_version int) returns jsonb` — committee member or creator; status `scoring`; every candidate has a result. Sets status `scored`; for each **passed** candidate: inserts a D237 period `(enrollment, valid_from = exam date, program = next_program)` + `sync_enrollment_program` (do not touch other periods), and a `certificates` row with **status `pending_center`** (template kind `program_completion`, related exam, data snapshot incl. grade/score/program name/exam date). Failed candidates: nothing. Notifies the center's `center_supervisor`s once (kind `program_cert_center`, link `/certificates?level=center`). Returns counts.
- `certificates.status` gains `pending_center`; columns `center_approved_by`, `center_approved_at`. `certificate_templates.kind` gains `program_completion` (seed one active template; body like D249: «تشهد أكاديمية سفراء القرآن بأن {student_word} {student} قد {completed} برنامج {program} في {center} وقد {passed} اختبار لجنة مختصة ثم {got} على تقدير {grade}.» with `{program}` added to the renderer variables).
- `public.center_approve_certificates(p_certs uuid[]) returns int` — caller is `center_supervisor` of each cert's center; `pending_center` → `pending_signatures` + `center_approved_by/at`; exam status → `approved` when no cert of that exam remains `pending_center`. Notify academy director(s) once per call (kind `certificate_pending`, existing link) — the existing insert trigger must also fire on this update, once.
- `public.center_reject_certificates(p_certs uuid[], p_note text)` and the existing `reject_certificates` (director level): for `program_completion` certs, also **revert**: delete the period this exam created (match enrollment + valid_from + program) if it still exists, `sync_enrollment_program`; keep the mark and add `exam_results.cert_rejected boolean default false` set true, so history shows «رُفضت الشهادة». Notify the teacher (creator).
- Level 2 = existing `approve_certificates` (holders of `certificates.approve`; the academy director inherits it). On approve of `program_completion`, notify the creator teacher (kind `program_cert_issued`). Visibility after issue is the existing `can_read_certificate` (center supervisor C, teacher of the student's circle, student/guardian).
- Permissions: none new if center supervisor check uses `center_memberships.role = 'center_supervisor'`; otherwise add `certificates.approve_center` (CSup: C) via a new phase.

- [ ] Step 1: pgTAP (fail first): submit with an unscored candidate refused; pass ⇒ period + `pending_center` cert, fail ⇒ none; supervisor of another center refused; center approve ⇒ `pending_signatures` + director notified once; director approve ⇒ issued path; center reject ⇒ period removed, program back, cert `rejected`, student can be in a new program exam; director reject ⇒ same revert; a pre-existing future period survives switch and revert; double approve is a no-op.
- [ ] Steps 2–5 as Task 1 (also run 32_certificates alone).

### Task 3: Web — admin template per program, remove D250 UI

**Files:** `apps/web/app/(app)/settings/HifzProgramsForm.tsx` (replace «له اختبار نهائي» + pass mark with «قالب الاختبار»: pass mark + bands editor reusing `evaluation-templates/TemplateForm.tsx` bands part; calls `set_program_exam_template`); `apps/web/lib/use-hifz-programs.ts`; remove the D250 record form from `students/[id]/StudentForms.tsx` (keep the history list from `list_program_exams`, labelled old results); tests in `apps/web/lib/*.test.ts` for any helper (e.g. bands validation).
- [ ] TDD for helpers; `pnpm typecheck && pnpm test`; commit.

### Task 4: Web — teacher creates the exam, committee marks, sends the list

**Files:** new `apps/web/app/(app)/exams/ProgramExamForm.tsx` (from the circle page or `/exams`: pick students of the same program from the circle, next program per student defaulting to the circle default, committee multi-select of the center's teachers, date); `exams/[id]/page.tsx` + `ScoringSheet.tsx` for kind `program_final` (single «الدرجة» column, grade shown live from the snapshot bands, «إرسال الكشف» button calling `submit_program_exam` with a confirmation listing who passed/failed); `lib/labels.ts` (`program_final` = «اختبار برنامج»); exam list shows committee exams to members.
- [ ] TDD for helpers (grade from bands mirrors `compute_exam_result`); `pnpm typecheck && pnpm test`; commit.

### Task 5: Web — two approval inboxes and certificate visibility

**Files:** `apps/web/app/(app)/certificates/page.tsx` + `CertForms.tsx`: a «بانتظار اعتماد المركز» list for center supervisors (grouped by exam: the list of passed students, approve all / reject one with a reason), existing director inbox shows `pending_signatures` grouped the same way; certificate renderer variables (`{program}`) in `lib/server/certificates.ts` / cert-render; nav link for center supervisors; `/my-certificates` unchanged.
- [ ] TDD for render variables (`cert-render.test.ts`); `pnpm typecheck && pnpm test`; commit.

### Task 6: App — create the exam and committee marking

**Files:** `apps/mobile/lib/data/api.dart` (`createProgramExam`, `submitProgramExam`, center teachers list); new `features/reports/program_exam_create_screen.dart` (online only — show «يحتاج اتصالاً» offline); `exam_sheet_screen.dart` for `program_final` (single mark, grade from bands, «إرسال الكشف» online only); marking keeps the existing offline outbox (`exam_scores.submit`); reports screen lists committee exams (from `my_exams_to_score` / snapshot `exams` — extend `teacher_offline_snapshot` in the Task 1 migration if committee exams are missing there).
- [ ] TDD (grade-from-bands helper mirrors web; widget test for the create screen validation); `flutter test && flutter analyze`; commit.

### Task 7: Docs
- [ ] `docs/decisions.md` (D-TBD row that **modifies D93 and replaces D250 for programs**, changelog, §4 deferred), `docs/spec/16-…`, `09-…` (criteria with their tests), `06-business-rules.md`, `05-api-contracts.md`, `02-data-model.md`, `permissions.yaml` if changed. Commit.
