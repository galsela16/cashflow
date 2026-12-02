# Shared household pilot — release gates

Status: implemented on feature/shared-household, NOT deployed. Existing personal home ledger remains unchanged.

## Implemented
- Hebrew responsive household page, linked from the existing home dashboard.
- Individual authenticated accounts join one couple household via single-use invitation; expiry 48h, rotation invalidates old code.
- New shared/private income and expense ledger, integer ILS cents, categories and date.
- Equal, percentage and exact-amount split; odd cent assigned to partner.
- Cumulative debt and settlement records excluded from budget totals.
- Private receipt photos (JPEG/PNG/WebP, max 5MB) with 60-second signed links.
- Creator-only deletion; shared partner read access; personal rows readable only by author.
- Pagination for complete totals. Explicit manual refresh and refresh when returning to tab.

## Apply in staging
1. Use a staging copy of Supabase and replace the public project URL/anon key in household.mjs for preview. Never use service-role credentials in browser code.
2. Apply 20261202_shared_household.sql, then 20261203_household_receipts.sql.
3. Run node household.test.mjs.
4. Use three distinct test accounts A/B/C: A creates home and invites B; C must not read rows/receipts, write to their home, or redeem a used invite. Verify direct API calls, not only hidden UI.
5. B must not read A's personal rows or receipts, or delete A's shared entries. Attempt direct table inserts/updates and invalid-payer RPC calls; expect rejection.
6. Concurrent invite redemption must admit at most one partner. Check expired, rotated and reused invite codes.
7. Record 100.01 split equally (owner 50.00 / partner 50.01), settle 50.01, confirm zero debt and expense stays 100.01. Test payments in both directions and cross-month carry.
8. Test receipt access, upload failure after successful entry, mobile camera, signed-out login, two browsers, refresh, and no receipt caching by the existing service worker.
9. Validate backup/restore and rollback before applying in production. Deploy frontend only after DB verification.

## Validation performed
Calculation assertions executed successfully in Node REPL (currency validation, rounding, both settlement directions, cross-month debt, personal exclusion, income exclusion from debt). UI JS syntax parsed. No live database migration, RLS execution, browser end-to-end or production deployment has been performed.

## Outstanding
- Receipt OCR and user-confirmed extraction are NOT implemented; currently photo attachment + manual entry.
- Bank/card import is NOT implemented (later phase).
- Recurring transactions, edit-in-place, leaving/changing partners, account deletion and receipt retention cleanup need design/implementation.
- No automatic legacy import: prevent duplicate counting by keeping the new ledger distinct. Plan an idempotent migration and unified home dashboard before general release.
- No subscription enforcement added here: the overall SaaS server entitlement work remains outstanding.
- Refresh is on demand/tab focus, not realtime push.
- Deleting an entry makes its receipt unreadable via entry RLS, but does not purge its storage object; implement retention cleanup.
- Receipt upload failure preserves the successful entry; retry attachment flow remains to add.
- Household name and partner labels are used instead of exposing account emails.
