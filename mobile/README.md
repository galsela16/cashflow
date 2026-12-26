# CashflowHQ mobile foundation

The app is a free download. Basic and Pro are recurring subscriptions. The current web app and Paddle checkout are **not** a store purchase implementation; do not submit or enable that checkout in store builds.

## Local development on a Mac

1. Install Node 22+, Xcode and Android Studio.
2. In `mobile/`, run `npm install`, then `npm run build:web`.
3. Run `npx cap add ios` and `npx cap add android`, then `npm run sync`.
4. Use `npm run open:ios` or `npm run open:android` to test on actual devices.

`build:web` copies the web frontend into `www`, makes root asset URLs relative, and omits the browser service worker. Native projects are generated locally and excluded from Git until signing identifiers and app behavior are finalized. The `appId` is a proposed identifier; confirm ownership before creating store records.

## Before store submission

- Implement StoreKit and Google Play Billing subscriptions, server receipt verification and restore purchases. Keep Paddle for the web only. Do not unlock access from a client callback.
- Add working privacy policy and terms URLs, in-app account deletion, subscription management, and accurate privacy disclosures.
- Test registration, sign-in, subscription changes, household sharing, PDFs, uploads, calendar and offline/error states on iPhone and Android.
- Bundle external runtime libraries or provide a reliable loading/error state. The current frontend still loads Supabase, XLSX and PDF scripts from CDNs.
- Provide store screenshots, description, reviewer demo account, and developer account details.

Apple may reject a thin web wrapper; the native release must offer a polished mobile experience and meaningful device integration. This folder is a build foundation, not a submission-ready binary.
