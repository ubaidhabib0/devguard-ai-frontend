# DevGuard AI frontend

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
