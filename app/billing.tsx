"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { ArrowRight, CircleCheck, CreditCard, LoaderCircle, LockKeyhole, RefreshCw, ShieldAlert, X } from "lucide-react";
import { api, type BillingCatalog, type BillingProvider, type BillingStatus, type BillingTerm, type Configuration, type User } from "./api";

export type BillingReturn = { kind: "success" | "cancelled" | "portal"; reference?: string; sessionId?: string };
type SyncRequest = { source: BillingReturn["kind"] | "refresh"; reference?: string; sessionId?: string };

function terminalIssue(status: BillingStatus) {
  return status.checkout_status === "expired" || ["canceled", "cancelled", "ended", "incomplete_expired", "past_due", "unpaid", "paused", "failed", "payment_failed"].includes(status.subscription_status);
}

function checkoutConfirmed(status: BillingStatus) {
  return status.verified && status.checkout_status === "complete" && status.user.subscription_tier === "pro"
    && ["paid", "no_payment_required"].includes(status.payment_status ?? "");
}

function confirmationPending(status: BillingStatus, source: SyncRequest["source"]) {
  return status.cancellation_pending || (source === "success" && !terminalIssue(status)
    && !checkoutConfirmed(status));
}

function statusMessage(status: BillingStatus, source: SyncRequest["source"]) {
  if (status.cancellation_pending) return "Cancellation requested. We are waiting for the payment provider to confirm it.";
  if (!status.verified && (source === "success" || status.reference)) return "Payment confirmation is pending. Pro access is added only after a payment and subscription are verified.";
  if (["canceled", "cancelled", "ended"].includes(status.subscription_status)) return "The provider has confirmed that this subscription will not renew. Your current access is shown below.";
  if (status.cancel_at_period_end) return "Cancellation is scheduled for the end of your confirmed billing period.";
  if (status.checkout_status === "expired" || status.subscription_status === "incomplete_expired") return "This checkout has expired. You can choose a plan to start a new checkout.";
  if (["past_due", "unpaid", "failed", "paused", "payment_failed"].includes(status.subscription_status)) return "Your subscription payment needs attention. Review your billing details or contact the payment provider before trying again.";
  if (status.verified && status.user.subscription_tier === "pro" && (source !== "success" || checkoutConfirmed(status))) return "Your Pro subscription is verified. Your current access is shown below.";
  if (source === "success" || (status.reference && !status.verified)) return "Payment confirmation is pending. Pro access is added only after a payment and subscription are verified.";
  if (status.subscription_status === "none") return "No active paid subscription has been confirmed for this account.";
  return "Your billing status has been refreshed.";
}

function checkoutAddress(value: string, provider: BillingProvider, mode: Configuration["mode"], portal: boolean) {
  let url: URL;
  try { url = new URL(value); }
  catch { throw new Error("The payment service returned an invalid checkout address. Please try again."); }
  const hosts = provider === "stripe"
    ? [portal ? "billing.stripe.com" : "checkout.stripe.com"]
    : provider === "safepay" && !portal
      ? mode === "live" ? ["getsafepay.com"] : mode === "test" ? ["sandbox.api.getsafepay.com"] : []
      : [];
  if (url.protocol !== "https:" || !hosts.includes(url.hostname) || url.username || url.password || url.port) {
    throw new Error("The payment service returned an unexpected billing address. Please try again.");
  }
  return url.href;
}

function price(amount: number, currency: string) {
  return new Intl.NumberFormat(undefined, { style: "currency", currency }).format(amount / 100);
}

type Props = {
  user: User | null;
  configuration: Configuration | null;
  publicPlans: BillingCatalog | null;
  configError: string;
  retryConfiguration: () => void;
  term: BillingTerm;
  changeTerm: (term: BillingTerm) => void;
  signIn: () => void;
  signUp: () => void;
  returnInfo: BillingReturn | null;
  clearReturn: () => void;
  updateUser: (user: User) => void;
};

export function Plans({ user, configuration, publicPlans, configError, retryConfiguration, term, changeTerm, signIn, signUp, returnInfo, clearReturn, updateUser }: Props) {
  const [busy, setBusy] = useState<"checkout" | "portal" | "cancel" | null>(null);
  const [error, setError] = useState("");
  const [checking, setChecking] = useState(false);
  const [syncError, setSyncError] = useState("");
  const [latest, setLatest] = useState<{ result: BillingStatus; source: SyncRequest["source"] } | null>(null);
  const [cancelOpen, setCancelOpen] = useState(false);
  const inFlight = useRef(false);
  const operationController = useRef<AbortController | null>(null);
  const syncController = useRef<AbortController | null>(null);
  const poll = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const automaticRequest = useRef("");
  const catalog = user ? configuration : publicPlans;
  const loading = !catalog && !configError;
  const offered = catalog?.plans?.[term];
  // A mixed or malformed catalog must never present a different price at checkout.
  const plan = offered?.currency === "usd" && offered.interval === (term === "monthly" ? "month" : "year")
    && offered.unit_amount === (term === "monthly" ? 599 : 1390) ? offered : undefined;
  const provider = catalog?.provider ?? "unconfigured";
  const mode = catalog?.mode ?? "unconfigured";
  const providerName = catalog?.provider_name || "the payment provider";
  const hasPro = user?.subscription_tier === "pro";
  const knownProvider = (provider === "stripe" || provider === "safepay") && (mode === "live" || mode === "test");
  const checkoutReady = knownProvider && plan?.enabled === true
    && (!user || (configuration?.billing_enabled === true && configuration.checkout_enabled === true));
  const portalReady = knownProvider && provider === "stripe" && configuration?.portal_enabled === true && user?.billing_customer === true;
  const returnKey = returnInfo ? `${returnInfo.kind}:${returnInfo.reference ?? ""}:${returnInfo.sessionId ?? ""}` : "initial";
  const invalidReturn = !!returnInfo && ((returnInfo.kind === "success" && !returnInfo.reference && !returnInfo.sessionId) || !!(returnInfo.reference && returnInfo.sessionId));
  const canCancel = knownProvider && provider === "safepay" && configuration?.cancel_enabled === true
    && !!latest?.result.reference && latest.result.can_cancel === true
    && latest.result.cancellation_pending === false && latest.result.cancel_at_period_end === false;

  const synchronize = useCallback((request: SyncRequest) => {
    syncController.current?.abort();
    clearTimeout(poll.current);
    const controller = new AbortController();
    syncController.current = controller;
    setChecking(true);
    setSyncError("");
    async function refresh(attempt: number) {
      try {
        const payload = request.reference ? { reference: request.reference } : request.sessionId ? { session_id: request.sessionId } : {};
        const result = await api<BillingStatus>("/billing/sync", {
          method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(payload), signal: controller.signal,
        });
        if (controller.signal.aborted) return;
        if (!result.user || result.user.id !== user?.id || typeof result.verified !== "boolean") throw new Error("The billing status could not be verified. Please try again.");
        setLatest({ result, source: request.source });
        updateUser(result.user);
        const pending = confirmationPending(result, request.source);
        if (pending && attempt < 5) {
          poll.current = setTimeout(() => { void refresh(attempt + 1); }, 3000);
          return;
        }
        setChecking(false);
        if (!pending) {
          automaticRequest.current = `${provider}:${mode}:initial`;
          clearReturn();
        }
      } catch (failure) {
        if (controller.signal.aborted) return;
        setChecking(false);
        setSyncError(failure instanceof Error ? failure.message : "Billing status is temporarily unavailable. Please try again.");
      }
    }
    void refresh(0);
  }, [clearReturn, mode, provider, updateUser, user?.id]);

  useEffect(() => {
    if (!user?.id || !configuration || !knownProvider || invalidReturn) return;
    const key = `${provider}:${mode}:${returnKey}`;
    if (automaticRequest.current === key) return;
    const timer = setTimeout(() => {
      automaticRequest.current = key;
      synchronize({ source: returnInfo?.kind ?? "refresh", reference: returnInfo?.reference, sessionId: returnInfo?.sessionId });
    }, 0);
    return () => clearTimeout(timer);
  }, [configuration, invalidReturn, knownProvider, mode, provider, returnInfo, returnKey, synchronize, user?.id]);

  useEffect(() => () => {
    operationController.current?.abort();
    syncController.current?.abort();
    clearTimeout(poll.current);
  }, [user?.id, provider, mode]);

  function refreshStatus() {
    synchronize({
      source: invalidReturn ? "refresh" : returnInfo?.kind ?? "refresh",
      reference: invalidReturn ? undefined : returnInfo?.reference,
      sessionId: invalidReturn ? undefined : returnInfo?.sessionId,
    });
  }

  async function purchase(portal = false) {
    if (!user) { if (checkoutReady) signIn(); return; }
    if (inFlight.current || checking || (portal ? !portalReady : !checkoutReady || hasPro)) return;
    inFlight.current = true;
    const controller = new AbortController();
    operationController.current = controller;
    setBusy(portal ? "portal" : "checkout");
    setError("");
    try {
      const result = await api<{ url: string }>(portal ? "/billing/portal" : `/billing/checkout?term=${term}`, {
        method: "POST", headers: { "Content-Type": "application/json" }, body: "{}", signal: controller.signal,
      });
      if (controller.signal.aborted) return;
      const destination = checkoutAddress(result.url, provider, mode, portal);
      clearReturn();
      window.location.assign(destination);
    } catch (failure) {
      if (controller.signal.aborted) return;
      setError(failure instanceof Error ? failure.message : "Billing is temporarily unavailable. Please try again.");
      inFlight.current = false;
      setBusy(null);
    }
  }

  async function cancelSubscription() {
    if (inFlight.current || !canCancel || !latest?.result.reference) return;
    inFlight.current = true;
    const controller = new AbortController();
    operationController.current = controller;
    setBusy("cancel");
    setError("");
    try {
      const result = await api<BillingStatus>("/billing/cancel", {
        method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ reference: latest.result.reference }), signal: controller.signal,
      });
      if (controller.signal.aborted) return;
      if (!result.user || result.user.id !== user?.id || typeof result.verified !== "boolean") throw new Error("The cancellation status could not be verified. Refresh your billing status before trying again.");
      setLatest({ result, source: "refresh" });
      updateUser(result.user);
      setCancelOpen(false);
      inFlight.current = false;
      setBusy(null);
      synchronize({ source: "refresh", reference: result.reference ?? undefined });
    } catch (failure) {
      if (controller.signal.aborted) return;
      setError(failure instanceof Error ? failure.message : "Cancellation could not be requested. Please try again.");
      inFlight.current = false;
      setBusy(null);
      setCancelOpen(false);
    }
  }

  return <>
    <div className="view-heading"><div><h1>Plans &amp; billing</h1><p>Choose a plan, review your access, and manage billing.</p></div></div>
    {returnInfo && !user && <div className="notice">Sign in to check your billing status. Returning from checkout does not by itself confirm a payment.</div>}
    {returnInfo?.kind === "cancelled" && !latest && <div className="notice">Checkout was closed. Your current plan is shown below; any payment still needs provider confirmation.</div>}
    {invalidReturn && <div className="notice error" role="alert">This checkout return does not contain one valid payment reference. Refresh your billing status to check your account.</div>}
    {user && (checking || latest || syncError) && <section className="panel billing-confirmation" aria-label="Billing verification" aria-live="polite">
      <h2>{checking ? "Checking billing status" : "Billing status"}</h2>
      {checking && <LoaderCircle className="spin" size={18}/>}
      <p>{latest ? statusMessage(latest.result, latest.source) : "Checking the payment provider's confirmed records. Your plan will update only after verification."}</p>
      {syncError && <p className="billing-status-error" role="alert">{syncError}</p>}
    </section>}
    {user && <section className="panel billing-account" aria-label="Your current plan">
      <span className="tool-icon green"><CreditCard size={22}/></span>
      <div><h2>{hasPro ? "Pro plan" : "Free plan"}</h2><p>{user.scans_used} of {user.scan_limit} assessments used in your current allowance.</p>
        {hasPro && user.pro_until && <p>Access confirmed through {new Date(user.pro_until).toLocaleDateString()}.</p>}
      </div>
      <button className="text-button billing-refresh" type="button" disabled={checking || !!busy || loading || !knownProvider} onClick={refreshStatus}><RefreshCw size={15}/>{checking ? "Checking…" : "Refresh billing status"}</button>
    </section>}
    <div className="tabs billing-tabs" role="group" aria-label="Billing frequency">
      <button type="button" aria-pressed={term === "monthly"} className={term === "monthly" ? "selected" : ""} disabled={!!busy} onClick={() => changeTerm("monthly")}>Monthly</button>
      <button type="button" aria-pressed={term === "yearly"} className={term === "yearly" ? "selected" : ""} disabled={!!busy} onClick={() => changeTerm("yearly")}>Yearly</button>
    </div>
    {loading && <div className="notice" role="status"><LoaderCircle className="spin" size={18}/> Checking pricing and payment availability…</div>}
    {(error || configError) && <div className="notice error" role="alert"><ShieldAlert size={18}/><span>{error || configError}</span></div>}
    {!loading && (configError || !checkoutReady) && <div className="notice billing-availability">
      <span>{configError ? "Payment availability could not be checked." : "Checkout is currently unavailable. Your existing plan remains available."}</span>
      <button className="text-button" type="button" disabled={!!busy || checking} onClick={() => { setError(""); retryConfiguration(); }}><RefreshCw size={15}/> Retry availability</button>
    </div>}
    {mode === "test" && <div className="notice">Test mode: checkout uses {providerName}&apos;s test environment. Use test payment details only; no real payment is processed.</div>}
    <div className="plans-grid">
      <section className="panel plan"><h2>Free</h2><div className="price">$0</div><ul>
        <li><CircleCheck/> 10 assessments per 30 days</li><li><CircleCheck/> ZIP, GitHub, and website checks</li><li><CircleCheck/> Phishing URL analysis</li><li><CircleCheck/> Assessment history and PDF reports</li>
      </ul>{user ? <p>{hasPro ? "Included with Pro" : "Current plan"}</p> : <button className="button secondary" onClick={signUp}>Create a free account</button>}</section>
      <section className="panel plan pro-plan"><h2>Pro</h2>
        {plan ? <div className="price">{price(plan.unit_amount, plan.currency)}<span> / {plan.interval}</span></div> : <p>Pricing is not available yet. Retry availability to check again.</p>}
        <ul><li><CircleCheck/> 100 assessments per 30 days</li><li><CircleCheck/> All Free plan features</li><li><CircleCheck/> Website cookie attribute checks</li><li><CircleCheck/> Monthly or yearly access</li></ul>
        {hasPro ? <>
          <p>Your current plan</p>
          {portalReady && <button className="button primary" type="button" disabled={!!busy || checking || !portalReady} onClick={() => void purchase(true)}>{busy === "portal" ? "Opening billing…" : "Manage billing"}<ArrowRight size={17}/></button>}
        </> : <button className="button primary" type="button" disabled={!!busy || checking || !checkoutReady} onClick={() => void purchase()}>
          {busy === "checkout" ? "Opening secure checkout…" : checkoutReady ? (user ? "Upgrade to Pro" : "Sign in to upgrade") : loading ? "Checking availability…" : "Checkout unavailable"}<ArrowRight size={17}/>
        </button>}
        {!hasPro && portalReady && <button type="button" className="text-button" disabled={!!busy || checking || !portalReady} onClick={() => void purchase(true)}>Manage existing billing</button>}
        {canCancel && <button type="button" className="button secondary" disabled={!!busy || checking} onClick={() => setCancelOpen(true)}>Cancel subscription</button>}
        {user?.billing_customer && !loading && !portalReady && !configuration?.cancel_enabled && <p>Billing management is currently unavailable. Refresh availability to try again.</p>}
        {checkoutReady && <p className="billing-security"><LockKeyhole size={16}/> Continue to {providerName} to enter your payment details securely.</p>}
      </section>
    </div>
    {cancelOpen && <CancelDialog busy={busy === "cancel"} providerName={providerName} paidUntil={user?.pro_until ?? null} close={() => setCancelOpen(false)} confirm={() => void cancelSubscription()}/>}
  </>;
}

function CancelDialog({ busy, providerName, paidUntil, close, confirm }: { busy: boolean; providerName: string; paidUntil: string | null; close: () => void; confirm: () => void }) {
  const dialog = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const element = dialog.current;
    element?.showModal();
    return () => element?.close();
  }, []);
  return <dialog ref={dialog} aria-labelledby="cancel-title" onCancel={(event) => { event.preventDefault(); if (!busy) close(); }}>
    <div className="dialog-heading"><CreditCard size={23}/><button type="button" className="icon-button" aria-label="Close cancellation" disabled={busy} onClick={close}><X size={20}/></button></div>
    <h2 id="cancel-title">Cancel future renewals?</h2>
    <p>This sends a cancellation request to {providerName}. Future renewals stop after the provider confirms it. {paidUntil ? `Your paid access remains available through ${new Date(paidUntil).toLocaleDateString()}.` : "Any already verified paid access remains available through its confirmed end date."} Cancellation does not issue an automatic refund.</p>
    <div className="billing-dialog-actions"><button className="button secondary" type="button" disabled={busy} onClick={close}>Keep subscription</button><button className="button primary" type="button" disabled={busy} onClick={confirm}>{busy ? "Requesting…" : "Confirm cancellation"}</button></div>
  </dialog>;
}
