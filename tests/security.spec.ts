import { expect, test, type Page, type Route } from "@playwright/test";

const alice = {
  id: "alice", name: "Alice", email: "alice@example.test", subscription_tier: "free",
  scans_used: 1, scan_limit: 10, quota_resets_at: "2027-01-01T00:00:00Z",
  pro_until: null, billing_customer: false,
};
const bob = { ...alice, id: "bob", name: "Bob", email: "bob@example.test", scans_used: 0 };
const assessment = {
  id: "private-report", source_type: "zip", project_name: "Alice private project",
  source_reference: "project.zip", status: "completed", progress: 100,
  created_at: "2026-12-15T12:00:00Z", completed_at: "2026-12-15T12:01:00Z",
  error_message: null,
};
const overview = { total: 1, pending: 0, processing: 0, completed: 1, failed: 0, recent: [assessment] };
const configuration = {
  billing_enabled: false, reputation_enabled: false, provider: "stripe", provider_name: "Stripe", mode: "test",
  checkout_enabled: false, portal_enabled: false, cancel_enabled: false,
  plans: {
    monthly: { unit_amount: 599, currency: "usd", interval: "month", enabled: true },
    yearly: { unit_amount: 1390, currency: "usd", interval: "year", enabled: true },
  },
};
const json = (route: Route, value: unknown, status = 200) => route.fulfill({ status, json: value });

async function openSignIn(page: Page) {
  await page.getByRole("button", { name: "Sign in", exact: true }).first().click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Email address").fill("bob@example.test");
  await dialog.getByLabel("Password").fill("a-long-test-password");
  return dialog;
}

test("production CSP uses fresh nonces, hydrates the page, and blocks injected scripts", async ({ page }) => {
  await page.route("**/api/v1/**", (route) => json(route, { detail: "Sign in to continue." }, 401));
  const errors: string[] = [];
  page.on("pageerror", (error) => errors.push(error.message));
  const response = await page.goto("/");
  const policy = response!.headers()["content-security-policy"];
  const nonce = policy.match(/'nonce-([^']+)'/)?.[1];
  expect(nonce).toBeTruthy();
  expect(policy).toContain("'strict-dynamic'");
  expect(policy).toContain("frame-ancestors 'none'");
  expect(policy).not.toContain("'unsafe-inline'");
  expect(policy).not.toContain("'unsafe-eval'");
  expect(response!.headers()["strict-transport-security"]).toBe("max-age=31536000");
  expect(response!.headers()["cache-control"]).toContain("no-store");
  await page.getByRole("button", { name: "Sign in", exact: true }).click();
  await expect(page.getByRole("dialog")).toBeVisible();
  expect(errors).toEqual([]);
  expect(await page.locator("script:not([type='application/ld+json'])").evaluateAll((nodes) => nodes.every((node) => ((node as HTMLScriptElement).nonce ?? "").length > 0))).toBe(true);
  const second = await page.reload();
  expect(second!.headers()["content-security-policy"].match(/'nonce-([^']+)'/)?.[1]).not.toBe(nonce);

  // Deliver attacker-controlled markup in a real document response. Executing the
  // attack itself through DevTools evaluation is not a normal page script context.
  await page.addInitScript(() => {
    const state = window as unknown as { __cspViolations: string[] };
    state.__cspViolations = [];
    document.addEventListener("securitypolicyviolation", (event) => {
      state.__cspViolations.push(`${event.disposition}:${event.effectiveDirective}:${event.blockedURI}`);
    });
  });
  let originalPolicy = "";
  await page.route((url) => url.pathname === "/" && url.searchParams.has("csp-probe"), async (route) => {
    const original = await route.fetch();
    originalPolicy = original.headers()["content-security-policy"];
    const html = await original.text();
    const payload = '<script id="csp-script-probe">window.__devguardInjected = true</script>';
    const eventPayload = '<img id="csp-event-probe" src="data:image/png;base64,AA==" onerror="window.__devguardEventInjected = true">';
    const headers = { ...original.headers() };
    // A local, intercepted control response proves the payload is executable.
    // The application's production policy is never changed.
    if (new URL(route.request().url()).searchParams.get("csp-probe") === "control") {
      delete headers["content-security-policy"];
    }
    delete headers["content-length"];
    delete headers["content-encoding"];
    await route.fulfill({
      response: original,
      headers,
      body: html.replace("</head>", `${payload}</head>`).replace("<body>", `<body>${eventPayload}`),
    });
  });
  const probeResponse = await page.goto("/?csp-probe=1");
  expect(probeResponse!.headers()["content-security-policy"]).toBe(originalPolicy);
  await expect.poll(() => page.evaluate(() => (window as unknown as { __cspViolations: string[] }).__cspViolations)).toEqual(expect.arrayContaining([
    "enforce:script-src-elem:inline",
    "enforce:script-src-attr:inline",
  ]));
  const probes = await page.evaluate(() => {
    const state = window as unknown as { __devguardInjected?: boolean; __devguardEventInjected?: boolean };
    return { script: state.__devguardInjected, event: state.__devguardEventInjected };
  });
  expect(probes.script).toBeUndefined();
  expect(probes.event).toBeUndefined();
  await page.goto("/?csp-probe=control");
  await expect.poll(() => page.evaluate(() => {
    const state = window as unknown as { __devguardInjected?: boolean; __devguardEventInjected?: boolean };
    return { script: state.__devguardInjected, event: state.__devguardEventInjected };
  })).toEqual({ script: true, event: true });
});

test("switching accounts does not display the previous user's assessment data", async ({ page }) => {
  let current: typeof alice | null = alice;
  await page.route("**/api/v1/**", async (route) => {
    const path = new URL(route.request().url()).pathname;
    if (path.endsWith("/auth/session/logout")) { current = null; return route.fulfill({ status: 204 }); }
    if (path.endsWith("/auth/session/login")) { current = bob; return json(route, bob); }
    if (path.endsWith("/auth/me")) return json(route, current ?? { detail: "Sign in to continue." }, current ? 200 : 401);
    if (path.endsWith("/billing/configuration")) return json(route, configuration);
    if (path.endsWith("/assessments/overview")) return current?.id === "alice" ? json(route, overview) : json(route, { detail: "Temporary outage" }, 503);
    return json(route, { detail: "Not found" }, 404);
  });
  await page.goto("/");
  await expect(page.getByRole("link", { name: "Alice private project" })).toBeVisible();
  await page.getByRole("button", { name: "Sign out", exact: true }).click();
  await expect(page.getByRole("link", { name: "Alice private project" })).toHaveCount(0);
  const dialog = await openSignIn(page);
  await dialog.getByRole("button", { name: "Sign in", exact: true }).click();
  await expect(page.locator(".user-name")).toHaveText("Bob");
  await expect(page.getByText("Temporary outage", { exact: true })).toBeVisible();
  await expect(page.getByRole("link", { name: "Alice private project" })).toHaveCount(0);
});

test("an expired session clears protected views and prompts sign-in", async ({ page }) => {
  await page.route("**/api/v1/**", (route) => {
    const path = new URL(route.request().url()).pathname;
    if (path.endsWith("/auth/me")) return json(route, alice);
    if (path.endsWith("/billing/configuration")) return json(route, configuration);
    if (path.endsWith("/assessments/overview")) return json(route, overview);
    return json(route, { detail: "Sign in to continue." }, 401);
  });
  await page.goto("/");
  await expect(page.locator(".user-name")).toHaveText("Alice");
  await page.getByRole("link", { name: "Assessment history", exact: true }).click();
  await expect(page.getByText("Your session has expired. Sign in again to continue.")).toBeVisible();
  await expect(page.locator(".user-name")).toHaveCount(0);
  await expect(page.getByText("Sign in to run assessments and keep your reports together.")).toBeVisible();
});

test("untrusted findings are rendered as text and never execute", async ({ page }) => {
  const payload = '<img src=x onerror="window.__devguardInjected=true">';
  await page.route("**/api/v1/**", (route) => {
    const path = new URL(route.request().url()).pathname;
    if (path.endsWith("/auth/me")) return json(route, alice);
    if (path.endsWith("/billing/configuration")) return json(route, configuration);
    if (path.endsWith("/assessments/private-report")) return json(route, {
      ...assessment,
      results: { findings: [{ module: "security", severity: "high", title: payload, evidence: payload, recommendation: "Review this source", location: "main.py" }], notes: ["Static assessment only."] },
    });
    return json(route, overview);
  });
  await page.goto("/#history/private-report");
  await expect(page.locator("summary strong")).toHaveText(payload);
  await page.locator("summary").click();
  await expect(page.locator(".findings p").first()).toHaveText(payload);
  await expect(page.locator(".report-stack img")).toHaveCount(0);
  expect(await page.evaluate(() => (window as unknown as { __devguardInjected?: boolean }).__devguardInjected)).toBeUndefined();
});

test("billing rejects script URLs instead of navigating", async ({ page }) => {
  await page.route("**/api/v1/**", (route) => {
    const path = new URL(route.request().url()).pathname;
    if (path.endsWith("/auth/me")) return json(route, alice);
    if (path.endsWith("/billing/configuration")) return json(route, { ...configuration, billing_enabled: true, checkout_enabled: true });
    if (path.endsWith("/billing/sync")) return json(route, {
      verified: false, user: alice, reference: null, subscription_status: "none", cancel_at_period_end: false,
      cancellation_pending: false, can_cancel: false, current_period_end: null, checkout_status: null, payment_status: null,
    });
    if (path.endsWith("/billing/checkout")) return json(route, { url: "javascript:window.__devguardInjected=true" });
    return json(route, overview);
  });
  await page.goto("/#plans");
  await page.getByRole("button", { name: "Upgrade to Pro" }).click();
  await expect(page.getByText("The payment service returned an unexpected billing address. Please try again.")).toBeVisible();
  expect(await page.evaluate(() => (window as unknown as { __devguardInjected?: boolean }).__devguardInjected)).toBeUndefined();
  await expect(page).toHaveURL(/#plans$/);
});

test("a non-JSON proxy response gives a recoverable sign-in error", async ({ page }) => {
  await page.route("**/api/v1/**", (route) => {
    if (new URL(route.request().url()).pathname.endsWith("/auth/session/login")) {
      return route.fulfill({ status: 200, contentType: "text/html", body: "<html>Service starting</html>" });
    }
    return json(route, { detail: "Sign in to continue." }, 401);
  });
  await page.goto("/");
  const dialog = await openSignIn(page);
  await dialog.getByRole("button", { name: "Sign in", exact: true }).click();
  await expect(dialog.getByText("DevGuard returned an invalid response. Please try again.")).toBeVisible();
  await expect(dialog.getByRole("button", { name: "Sign in", exact: true })).toBeEnabled();
});
