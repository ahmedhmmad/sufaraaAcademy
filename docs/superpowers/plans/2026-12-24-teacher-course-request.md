# Teacher course request — Implementation Plan

**Spec:** `docs/spec/125-teacher-course-request-plan.md` (approved 2026-12-24, both §5-9 recommendations).
**Execution:** inline in one session, one independent review of the whole branch at the end.
**Architecture:** `course_requests` table + generic workflow engine (`course_request`, 2 steps); the circle is created in `workflow_outcome` on the last approval.

## Constraints
- Brand tokens only; Arabic errors in `apps/web/lib/error-dictionary.json`.
- Permissions only through `docs/spec/permissions.yaml` + `node scripts/gen-permissions.mjs` (since: 286).
- No push, merge or deploy without the owner.

## Review focus
1. Same person is center and courses supervisor: both steps work.
2. Teacher is the center supervisor: step 1 skipped, they cannot approve their own.
3. Resubmit after return keeps one request and one instance.
4. Final approval fails cleanly (teacher left the center): request stays pending.
5. Course teacher who also teaches the student's hifz circle keeps edit rights.

## Tasks
1. **Teacher kinds + permissions** — `profiles.teaching_kinds`, `private.teaching_kinds_of(uuid) text[]`, `public.teaching_kinds(p_user)`, `public.set_teaching_kinds(p_user, p_kinds)`, assignment trigger; D186 functions honour it. pgTAP `160_teaching_kinds`.
2. **Request + workflow** — `course_request_options()`, `submit_course_request(...)`, `cancel_course_request(p_id)`, `get_course_request(p_id)`, `my_course_requests()`; approve/return/reject via `act_on_approval`. pgTAP `161_course_requests`.
3. **WhatsApp** — queue kinds + stale rule; `lib/staff-message.ts` cases (Vitest).
4. **Students** — course circles in `teacher_find_student`/`enroll_student`; course teacher cannot edit a hifz student. pgTAP `162_course_teacher_students`.
5. **Web** — `/course-requests` (list, new, detail), teacher buttons, staff page card, permission labels, duplicate-identity message. Vitest, typecheck.
6. **Docs** — decisions, 16, 09, 06, 05, 02; full test run.
