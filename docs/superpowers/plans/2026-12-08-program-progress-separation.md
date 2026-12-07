# فصل التقدّم بين البرامج الفرعية — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Only the hifz program counts as Quran memorisation, and every sub-program keeps its own sequence (start, last record, overlap).

**Architecture:** The rule lives in the database: one predicate «counts as hifz» = `program = 'hifz' or program is null`, used by progress, last position and the map; `next_work_start` and `list_student_work` take an optional program. Web and app pass the student's current program and filter today's works by it.

**Tech Stack:** Postgres/Supabase migrations + pgTAP; Next.js (apps/web, vitest); Flutter (apps/mobile).

**Spec:** `docs/spec/106-program-progress-separation-plan.md` (approved 2026-12-08).

## Global Constraints
- Program code of تحفيظ is `'hifz'`; a work with `program is null` (old rows) counts as hifz.
- Revision (`kind='review'`) inside hifz keeps its own sequence separate from `new_memorization` (unchanged).
- Each program's start/overlap/last record use only works with the same program (null treated as `'hifz'`).
- New migration file: `supabase/migrations/20261208000101_program_progress_separation.sql` (`create or replace`, keep signatures callable by existing clients via defaults).
- No new hex colors; Arabic comments in surrounding style. Commit only files you touch, by name; messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Tests: `CONTAINER_RT=podman bash scripts/db-test.sh`; `cd apps/web && pnpm typecheck && pnpm test`; `cd apps/mobile && flutter test && flutter analyze` (`error_dictionary_test` is red on main — ignore).

## Review Focus
- A student moved hifz → tajweed_improvement → hifz: the hifz start continues from the last hifz end, not the tajweed end.
- A tajweed_improvement new_memorization record does not change `student_progress` totals, juz completions, or trigger the juz congratulation.
- Old rows with `program is null` keep today's results exactly (regression for every existing student).
- Tathbeet (`pages` measure) prefill comes only from tathbeet works.
- Overlap warning: same range under another program does not warn.

---

### Task 1: Database — program-aware progress and start

**Files:**
- Create: `supabase/migrations/20261208000101_program_progress_separation.sql`
- Test: `supabase/tests/database/134_program_progress_separation.test.sql`

**Interfaces:**
- Produces: `private.work_counts_as_hifz(p_program text) returns boolean` (immutable: `p_program is null or p_program = 'hifz'`);
  `private.next_work_start(p_student uuid, p_program text default 'hifz') returns jsonb` (same keys as today); public wrapper with the same new parameter;
  `public.list_student_work(p_student uuid, p_limit int, p_cursor text, p_program text default null)` — when given, only works whose `coalesce(program,'hifz') = p_program`.
- `private.recompute_progress`, `private.student_last_idx` and `private.quran_map_ranges` count only works where `work_counts_as_hifz(program)`; for `next_work_start` with a non-hifz program, last idx = last `end_idx` of `new_memorization` in that program (no position marks / imported ranges — those are hifz).

- [ ] Step 1: pgTAP test (fail first): student with hifz works to Al-Baqarah 5, then tajweed_improvement `new_memorization` to Al-Baqarah 156 → `student_progress` totals equal the hifz-only sum; `next_work_start(s,'hifz')->>'start_idx'` = idx of Al-Baqarah 6; `next_work_start(s,'tajweed_improvement')->>'start_idx'` = idx of Al-Baqarah 157; `list_student_work(s,30,null,'tajweed_improvement')` returns only that work; a row with `program null` behaves as hifz; old 3-arg `list_student_work` and 1-arg `next_work_start` still work.
- [ ] Step 2: run db-test, see it fail.
- [ ] Step 3: write the migration (copy current bodies from their latest migrations: `recompute_progress` 20261125000703, `student_last_idx`/`next_work_start` 20261125000502, `quran_map_ranges` 20261123000901, `list_student_work` 20261120000001; keep grants), then recompute progress for every student who has a work with `coalesce(program,'hifz') <> 'hifz'`.
- [ ] Step 4: add to the migration header a commented query that lists affected students (name, center, old vs new totals) — to be run before deploy and shown to the owner (spec/106 §أثر).
- [ ] Step 5: run all db tests; pass. Commit.

### Task 2: Web — start, history and overlap per program

**Files:** Modify `apps/web/app/(app)/today/TeacherBoard.tsx` (lastEnd/startFor ~107–122, overlap ~410), wherever `history[id]` is loaded and `apps/web/lib/server/report-starts.ts` callers; Test: `apps/web/lib/work-overlap.test.ts` and a new `apps/web/lib/program-filter.test.ts`.

**Interfaces:** Consumes Task 1's `list_student_work(..., p_program)`; Produces `samePrograms(workProgram: string | null, current: string | null): boolean` in `apps/web/lib/program-filter.ts` (null on either side means 'hifz').

- [ ] Step 1: tests (fail first): `samePrograms(null,'hifz')` true, `samePrograms('tajweed_improvement','hifz')` false; overlap with a tajweed work does not hit for a hifz student.
- [ ] Step 2: implement; today's works and history filtered by the student's current program (`s.program`) before lastEnd/overlap; history fetched with `p_program`. The monthly-report start (D106) applies to hifz only.
- [ ] Step 3: `pnpm typecheck && pnpm test`; commit.

### Task 3: App — the same in the teacher app

**Files:** Modify `apps/mobile/lib/data/api.dart` (`studentWork`, `nextWorkStart` gain `String? program`), `apps/mobile/lib/features/today/work_screen.dart` (`_loadPast`, `_prefill`, `_prefillTath`, overlap list ~381, `_LastRecord`), create `apps/mobile/lib/core/program_filter.dart` with `bool samePrograms(String? a, String? b)` (same rule as web); Test: `apps/mobile/test/program_filter_test.dart`, extend `work_overlap_test.dart`.

- [ ] Step 1: tests (fail first), same cases as Task 2.
- [ ] Step 2: implement: pass the student's `program` to both RPCs; filter `student['work']` by it in prefill, overlap and last record; report start only for hifz.
- [ ] Step 3: `flutter test && flutter analyze`; commit.

### Task 4: Docs (same branch)
- [ ] Update `docs/spec/16-web-completion-plan.md`, `docs/spec/09-acceptance-criteria.md` (new criterion with its tests), `docs/decisions.md` (decision line «D-TBD» to number at merge, changelog, deferred items), `06-business-rules.md` (rule: only hifz counts; sequences per program), `05-api-contracts.md` (new optional params). Commit.
