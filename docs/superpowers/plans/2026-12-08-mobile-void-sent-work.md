# Plan: حذف عمل أُرسل أو يُرسل في تطبيق المعلم

Spec: طلب المالك 2026-12-08 (المحادثة): بعد حذف سجل لا يتحدث التطبيق، فيرفض تسجيلاً جديداً «مسجّل اليوم». يجب أن يختفي المحذوف فوراً، متصلاً أو غير متصل.

## Global Constraints
- Flutter app in `apps/mobile`. No server/migration change.
- Comments and user-facing text in Arabic, matching surrounding style.
- Tests: `cd apps/mobile && flutter test` must pass; `flutter analyze` clean for touched files.
- Commit only the files you touch, by name (never `git add -A`). Commit message ends with
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Root cause (verified by reading code)
`LocalViews.circleDay` (`lib/data/local_views.dart`) shows a work created on the device as `{'id': 'op:<opId>', 'op_id': opId, ...}`
for every outbox op with `affectsView` — i.e. pending **and applied** (applied ops stay in the outbox until a snapshot newer than
`applied_at` arrives, `LocalStore.saveSnapshot`). `OfflineActions.voidWork` (`lib/core/offline_actions.dart:161`) sees `op_id` and calls
`store.cancelUnsent(opId)`, which only deletes `status='pending' and attempts=0`. For an applied op (or an in-flight one, attempts>0) it
returns false: nothing is voided, the work screen shows «العمل يُرسل الآن؛ ألغِه بعد لحظات», the row stays in `student['work']`, and
`_checkNotDuplicate` in `lib/features/today/work_screen.dart` rejects the next record of that kind with `work_already_recorded_today`.

## Task 1: void a device-created work in every outbox state

`voidWork(w, …)` when `w['op_id']` is set:
1. `pending` with `attempts == 0` → `cancelUnsent` as today (unchanged).
2. op `applied` → read the server work from the op's stored `result` (what `sync.dart` saves via `markResult(opId,'applied', r)`;
   inspect `/api/v1/sync/push` `apps/web/app/api/v1/sync/push/route.ts` and `private.work_with_progress` in
   `supabase/migrations/20261028000004_work_rpc.sql` to find where the work `id` and `version` sit) and enqueue a normal `OutboxOp.workVoid`
   with `p_work` = that id and `p_expected_version` = that version, plus `p_work_op: opId` in the payload.
3. op still pending but already attempted (in flight), or applied without a readable id → enqueue `OutboxOp.workVoid` with
   `p_work_op: opId` and no `p_work` yet. In `sync.dart`, before sending, resolve such ops: if the referenced create op is applied with an id,
   fill `p_work`/`p_expected_version` into the payload (persist it); if it is not applied yet, the batch must stop before this void
   (keep FIFO, the create goes first and the void waits for the next round). If the create op ended `rejected`/`invalid`/`conflict`, the
   void has nothing to void: mark it applied/discarded locally without sending (pick the simplest existing status that removes it from view
   and from the review list; explain the choice in the report).
4. Return true in cases 2–3 (the void is accepted locally), so the screen runs `_afterVoid`.

View: in `circleDay`, a `workVoid` op with `p_work_op` must also hide the pending-work entry `op:<p_work_op>` (and any server work with
`p_work`). Then `student['work']` no longer contains it and `_checkNotDuplicate`/overlap pass immediately, online or offline.

Tests (write first, see them fail): extend `test/local_views_test.dart` (and add an offline_actions/sync test file if needed with the
existing fakes) for: applied create then void → work gone from `circleDay` and void op enqueued with server id; in-flight create then void →
gone from view, void waits until create applied, then sent with resolved id; never-sent create → removed (existing behaviour).

Report: what files changed, the result-shape you found, the status chosen in step 3's failure case, test output summary.

## Task 2: تعديل العمل المرصود من التطبيق (زر بجانب سلة الحذف)

Owner request: edit icon next to the delete bin in `_WorkRow` (`lib/features/today/work_screen.dart`), works online and offline.
Server already supports it: sync op `work.update` → `private.update_work(p_work, p_quarters, p_start_idx, p_end_idx, p_clear_position, p_note, p_expected_version)`
(`supabase/migrations/20261120000003_offline_sync.sql`; latest def in `20261123000801_smart_recording.sql`). The web does it in
`apps/web/app/(app)/today/TeacherBoard.tsx:675` (same params) — mirror its validation (range, amount) and Arabic texts.

1. Add `OutboxOp.workUpdate = 'work.update'` (+ label in `features/shell/sync_screen.dart`, e.g. 'تعديل عمل') and
   `OfflineActions.updateWork(w, {quarters, start, end, clearPosition, note}, circleId, date)` reusing Task 1's three-state logic:
   never-sent create (pending, attempts 0) → rewrite that create op's payload in place (add a `LocalStore` method); applied create → enqueue
   `work.update` with server id/version from the op result; in-flight/unresolved → enqueue with `p_work_op` and resolve in `sync.dart` the
   same way Task 1 resolves voids. Server works (real id) → enqueue `work.update` with `p_expected_version: w['version']`.
2. `LocalViews.circleDay`: apply pending `work.update` ops over the shown work (both server works and `op:` entries) so the edit shows
   immediately, marked pending like other queued items.
3. UI: `IconButton(tooltip: 'تعديل العمل', icon: Icons.edit_outlined, color Brand.navy)` beside the delete icon; opens a dialog/sheet
   prefilled with the work's surah/from/to (Quran measure), pages amount, and note; book/pages measures edit their own fields. Brand colors
   only (`Brand.*`, `StatusColors` for status meaning). After saving: toast 'حُفظ التعديل', and reload like `_afterVoid` does.
4. A version conflict (server returns conflict) uses the existing conflict review flow — no new UI.

Tests first: local_views (edit overlay for server work and op: work), offline_actions (each of the states), and a widget test that the
edit icon shows beside the delete icon. `flutter test` + `flutter analyze` clean.
