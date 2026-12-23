# Target: Supabase (hosted backend)

For `deploy.backend_platform: supabase`, in either mode (design-architecture → FOLDER_STRUCTURES §15). Supabase holds the database, auth, storage and edge functions; the web app still deploys to its own `deploy.target` (often vercel.md), after this step.

1. **Files:** `supabase/config.toml` (local stack and auth settings), `supabase/migrations/*.sql`, `supabase/functions/<name>/`, `supabase/seed.sql` (local and test only, never applied to staging or production). **One Supabase project per environment** (staging, production), created in the region approved at G1; the CI job picks the project by its ref.
2. **CI steps** (a `backend-platform` job before the app deploy; production only in the protected production job after G3):
   ```bash
   npx supabase link --project-ref "$SUPABASE_PROJECT_REF"        # per environment; uses SUPABASE_ACCESS_TOKEN and SUPABASE_DB_PASSWORD
   npx supabase db push --dry-run                                  # prints the pending migrations into the job log
   npx supabase db push                                            # applies them; never --include-seed outside local
   npx supabase functions deploy --project-ref "$SUPABASE_PROJECT_REF"
   npx supabase gen types typescript --linked > /tmp/db.types.ts && diff -q /tmp/db.types.ts packages/contracts/db.types.ts
   ```
   On every PR (no deploy): start the local stack in the job, `supabase db reset`, `supabase test db` (pgTAP, every RLS policy), and regenerate the types against the committed ones. The migrations are the same files on staging and production, applied in the same order.
3. **Secrets** (by name, in the CI environment of each stage): `SUPABASE_ACCESS_TOKEN` (a personal or machine access token of the human who owns the projects), `SUPABASE_PROJECT_REF`, `SUPABASE_DB_PASSWORD`. App variables: `SUPABASE_URL` and `SUPABASE_ANON_KEY` (may ship to clients), `SUPABASE_SERVICE_ROLE_KEY` (server and edge functions only, never in a client build). Newer projects call the keys *publishable* and *secret*; the same rules apply. Edge-function secrets are set from CI with `supabase secrets set`, values from the CI store.
4. **Health and smoke:** after the push, `curl -fsS "$SUPABASE_URL/auth/v1/health" -H "apikey: $SUPABASE_ANON_KEY"`; a `health` edge function that checks the database returns 200; and one RLS smoke check: a protected table read with only the anon key returns no rows. Then the app's own `deploy.health_path`.
5. **Rollback:**
   - **Migrations roll forward.** The CLI has no down-migrations: write a new migration that reverses the change, reviewed like any other, and push it. Keep migrations expand → migrate → contract, so the previous app version still works while a fix is prepared.
   - **Edge functions:** check out the previous release tag and run `supabase functions deploy` from that tag in CI.
   - **Data:** restore a daily backup, or use **point-in-time recovery (PITR)**. Both depend on the tier: the free tier has no PITR and pauses inactive projects; production needs a paid tier, and PITR is a paid add-on. The tier and PITR are a **cost item at G3** (decision-policy: spending). Without PITR, say what can be lost (up to a day of data) in `RELEASE.md › Rollback`.
6. **Bootstrap** (the human, in `BOOTSTRAP.md`): create the staging and production projects in the approved region and tier; enable PITR if approved; create the access token; set the auth site URL, redirect URLs and the SMTP sender per environment; expose through the Data API only the schemas the clients use (as-infrastructure mode: none); add the CI secrets by name; protect the production environment in CI.

Rules: the workstation never runs `supabase db push`, `supabase functions deploy` or `supabase secrets set` against a hosted project (`guard-prod.sh`); locally the stack is started only through `infra:up` (setup-docker → LOCAL_SERVICES.md). Dashboard edits to the schema or policies are forbidden: every change is a migration, so staging and production never drift. Take a backup (or note the PITR point) before every production push.
