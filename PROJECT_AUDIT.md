# PhoneStock Project Audit

Audit date: 2026-12-13 (workspace client date)

## Product and architecture

PhoneStock is an Arabic-first, RTL Flutter application for two equal store partners to track each physical phone independently, including inspection, acquisition costs, reservations, sales, images, QR lookup, reports, and offline work. The implementation uses feature-oriented Dart code, Drift/SQLite locally, Supabase Auth/Postgres/Storage remotely, and a local durable operation table. Android and iOS project scaffolds are present.

## Forensic evidence and handover point

- The repository contains substantial feature code plus two versioned SQL migrations, six test files, a plan, and README. The README and plan disagree about completion; the source is the authority for this audit.
- Git status, branch, and commit history cannot be recovered: `.git` exists as an empty/unusable directory and Git reports `fatal: not a git repository`. The exact Copilot stopping commit/point therefore cannot be established from this workspace. The observable stopping point is an MVP implementation with local feature breadth, partial server RPCs, and no complete remote synchronization/download path.
- Workspace `.mcp.json` names a Supabase MCP endpoint. Supabase MCP tools are available and authenticated, but the linked local project ref (`gfhegqgvhortblrpcocu`) is not in the two projects visible to this MCP identity; `get_project` for the linked ref returns permission denied. No remote schema or deployment state was verified.
- `flutter pub get` completed successfully; `flutter analyze` reports no issues; `flutter test` passes all 20 tests. These commands required allowing the SDK to update its cache. No Android/iOS device build or remote integration test was performed.

## Feature status

| Feature | Status | Evidence and gaps |
|---|---|---|
| Flutter app shell/navigation | IMPLEMENTED BUT NOT VERIFIED | `lib/app.dart` builds a five-destination shell and auth/store gates. Store selection is scoped to the current user to avoid reuse after account changes. No route restoration/deep-link flow. |
| Arabic/English and themes | PARTIALLY IMPLEMENTED | Theme selection updates app state and persists; locale selection changes direction and persists. Arabic is the only completed content localization; English strings and platform layout verification remain. |
| Auth/session | IMPLEMENTED BUT NOT VERIFIED | Supabase email/password, reset, event stream, and SDK persisted session. No remote auth test; client requires remote configuration to enter the app. |
| Store creation/membership/invitation | IMPLEMENTED BUT NOT VERIFIED | RPC-backed store and invite calls, token hash/email validation in SQL. No delivery channel for returned invitation token, no remote validation; invitation SQL needs concurrency/privilege review. |
| Individual inventory CRUD/search/status | IMPLEMENTED BUT NOT VERIFIED | Drift models/repository, unique per-device UUID/internal code, list/detail/form/search. Internal code allocation is not concurrency-safe across concurrent local creates; remote sync payloads appear incomplete. |
| Inspections | PARTIALLY IMPLEMENTED | Inspection rows and a UI exist. The UI offers an incomplete status vocabulary and verification-source choices omit unknown; updates overwrite current checks rather than preserving inspection history. |
| Images/camera | PARTIALLY IMPLEMENTED | Capture/gallery, local copies, and image rows/queue exist. Compression dependency is not used in the reviewed form; upload idempotency/authorization and download are incomplete. |
| QR | IMPLEMENTED BUT NOT VERIFIED | QR encoding and scanner/local lookup are present, opaque payload uses internal code. No direct evidence of QR shown on every device detail/print; no widget/device verification. |
| Reservations | IMPLEMENTED BUT NOT VERIFIED | Local repository/UI and server reservation RPCs exist. Remote operation integration and transition edge cases are unverified. |
| Sales | PARTIALLY IMPLEMENTED | Local transaction and server row lock/unique sale constraint/RPC exist. Remote RPC is not the only exposed write route; ordinary table policy may permit direct sale writes. Offline competing sales require reconciliation, not just local prevention. |
| Finance/reports/dashboard | IMPLEMENTED BUT NOT VERIFIED | Integer centime fields and repository calculations/report UI exist. Form input normalization strips non-digits and has no clear DZD-to-centime conversion, risking amounts entered at the wrong scale. |
| Activity history | PARTIALLY IMPLEMENTED | Local event records and remote read-only RLS policy. Local rows are not protected from ordinary app/database edits; some mutations may not be logged. |
| Durable sync/conflicts | BROKEN | Queue, connectivity listener, and basic retry/conflict states exist. No download/apply-remote path, no complete operation payload contract/idempotent server ledger. Crashed `uploading` rows are stranded. Conflict “keep remote” merely marks local operation synced and does not reconcile local state. |
| Supabase schema/RLS/storage | PARTIALLY IMPLEMENTED | Two migrations define tables, RLS, RPCs, and private image bucket policies. Not deployed/inspected; no advisor result. Need review direct write grants/policies, RPC authorization and idempotency, image upsert policy, and sync operation store scoping. |
| Backup/restore | PARTIALLY IMPLEMENTED | Restore now rejects unsafe archive paths, checks SQLite integrity and expected schema, stages image files, closes Drift, and attempts rollback on a failed swap. Backup creation still copies a live database file rather than making a consistent SQLite snapshot; crash-safe atomic directory/database replacement and user-facing restart recovery need verification. |
| Tests | IMPLEMENTED BUT NOT VERIFIED | `flutter test` passes 20 tests and includes local repository, mock auth/store, widget, and backup-path checks. Coverage is not comprehensive across all required features and no remote/platform integration tests ran. |
| Android/iOS | IMPLEMENTED BUT NOT VERIFIED | Platform folders and native project configuration exist; no builds, signing, device, permission, or iOS camera verification performed. |

## Data model and quality findings

- Drift schema v1 includes stores, members, devices, images, checks, reservations, sales, expenses, activity, and sync operations. It has no migration strategy beyond initial create, and local store ownership/auth state is not reconciled.
- Local `Devices.internalCode` is globally unique and store IDs are not part of some local lookups. Several important server tables lack visible stable operation uniqueness constraints.
- Monetary storage uses integer columns, but UI parsing semantics need alignment with centimes. Avoid silently accepting malformed or negative amounts.
- Server policies permit broad member `FOR ALL` operations on multiple business tables; sales and immutable logs should be writable only through constrained RPCs/triggers. Security-definer functions need function-by-function privilege and search-path review.
- Storage is configured private and member checks are present. The upload code uses `upsert: true`, while the shown storage policies do not define UPDATE; replacement retries may fail.
- The app is intentionally gated on Supabase configuration, so local-only operation without a remote project cannot currently be used for onboarding/testing.

## Recommended implementation order

1. Make the Flutter toolchain writable/available and run analyze/tests; fix baseline failures.
2. Finish local backup/restore: take a consistent SQLite snapshot, make restore crash-safe, and test restore rollback; verify monetary input units.
3. Fix sync lifecycle (reclaim stale uploads), idempotency, complete entity payloads, remote download, and safe conflict resolution.
4. Harden server write paths and RLS; inspect/deploy only after access to the exact linked project is restored and schema reviewed.
5. Complete inspection history, image compression/upload/download, and reservation/sale edge cases.
6. Complete English translation and platform checks; theme, locale preference, and LTR direction wiring are implemented.
7. Expand feature tests and perform two-member remote tests after access is available.

## Security and external blockers

No service-role credentials were found in source snippets reviewed; the app takes a publishable key from build-time values. The linked Supabase project is inaccessible to the active MCP identity, so remote state, logs, advisors, policies, deployment, and integration tests remain unverified. Do not deploy to the other visible projects as a substitute.
