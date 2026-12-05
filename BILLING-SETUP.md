# Freemium billing rollout

Prepared implementation; **do not deploy the frontend before the database migration and both functions are live**.

| Plan | Monthly total (ILS, tax included) | Access | Live Paddle price |
|---|---:|---|---|
| Free | 0 | Own household dashboard and income/expenses | None |
| Basic | 39 | All available household tools and partner sharing | `pri_01m8xxhnvxgkg11bgcyyn33000` |
| Pro | 59 | Basic plus available business tools | `pri_01m8xxk8sxw2ajp8hev785w4a6` |

Permanent pilot Pro access is preserved. Old Paddle prices are not modified. Existing valid legacy paid plans remain supported by the entitlement fallback. Existing trials become Free; their stored rows are retained. A partner of a paid household receives Basic household access, never the payer's business access. Feature gates are restrictive RLS policies layered over existing ownership/privacy policies.

## Required deployment

1. Read the live schema and triggers with `supabase/checks/subscription_preflight.sql`. Confirm the existing lifetime and server-entitlement migrations were applied, the `scope` fields on bank accounts and snapshots exist, and inspect any extra security-definer functions for bypasses.
2. Apply `supabase/migrations/20261207_freemium_billing.sql` once. It is transactional and does not delete user data. The previous migration `20261206_server_entitlements.sql` is required. New users resolve to Free even if the legacy signup trigger still writes `trial`.
3. Set Edge Function secrets in Supabase: `PADDLE_API_KEY`, `PADDLE_CLIENT_TOKEN` (public live frontend token), `PADDLE_WEBHOOK_SECRET`, and `APP_ORIGIN=https://cashflowhq.app`. Never put API keys, webhook secrets or service-role keys in this repository. Supabase supplies `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY`.
4. Deploy `create-checkout` and `paddle-webhook` from this repository. Both disable gateway JWT checks in `supabase/config.toml`: checkout verifies the supplied JWT with `auth.getUser`; webhook validates Paddle's HMAC over the raw body and a 5-minute timestamp window.
5. Configure Paddle to send subscription lifecycle events to `https://zvrvlogqjzpnojfzbapu.supabase.co/functions/v1/paddle-webhook`. Keep the existing notification destination until its purpose is understood. Configure an approved default payment-link domain/page in Paddle. No customer must be charged just to test the integration.
6. Test the deployed functions and notification delivery. The backend re-fetches the current Paddle subscription and initial completed transaction, validates the server-created checkout binding, whitelists price IDs, and applies monotonic provider timestamps.
7. Deploy frontend only after server verification. Verify Free, Basic, Pro, paid partner, unrelated user, expired subscription and pilot accounts. Verify checkout opens the correct ILS total without completing a real purchase. Test mobile modal and refresh after a verified webhook.

## Deliberate limits / follow-up

- An existing subscriber is blocked from purchasing a second subscription. Plan changes and cancellation management need the existing subscription management flow connected; this change does **not** automatically charge a prorated upgrade.
- Only the two new Live prices grant access via this new webhook handler. Existing legacy subscriptions continue through the previous integration and subscription rows. Inspect that integration before replacing it.
- The new webhook needs a real server-created checkout reference; a generic simulator payload without this reference is intentionally rejected.
- One unconsumed checkout is reserved per user for 24 hours; plan switching during an unfinished checkout is blocked to avoid duplicate subscriptions. Failed reservations without a transaction can be retried after 2 minutes.
- No live schema or deployed-function verification has been completed without Supabase access. Automated tests use PostgreSQL in PGlite with fixture tables, not production data.

## Verification

`npm ci && npm test`

The tests execute the prior and new SQL migrations, then exercise actual RLS under an authenticated role: Free CRUD restrictions, Basic business denial, partner inheritance, cross-user isolation, service-only billing writes, cancellation ordering and lifetime access. Billing tests verify approved price matching, raw-body HMAC verification, tamper rejection and timestamp expiry. Existing household arithmetic tests are retained.
