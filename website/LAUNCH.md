# Repvel website launch

Checked December 15, 2026. The checkout contains the site and its database migration. The original hosted URL required a login. The selected Sites account could not resolve the project in [the manifest](.openai/hosting.json). This checkout has not been published.

## Reproduce the local checks

Run from `website/` using Node 22.13 or newer with dependencies installed.

```sh
npm run lint
./node_modules/.bin/tsc --noEmit
node --test tests/*.test.mjs
npm run build
node scripts/check-launch.mjs
```

The last command starts the built Worker on loopback, migrates a temporary D1 database, checks the pages and signup behavior, then removes its temporary state. For manual inspection, see the local D1 setup and preview commands in [README](README.md). Use fictional addresses in local tests.

## Before making the site public

1. Find Repvel in its original ChatGPT workspace. Verify that the project ID matches the manifest and compare the hosted source with the local changes before publishing. Check whether there are existing signups. Preserve any existing database and avoid overwriting newer work. If the project cannot be recovered, use a new private Sites project with owner approval, keeping the original checkout and project identity intact.
2. Use a server-backed deployment with a D1 binding named `DB`. The [signup handler](app/api/waitlist/route.ts) needs the [beta_signups migration](drizzle/0000_chemical_vampiro.sql). Confirm the migration is applied once. Uploading only static assets would leave signup unusable. Check that the owner can review signups and handle removal requests privately.
3. Confirm ownership of the domain in the registrar account. Verify the [contact and origin](app/site.ts). If the origin changes, update [robots.txt](public/robots.txt), [sitemap.xml](public/sitemap.xml) and [the checks](scripts/check-launch.mjs) together.
4. Configure [email forwarding](https://kb.porkbun.com/article/10-how-to-set-up-email-forwarding-service) for the public support address. Test from a separate sender. Check the reply address before answering users. Forwarding alone only handles incoming mail.
5. Review [support](app/support/page.tsx) and [privacy](app/privacy/page.tsx) against the release build and actual provider settings. Confirm the waitlist removal process, deletion when the beta ends, and support-message retention. Record the review date on the policy. See [Apple’s privacy guidelines](https://developer.apple.com/app-store/review/guidelines/#privacy).
6. Obtain the owner’s approval for the public audience, registration of the custom domains and DNS changes. Keep the previous deployed version and DNS values available for rollback.

## Connect and verify

- Verify that the selected project permits public access and custom domains. Publish the tested version with public access after approval. Check the generated address while signed out. A login page blocks launch.
- Follow [Sites custom domain setup](https://learn.chatgpt.com/docs/sites/managing-a-site). Add `repvel.app` and copy the exact records shown into [Porkbun DNS](https://kb.porkbun.com/article/231-how-to-add-dns-records-on-porkbun). Preserve mail records and unrelated verification records. Refresh the domain status until DNS and HTTPS are active.
- Set up an HTTPS-capable permanent redirect from `www.repvel.app` to the root domain, preserving the path and query. A DNS alias on its own does not redirect a browser.
- Run `node scripts/check-launch.mjs --live` for read-only checks. Test the phone menu, sample replay, FAQ, report download, privacy link, contact link and return to the waitlist while signed out.
- With approval, submit one controlled test address twice. Check that only one entry exists, then remove just that test entry. Signup stores the address and time. Invitations are sent separately.
- If the public flow fails, pause recruiting, restore the previous version or access setting as appropriate, and preserve the waitlist. Avoid rerunning migrations or deleting the database.
