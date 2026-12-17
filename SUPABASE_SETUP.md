# Supabase Setup

PhoneStock uses Supabase Auth, Postgres, and a private Storage bucket. The Flutter client accepts only `SUPABASE_URL` and a publishable key through Dart defines. Never put a service-role/secret key in the app or repository.

## Current connection state

- Workspace MCP endpoint: `https://mcp.supabase.com/mcp` in `.mcp.json`.
- Supabase MCP tools are authenticated and list two projects.
- `supabase/.temp/project-ref` identifies a different project (`gfhegqgvhortblrpcocu`); read access to it was denied. Do not deploy these migrations to either visible project as a substitute.
- The local linked project, remote migration state, and remote RLS/storage policies remain unverified.

## Configure and deploy

1. Restore authorized Supabase MCP/CLI access to the intended project and verify the exact project reference and owner.
2. Back up the remote database and review both files in `supabase/migrations/` with the project owner.
3. Inspect existing tables, applied migrations, grants, RLS policies, RPCs, and Storage policies before applying anything.
4. Review and correct authorization findings in `PROJECT_AUDIT.md`, especially direct table writes for sales/activity, `SECURITY DEFINER` functions, operation idempotency, and Storage upsert permissions.
5. Apply migrations only to the verified project after confirming the backup is usable. Then run advisors and test two separate authenticated member accounts.
6. Create/configure the `device-images` bucket as private and verify member-only read/write/update behavior.
7. Set app values at build/run time:

```sh
flutter run \
  --dart-define=SUPABASE_URL=https://<project-ref>.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=<publishable-key>
```

Never commit the real project key. Do not claim remote integration works until login, store membership, invitation acceptance, sales contention, and private image access have been exercised against the intended project.
