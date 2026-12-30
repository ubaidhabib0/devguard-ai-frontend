import { expect, test, type Page, type Route } from "@playwright/test";
import type { BillingStatus, Configuration, User } from "../app/api";

const free: User = {
  id: "billing-alice", name: "Alice", email: "alice@example.test", subscription_tier: "free",
  scans_used: 1, scan_limit: 10, quota_resets_at: "2027-01-01T00:00:00Z", pro_until: null, billing_customer: false,
};
const pro: User = { ...free, subscription_tier: "pro", scan_limit: 100, pro_until: "2027-01-15T00:00:00Z", billing_customer: true };
const reference = "11111111-1111-4111-8111-111111111111";
const ready: Configuration = {
  billing_enabled: true, reputation_enabled: false, provider: "safepay", provider_name: "Safepay", mode: "test",
  checkout_enabled: true, portal_enabled: false, cancel_enabled: true,
  plans: {
    monthly: { unit_amount: 599, currency: "usd", interval: "month", enabled: true },
    yearly: { unit_amount: 1390, currency: "usd", interval: "year", enabled: true },
  },
};
const noSubscription: BillingStatus = {
  verified: false, user: free, reference: null, subscription_status: "none", cancel_at_period_end: false,
  cancellation_pending: false, can_cancel: false, current_period_end: null, checkout_status: null, payment_status: null,
};
const active: BillingStatus = {
  ...noSubscription, verified: true, user: pro, reference, subscription_status: "active", can_cancel: true,
  current_period_end: pro.pro_until, checkout_status: "complete", payment_status: "paid",
};
const json = (route: Route, value: unknown, status = 200) => route.fulfill({ status, json: value });
type MockState = { user: User | null; requests: { path: string; body: unknown }[] };

async function mockBilling(page: Page, options: {
  user?: User | null;
  configuration?: unknown;
  handle?: (route: Route, url: URL, state: MockState) => Promise<boolean>;
} = {}) {
  const state: MockState = { user: options.user === undefined ? free : options.user, requests: [] };
  await page.route("**/api/v1/**", async (route) => {
    const request = route.request();
    const url = new URL(request.url());
    state.requests.push({ path: url.pathname + url.search, body: request.postData() ? request.postDataJSON() : null });
    if (await options.handle?.(route, url, state)) return;
    if (url.pathname.endsWith("/auth/me")) return json(route, state.user ?? { detail: "Sign in to continue." }, state.user ? 200 : 401);
    if (url.pathname.endsWith("/auth/session/login")) { state.user = free; return json(route, free); }
    if (url.pathname.endsWith("/auth/session/logout")) { state.user = null; return route.fulfill({ status: 204 }); }
    if (url.pathname.endsWith("/billing/plans")) return json(route, {
      provider: ready.provider, provider_name: ready.provider_name, mode: ready.mode, plans: ready.plans,
    });
    if (url.pathname.endsWith("/billing/configuration")) return json(route, options.configuration ?? ready);
    if (url.pathname.endsWith("/billing/sync")) return json(route, state.user?.subscription_tier === "pro" ? active : noSubscription);
    if (url.pathname.endsWith("/billing/checkout")) return json(route, { url: "https://sandbox.api.getsafepay.com/subscriptions/hosted-checkout/test" });
    if (url.pathname.endsWith("/billing/portal")) return json(route, { url: "https://billing.stripe.com/test-portal" });
    if (url.pathname.endsWith("/assessments/overview")) return json(route, { total: 0, completed: 0, pending: 0, processing: 0, failed: 0, recent: [] });
    return json(route, { detail: "Unexpected test API route" }, 404);
  });
  // Every hosted payment destination is an inert local fixture. No provider is contacted.
  await page.route(/^https:\/\/(?:sandbox\.api\.getsafepay\.com|getsafepay\.com|billing\.stripe\.com|checkout\.stripe\.com)\//, (route) => route.fulfill({
    contentType: "text/html", body: "<!doctype html><title>Hosted payment fixture</title><p>Payment navigation fixture</p>",
  }));
  return state;
}

test("unconfigured billing shows public prices but cannot initiate payment", async ({ page }) => {
  const state = await mockBilling(page, { configuration: {
    ...ready, provider: "unconfigured", mode: "unconfigured", billing_enabled: false, checkout_enabled: false, cancel_enabled: false,
    plans: { monthly: { ...ready.plans.monthly, enabled: false }, yearly: { ...ready.plans.yearly, enabled: false } },
  } });
  await page.goto("/#plans");
  await expect(page.locator(".pro-plan .price")).toContainText("$5.99");
  await expect(page.getByRole("button", { name: "Checkout unavailable" })).toBeDisabled();
  await expect(page.getByText("Checkout is currently unavailable. Your existing plan remains available.")).toBeVisible();
  await page.getByRole("button", { name: "Yearly", exact: true }).click();
  await expect(page.locator(".pro-plan .price")).toContainText("$13.90");
  await expect(page.getByRole("button", { name: "Retry availability" })).toBeEnabled();
  await expect(page.locator('input[autocomplete^="cc-"]')).toHaveCount(0);
  expect(state.requests.some((request) => /\/billing\/(?:checkout|sync)/.test(request.path))).toBe(false);
});

test("missing capability fields fail closed instead of treating billing_enabled as checkout permission", async ({ page }) => {
  const state = await mockBilling(page, { configuration: { billing_enabled: true, reputation_enabled: false } });
  await page.goto("/#plans");
  await expect(page.getByRole("button", { name: "Checkout unavailable" })).toBeDisabled();
  await expect(page.getByRole("button", { name: "Retry availability" })).toBeEnabled();
  expect(state.requests.some((request) => request.path.includes("/billing/checkout"))).toBe(false);
});

test("a failed configuration request can be retried without initiating checkout", async ({ page }) => {
  let configurationRequests = 0;
  const state = await mockBilling(page, { handle: async (route, url) => {
    if (!url.pathname.endsWith("/billing/configuration")) return false;
    configurationRequests += 1;
    await json(route, configurationRequests === 1 ? { detail: "Payment availability is temporarily unavailable." } : ready, configurationRequests === 1 ? 503 : 200);
    return true;
  } });
  await page.goto("/#plans");
  await expect(page.getByRole("main").getByRole("alert")).toContainText("Payment availability is temporarily unavailable.");
  await expect(page.getByRole("button", { name: "Checkout unavailable" })).toBeDisabled();
  await page.getByRole("button", { name: "Retry availability" }).click();
  await expect(page.getByRole("button", { name: "Upgrade to Pro" })).toBeEnabled();
  await expect(page.getByText(/Test mode: checkout uses Safepay/)).toBeVisible();
  expect(configurationRequests).toBe(2);
  expect(state.requests.some((request) => request.path.includes("/billing/checkout"))).toBe(false);
});

for (const term of ["monthly", "yearly"] as const) {
  test(`a guest can see ${term} pricing, sign in, and explicitly start the selected checkout`, async ({ page }) => {
    const state = await mockBilling(page, { user: null });
    await page.goto("/#plans");
    await expect(page.locator(".pro-plan .price")).toContainText("$5.99");
    await page.getByRole("button", { name: term === "monthly" ? "Monthly" : "Yearly", exact: true }).click();
    await expect(page.locator(".pro-plan .price")).toContainText(term === "monthly" ? "$5.99" : "$13.90");
    expect(state.requests.some((request) => request.path.endsWith("/billing/configuration"))).toBe(false);
    await page.getByRole("button", { name: "Sign in to upgrade" }).click();
    const dialog = page.getByRole("dialog");
    await dialog.getByLabel("Email address").fill(free.email);
    await dialog.getByLabel("Password").fill("a-long-test-password");
    await dialog.getByRole("button", { name: "Sign in", exact: true }).click();
    await expect(page.getByRole("button", { name: "Upgrade to Pro" })).toBeEnabled();
    await expect(page.getByRole("button", { name: term === "monthly" ? "Monthly" : "Yearly", exact: true })).toHaveAttribute("aria-pressed", "true");
    expect(state.requests.some((request) => request.path.includes("/billing/checkout"))).toBe(false);
    await page.getByRole("button", { name: "Upgrade to Pro" }).click();
    await expect(page).toHaveURL("https://sandbox.api.getsafepay.com/subscriptions/hosted-checkout/test");
    expect(state.requests.filter((request) => request.path.includes("/billing/checkout"))).toEqual([
      { path: `/api/v1/billing/checkout?term=${term}`, body: {} },
    ]);
  });
}

test("an existing customer can open the billing portal while new checkout is unavailable", async ({ page }) => {
  const state = await mockBilling(page, { user: pro, configuration: {
    ...ready, provider: "stripe", provider_name: "Stripe", checkout_enabled: false, portal_enabled: true, cancel_enabled: false,
  } });
  await page.goto("/#plans");
  await expect(page.getByRole("button", { name: "Manage billing", exact: true })).toBeEnabled();
  await page.getByRole("button", { name: "Manage billing", exact: true }).click();
  await expect(page).toHaveURL("https://billing.stripe.com/test-portal");
  expect(state.requests.filter((request) => request.path.includes("/billing/portal"))).toHaveLength(1);
  expect(state.requests.some((request) => request.path.includes("/billing/checkout"))).toBe(false);
});

test("a success query without one payment reference never claims a payment", async ({ page }) => {
  const state = await mockBilling(page);
  await page.goto("/?billing=success");
  await expect(page.getByRole("heading", { name: "Plans & billing" })).toBeVisible();
  await expect(page.getByRole("main").getByRole("alert")).toContainText("does not contain one valid payment reference");
  await expect(page.getByRole("region", { name: "Your current plan" })).toContainText("Free plan");
  expect(state.requests.some((request) => request.path.includes("/billing/sync"))).toBe(false);
  await expect(page.getByText("Your Pro subscription is verified.", { exact: false })).toHaveCount(0);
});

test("return polling keeps Free access until a signed paid subscription is confirmed", async ({ page }) => {
  let syncs = 0;
  const state = await mockBilling(page, { handle: async (route, url) => {
    if (!url.pathname.endsWith("/billing/sync")) return false;
    syncs += 1;
    await json(route, syncs === 1 ? { ...noSubscription, reference, checkout_status: "open", payment_status: "unpaid" } : active);
    return true;
  } });
  await page.goto(`/?billing=success&reference=${reference}`);
  await expect(page.getByRole("region", { name: "Billing verification" })).toContainText("Payment confirmation is pending.");
  await expect(page.getByRole("region", { name: "Your current plan" })).toContainText("Free plan");
  await expect(page.getByRole("region", { name: "Your current plan" })).toContainText("Pro plan", { timeout: 10_000 });
  await expect(page.getByRole("region", { name: "Billing verification" })).toContainText("Your Pro subscription is verified.");
  await expect(page).toHaveURL(/\/#plans$/);
  expect(state.requests.filter((request) => request.path.endsWith("/billing/sync")).map((request) => request.body)).toEqual([{ reference }, { reference }]);
});

test("a signed unpaid event is still pending and does not grant Pro", async ({ page }) => {
  await mockBilling(page, { handle: async (route, url) => {
    if (!url.pathname.endsWith("/billing/sync")) return false;
    await json(route, { ...noSubscription, verified: true, reference, checkout_status: "complete", payment_status: "unpaid", subscription_status: "active" });
    return true;
  } });
  await page.goto(`/?billing=success&reference=${reference}#plans`);
  await expect(page.getByRole("region", { name: "Billing verification" })).toContainText("Payment confirmation is pending.");
  await expect(page.getByRole("region", { name: "Your current plan" })).toContainText("Free plan");
  await expect(page.getByText("Your Pro subscription is verified.", { exact: false })).toHaveCount(0);
});

test("a failed payment is terminal while a bound subscription can still be canceled", async ({ page }) => {
  await mockBilling(page, { handle: async (route, url) => {
    if (!url.pathname.endsWith("/billing/sync")) return false;
    await json(route, { ...noSubscription, verified: true, reference, subscription_status: "payment_failed", payment_status: "unpaid", can_cancel: true });
    return true;
  } });
  await page.goto(`/?billing=success&reference=${reference}#plans`);
  await expect(page.getByRole("region", { name: "Billing verification" })).toContainText("Your subscription payment needs attention.");
  await expect(page.getByRole("button", { name: "Refresh billing status" })).toBeEnabled();
  await expect(page.getByRole("button", { name: "Cancel subscription", exact: true })).toBeEnabled();
  await expect(page.getByRole("region", { name: "Your current plan" })).toContainText("Free plan");
  await expect(page).toHaveURL(/\/#plans$/);
});

test("a closed checkout and a rejected reference cannot upgrade the current account", async ({ page }) => {
  const state = await mockBilling(page);
  await page.goto(`/?billing=cancelled&reference=${reference}#plans`);
  await expect(page.getByRole("region", { name: "Billing verification" })).toContainText("No active paid subscription has been confirmed");
  await expect(page.getByRole("region", { name: "Your current plan" })).toContainText("Free plan");
  await page.route("**/api/v1/billing/sync", (route) => json(route, { detail: "That checkout does not belong to this account." }, 404));
  await page.goto(`/?billing=success&reference=${reference}#plans`);
  await expect(page.getByRole("region", { name: "Billing verification" })).toContainText("That checkout does not belong to this account.");
  await expect(page.getByRole("region", { name: "Your current plan" })).toContainText("Free plan");
  expect(state.requests.some((request) => request.path.includes("/billing/checkout"))).toBe(false);
});

test("cancellation requires consent, waits for confirmation, and preserves paid access", async ({ page }) => {
  let requested = false;
  let pendingChecks = 0;
  const state = await mockBilling(page, { user: pro, handle: async (route, url) => {
    if (url.pathname.endsWith("/billing/cancel")) {
      requested = true;
      await json(route, { ...active, cancellation_pending: true, can_cancel: false });
      return true;
    }
    if (!url.pathname.endsWith("/billing/sync")) return false;
    if (!requested) await json(route, active);
    else {
      pendingChecks += 1;
      await json(route, pendingChecks === 1
        ? { ...active, cancellation_pending: true, can_cancel: false }
        : { ...active, subscription_status: "cancelled", can_cancel: false });
    }
    return true;
  } });
  await page.goto("/#plans");
  await page.getByRole("button", { name: "Cancel subscription", exact: true }).click();
  const dialog = page.getByRole("dialog", { name: "Cancel future renewals?" });
  await expect(dialog).toContainText("Your paid access remains available through");
  await expect(dialog).toContainText("Cancellation does not issue an automatic refund.");
  expect(requested).toBe(false);
  await dialog.getByRole("button", { name: "Keep subscription" }).click();
  expect(requested).toBe(false);
  await page.getByRole("button", { name: "Cancel subscription", exact: true }).click();
  await dialog.getByRole("button", { name: "Confirm cancellation" }).click();
  await expect(page.getByRole("region", { name: "Billing verification" })).toContainText("Cancellation requested.");
  await expect(page.getByRole("region", { name: "Your current plan" })).toContainText("Pro plan");
  await expect(page.getByRole("region", { name: "Billing verification" })).toContainText("The provider has confirmed that this subscription will not renew.", { timeout: 10_000 });
  await expect(page.getByRole("region", { name: "Your current plan" })).toContainText("Pro plan");
  await expect(page.getByRole("button", { name: "Cancel subscription", exact: true })).toHaveCount(0);
  expect(state.requests.filter((request) => request.path.endsWith("/billing/cancel")).map((request) => request.body)).toEqual([{ reference }]);
});

test("a pending checkout reference alone does not permit cancellation", async ({ page }) => {
  await mockBilling(page, { handle: async (route, url) => {
    if (!url.pathname.endsWith("/billing/sync")) return false;
    await json(route, { ...noSubscription, reference, can_cancel: false, subscription_status: "active" });
    return true;
  } });
  await page.goto("/#plans");
  await expect(page.getByRole("region", { name: "Billing verification" })).toContainText("Payment confirmation is pending.");
  await expect(page.getByRole("button", { name: "Cancel subscription", exact: true })).toHaveCount(0);
});

test("Safepay test checkout rejects a different environment's host", async ({ page }) => {
  await mockBilling(page, { handle: async (route, url) => {
    if (!url.pathname.endsWith("/billing/checkout")) return false;
    await json(route, { url: "https://getsafepay.com/subscriptions/hosted-checkout/wrong-environment" });
    return true;
  } });
  await page.goto("/#plans");
  await page.getByRole("button", { name: "Upgrade to Pro" }).click();
  await expect(page.getByRole("main").getByRole("alert")).toContainText("The payment service returned an unexpected billing address.");
  await expect(page).toHaveURL(/\/#plans$/);
  await expect(page.getByRole("button", { name: "Upgrade to Pro" })).toBeEnabled();
});


test("disabled public plans never invite a guest into checkout", async ({ page }) => {
  const state = await mockBilling(page, { user: null, handle: async (route, url) => {
    if (!url.pathname.endsWith("/billing/plans")) return false;
    await json(route, {
      provider: "unconfigured", mode: "unconfigured", provider_name: "Payments",
      plans: { monthly: { ...ready.plans.monthly, enabled: false }, yearly: { ...ready.plans.yearly, enabled: false } },
    });
    return true;
  } });
  await page.goto("/#plans");
  await expect(page.getByRole("button", { name: "Checkout unavailable" })).toBeDisabled();
  await expect(page.getByRole("button", { name: "Sign in to upgrade" })).toHaveCount(0);
  await expect(page.locator(".pro-plan .price")).toContainText("$5.99");
  await expect(page.locator(".plans-grid").getByRole("button", { name: "Create a free account" })).toBeEnabled();
  expect(state.requests.some(r => r.path.includes("/billing/checkout"))).toBe(false);
});

for (const [name, overrides] of Object.entries({
  "string capability": { checkout_enabled: "false" },
  "disabled billing": { billing_enabled: false },
  "invalid price": { plans: { ...ready.plans, monthly: { ...ready.plans.monthly, unit_amount: 1 } } },
  "string plan flag": { plans: { ...ready.plans, monthly: { ...ready.plans.monthly, enabled: "false" } } },
  "wrong currency": { plans: { ...ready.plans, monthly: { ...ready.plans.monthly, currency: "invalid" } } },
})) {
  test(`checkout stays locked on ${name}`, async ({ page }) => {
    const state = await mockBilling(page, { configuration: { ...ready, ...overrides } });
    await page.goto("/#plans");
    await expect(page.getByRole("button", { name: "Checkout unavailable" })).toBeDisabled();
    expect(state.requests.some(r => r.path.includes("/billing/checkout"))).toBe(false);
  });
}

test("a mismatched sync response cannot show another account's entitlement or cancellation", async ({ page }) => {
  await mockBilling(page, { handle: async (route, url) => {
    if (!url.pathname.endsWith("/billing/sync")) return false;
    await json(route, { ...active, user: { ...pro, id: "other-account" } });
    return true;
  } });
  await page.goto("/#plans");
  await expect(page.getByText("The billing status could not be verified. Please try again.")).toBeVisible();
  await expect(page.getByRole("heading", { name: "Free plan", exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Cancel subscription" })).toHaveCount(0);
});
