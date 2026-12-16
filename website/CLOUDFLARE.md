# Repvel releases with Wrangler

**December 15, 2026 · Migration started.** The public domain and waitlist are still on Sites. The preview database has been initialized. See the [handoff](../Docs/NOW.md) before running setup commands. The owner must approve the preview, the migration and subsequent production releases. Run commands from `website/` with Node 22.13+ and installed dependencies. Use the repository's Wrangler. No Codex session or Git push is needed for Cloudflare releases.

## Routine updates after migration

1. Review the website diff, commit the intended files and run `npm run cf:check`. This builds locally, checks lint, types and tests, exercises two temporary local databases and runs Wrangler with `--dry-run`. It needs no account.
2. Report the commit from `git rev-parse HEAD` and the proposed target. Use the approved hash in place of `COMMIT` below. Run only the authorized command.

| Target | Command | Destination |
| --- | --- | --- |
| Public test site | `npm run cf:deploy -- preview --publish=COMMIT` | `repvel-preview.<account-label>.workers.dev` |
| Production | `npm run cf:deploy -- production --publish=COMMIT` | `repvel.app` and `www.repvel.app` |

3. Confirm the reported URL and version. Inspect the mobile menu and demo signed out. The automated remote checks use GET requests and a zero-row D1 schema query. They never submit a live signup. Report any failed verification separately from upload status. Check the active Cloudflare version before retrying a failed command.

The [release script](scripts/cloudflare.mjs) requires the approved commit at HEAD and a clean `website/` directory. Changes elsewhere in the repo can remain. It builds a fresh copy, binds `DB` to the existing database for that target, runs local checks, then deploys it. The [Worker](worker/index.ts) returns the full revision in `X-Repvel-Release` so an older deployment cannot pass verification. Remote migrations and domain changes are separate operations. The Sites manifest and starter build remain usable.

## First setup

### Account and preview

1. Use an owner-controlled [Cloudflare account](https://dash.cloudflare.com/). The owner runs `npx wrangler login` and approves the browser prompt. Check `npx wrangler whoami` privately. Use the same local OS account for subsequent releases. Reauthorize if the session expires. Keep credentials out of chat, source and project settings.
2. Choose the account's [workers.dev subdomain](https://developers.cloudflare.com/workers/configuration/routing/workers-dev/). Create the ignored file `.env.repvel` locally with just these two values. Use the account ID, distinct from the zone ID.

   ```dotenv
   CLOUDFLARE_ACCOUNT_ID=replace_with_32_hex_characters
   REPVEL_WORKERS_SUBDOMAIN=replace-with-account-label
   ```

3. Confirm that the Worker names `repvel-preview` and `repvel-production` are unused or belong to this project. For manual database commands, set the same account ID in the shell. Inspect the list first. If a target already exists, verify its identity and schema before proceeding. Only initialize **new, empty** databases. Never replay this SQL on Sites.

   ```sh
   export CLOUDFLARE_ACCOUNT_ID=replace_with_the_same_account_id
   npx wrangler d1 list
   npx wrangler d1 create repvel-waitlist-preview --no-update-config
   npx wrangler d1 execute repvel-waitlist-preview --remote --file=drizzle/0000_chemical_vampiro.sql
   ```

4. Use the preview command above. This publishes a **public** URL with a separate D1 database. A noindex header discourages indexing but grants no privacy. Keep real signups out of preview. Confirm performance and CPU usage against [Workers limits](https://developers.cloudflare.com/workers/platform/limits/) before deciding on a plan. Review the [privacy copy](app/privacy/page.tsx) for the new hosting arrangement before switching traffic.

### Production and waitlist

1. After preview passes and migration is approved, check the account and existing databases again. Create the production database once, then publish the first production Worker before attaching any domains.

   ```sh
   npx wrangler d1 create repvel-waitlist-production --no-update-config
   npx wrangler d1 execute repvel-waitlist-production --remote --file=drizzle/0000_chemical_vampiro.sql
   npm run cf:deploy -- production --publish=COMMIT --first-install
   ```

   The first install disables workers.dev and defers the public check. Use this flag only for initial installation. It can update an existing Worker if the name is already in use.

2. With separate approval, use the current Sites project's private database tools to obtain **all** `beta_signups` rows, including any additional pages. Verify that the export and import path is available before changing DNS. Transfer only `email` and `joined_at` (Unix seconds) to production D1 through a private, reviewed import. Keep records outside the checkout, logs and chat. Use email as the unique key, preserve the earliest timestamp on duplicates and honor removal requests. Verify privately by comparing records and report only totals. Never send invitations as part of migration.

### Domain cutover and recovery

1. Back up the complete Porkbun zone and verify the existing Sites deployment is still available. [Worker Custom Domains](https://developers.cloudflare.com/workers/configuration/routing/custom-domains/) require an active Cloudflare zone. On Free or Pro, use [full DNS setup](https://developers.cloudflare.com/dns/zone-setups/full-setup/setup/). Porkbun remains the registrar. Review DNSSEC and any DS records before changing nameservers.
2. Recreate **all** existing DNS records in Cloudflare. Verify the [Zoho MX, SPF, DKIM and verification records](LAUNCH.md#mail), Sites verification records and other subdomains against the backup. Keep current Sites web records DNS-only for the nameserver transition. With approval, change nameservers at Porkbun. Wait for zone activation and check website, HTTPS and mail records before switching hosts.
3. In the Cloudflare dashboard, attach both `repvel.app` and `www.repvel.app` to `repvel-production` as Custom Domains. Resolve only the conflicting web records during the switch, including the old www CNAME. Confirm certificates, then run `node scripts/check-launch.mjs --live FULL_COMMIT_SHA`. Recheck Zoho records and DNSSEC. Update the launch notes with the verified host and version.
4. Reconcile late signups from Sites again after propagation. The old Sites URL may still accept signups. Retain rollback access until the owner approves retiring the old form and disposing of superseded data in line with retention commitments.
5. For a bad code release, restore the previous compatible Worker version in Cloudflare and verify its revision. For a failed cutover, restore the saved Sites web records in the active zone if Sites is still serving those hostnames. Reconcile signups from both sides before retiring either. Never roll back the waitlist with the code.
