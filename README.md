# DevGuard AI frontend

**Live application:** [Open DevGuard AI](https://devguard-ai-frontend-seven.vercel.app/)

The Next.js 16 dashboard hosts registration, assessments, history, and reports. Deploy this repository to a host that runs Next.js request rewrites. The browser sends API requests to its own origin, and Next.js forwards them to the FastAPI service.

| Setting | Value |
| --- | --- |
| Runtime | Node.js 24 |
| Install | `npm ci` |
| Build | `npm run build` |
| Start | `npm start -- --hostname 0.0.0.0` |
| Build environment | `BACKEND_URL=https://api.devguard.example.com` |

Set `BACKEND_URL` before the build to the backend origin, without an `/api` suffix. Rebuild when that origin changes. Docker deployments can use `--build-arg BACKEND_URL=...`. Configure the exact public frontend origin as the backend’s `PUBLIC_ORIGIN` so its session cookies and origin checks work through the proxy. Database and provider credentials belong in the backend or database deployment environment.

For local development, run `npm ci` and `npm run dev`. The defaults are `http://localhost:3000` for the frontend and `http://127.0.0.1:8000` for the backend. To change the development API origin, copy `.env.example` to `.env.local` and edit `BACKEND_URL`.

Run `npm run lint`, `npm run typecheck`, and `npm run build` to verify the frontend. After deployment, check `/api/v1/health` on the frontend hostname and test sign-in and a ZIP upload from the browser. The host must allow request bodies large enough for the app’s 15 MiB ZIP limit. A platform with a smaller hard limit will reject larger uploads at its edge.

## Security behavior

- Session cookies stay HttpOnly; the frontend never copies them into browser storage. A protected API response with status 401 clears the signed-in view. Account changes reset private component state so one person's cached assessments are not displayed to the next person using the browser.
- HTML is dynamically rendered with a fresh script/style nonce and a strict Content Security Policy. Do not cache the HTML at a CDN or turn this app into a static export: doing so breaks nonce matching. JavaScript and CSS build assets can still be cached normally.
- Production responses include HSTS for this hostname, `nosniff`, frame restrictions, referrer restrictions, and a limited Permissions Policy. Serve production over HTTPS.
- API requests use the same origin and have a 90-second timeout (180 seconds for archive uploads). Submissions are not retried automatically because a timeout can happen after the backend has accepted an assessment; check history before submitting it again.
- Billing redirects accept only explicit HTTPS provider hosts: `getsafepay.com` for Safepay live checkout, `sandbox.api.getsafepay.com` for Safepay test checkout, and the default Stripe Checkout and Billing Portal hosts for the legacy integration. Provider, environment, and portal capability determine the allowed destination; arbitrary configured hosts are not trusted.
- Package names and versions are sent to OSV and public package registries during project checks. The project form discloses these lookups; source code is not sent to those services.

## Browser regression checks

After building, run `npx playwright install chromium` once, then `npm run test:e2e`. The tests start a local production server and mock API responses and hosted payment pages; they cover CSP enforcement and hydration, account isolation, expired sessions, hostile report text, billing flows and redirects, and invalid proxy responses. They never submit a real payment or contact a payment provider. They do not replace live tests of the backend, database, or payment provider. CI runs these checks on pushes and pull requests.

If using a preinstalled Chromium binary, set `PLAYWRIGHT_CHROMIUM_EXECUTABLE_PATH` to its absolute path. `BACKEND_URL` must be an HTTP(S) origin with no credentials, path, query string, or fragment; invalid values fail the build.

## Billing behavior

The public `/billing/plans` catalog supplies prices before sign-in. Signed-in users load `/billing/configuration`, which separately reports checkout, portal, and cancellation capabilities. Monthly/yearly selection survives sign-in; the customer must explicitly click Upgrade afterward. Missing configuration or a failed availability check keeps checkout disabled and provides a retry action. Test environments are clearly labeled. Payment card and bank details are entered only with the payment provider, never in this dashboard.

Checkout returns open the plans screen and call the authenticated `/billing/sync` endpoint. A return URL alone never changes the plan or proves payment. The frontend displays only the backend's authoritative entitlement, distinguishes signed but unpaid events from paid subscriptions, and polls briefly for delayed provider confirmation. Customers can refresh status again if confirmation is still pending. An owned, cancellable subscription must be reported by the backend before the cancellation control appears.

Cancellation requires an explicit confirmation describing its effects. The request remains pending until provider confirmation, and already verified paid access remains available through its confirmed end date. Cancellation does not automatically issue a refund. Failed payments, canceled checkout, expired checkout, and unavailable billing management have distinct states. Provider approval, merchant credentials, configured prices, and working signed webhook delivery are still required before live payments are available.

## Cross-platform distribution

See [distribution handoff](RELEASE.md) for exact successful CI evidence, download links, signing requirements and release gates.
