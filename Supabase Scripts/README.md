# Supabase SQL Scripts

Run these scripts in the **Supabase SQL Editor** for project `ilvfxxfuxglsjzzogbwm` (each script is idempotent and safe to re-run).

| Script | Purpose | When to Run |
| :--- | :--- | :--- |
| [supabase_cloud_sync.sql](file:///C:/OCD/Supabase%20Scripts/supabase_cloud_sync.sql) | Sets up `public.player_cloud_saves` with Row Level Security (blocks direct anon table access) and creates the `SECURITY DEFINER` RPCs (`bento_sync_push`, `bento_sync_pull`, `bento_sync_delete`) keyed by SHA-256 hashed Chef Sync Codes (`BENTO-XXXX-XXXX-XXXX`). | Run once to enable cross-device cloud save & continuation. |
| [supabase_leaderboard_cleanup.sql](file:///C:/OCD/Supabase%20Scripts/supabase_leaderboard_cleanup.sql) | Purges duplicate/lower score rows in `public.bento_leaderboard` per `(player_name, country_code, game_id)`, creates a unique index to prevent future duplicates, and installs the atomic `bento_submit_score` upsert RPC. | Run once to clean existing duplicates and enforce 1 best score per player per game. |
| [supabase_promo_items.sql](file:///C:/OCD/Supabase%20Scripts/supabase_promo_items.sql) | Creates `public.app_promo_items` with RLS (anon read-only for `is_visible = true`, HTTPS-only URLs) and seeds `WahSey`, `Jalanly`, and `EatTravelShiok.com` with `is_visible = false`. | Run once; then toggle `is_visible = true` in **Supabase Table Editor** whenever an app or blog is ready to appear in Settings → **MORE FROM RUIROUTE**. |
| [supabase_keepalive_rpc.sql](file:///C:/OCD/Supabase%20Scripts/supabase_keepalive_rpc.sql) | Creates single-row `public.keepalive_heartbeat` (RLS locked) and `SECURITY DEFINER` RPC `bento_keepalive_ping(p_source)` that performs a real Postgres write on every cron ping. | Run once right after restoring a paused project so `.github/workflows/supabase_keepalive.yml` (and any external cron backup) keeps Postgres active even with zero players. |

## Zero-Player Keep-Alive Setup

1. Restore project `ilvfxxfuxglsjzzogbwm` once in the Supabase Dashboard.
2. Run [supabase_keepalive_rpc.sql](file:///C:/OCD/Supabase%20Scripts/supabase_keepalive_rpc.sql) in the **Supabase SQL Editor**.
3. **GitHub Actions** ([supabase_keepalive.yml](file:///C:/OCD/.github/workflows/supabase_keepalive.yml)) runs every 2 days at `04:23 UTC` once pushed to `https://github.com/indexlab1412/bentoflex`.
   - Optional secrets in GitHub Repo Settings → Secrets → Actions: `SUPABASE_URL`, `SUPABASE_ANON_KEY`.
   - Trigger **Actions → Supabase Free-Tier Keep-Alive → Run workflow** once to verify green status.
4. **Recommended Backup (against GitHub's 60-day inactivity cutoff)**: Add a free job on `cron-job.org` (every 2 days) sending:
   - **Method**: `POST`
   - **URL**: `https://ilvfxxfuxglsjzzogbwm.supabase.co/rest/v1/rpc/bento_keepalive_ping`
   - **Headers**: `apikey: <your sb_publishable_... key>` and `Content-Type: application/json`
   - **Body**: `{"p_source":"cron_job_org"}`
