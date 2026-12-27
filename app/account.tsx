"use client";

import { passwordHint, passwordRules } from "./password-policy";

import { useEffect, useRef, useState, type FormEvent } from "react";
import { ShieldCheck, LockKeyhole, LoaderCircle } from "lucide-react";
import { api, ApiError, post, type User } from "./api";

interface Identity {
  email_verified: boolean;
  email_verification_available: boolean;
  mfa_enabled: boolean;
  mfa_enrollment_available: boolean;
  backup_codes_remaining: number;
}
type Closure = { status: "none" | "pending" | "in_review" | "withdrawn" | "resolved" };

function safeError(error: unknown) {
  if (error instanceof ApiError) {
    if (error.status === 401) return "Sign in again or enter a valid unused code.";
    if (error.status === 403) return "The password is incorrect or this action is not permitted.";
    if (error.status === 400 || error.status === 422) return "Check the submitted details and try again.";
    if (error.status === 409) return "The request conflicts with your account state. Refresh and try again.";
    if (error.status === 429) return "Too many attempts. Wait and try again.";
  }
  return "This security operation is unavailable. Please try again later.";
}

function values(event: FormEvent<HTMLFormElement>) {
  event.preventDefault();
  return Object.fromEntries(new FormData(event.currentTarget));
}

export function BackupCodesDialog({ codes, done }: { codes: string[]; done: () => void }) {
  const dialog = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const node = dialog.current;
    node?.showModal();
    return () => node?.close();
  }, []);
  return <dialog ref={dialog} aria-labelledby="backup-title" onCancel={event => event.preventDefault()}>
    <h2 id="backup-title">Save your backup codes</h2>
    <p>Authenticator enabled. Each code works once. Save them privately before continuing; they will not be shown again.</p>
    <pre className="identity-codes">{codes.join("\n")}</pre>
    <button className="button primary" onClick={done}>Done — sign in again</button>
  </dialog>;
}

export function AccountSettings({ user, onSignOut, onBackupCodes, onProfile }: {
  user: User; onSignOut: () => void; onBackupCodes: (codes: string[]) => void; onProfile: () => void;
}) {
  const [identity, setIdentity] = useState<Identity | null>(null);
  const [closure, setClosure] = useState<Closure | null>(null);
  const [attempt, setAttempt] = useState(0);
  const [requested, setRequested] = useState(false);
  const [secret, setSecret] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const formRef = useRef<HTMLFormElement>(null);
  useEffect(() => {
    const controller = new AbortController();
    api<Identity>("/auth/identity", { signal: controller.signal })
      .then(value => { if (!controller.signal.aborted) setIdentity(value); })
      .catch(() => { if (!controller.signal.aborted) setIdentity(null); });
    api<Closure>("/auth/closure-request", { signal: controller.signal })
      .then(value => { if (!controller.signal.aborted) setClosure(value); })
      .catch(() => { if (!controller.signal.aborted) setClosure(null); });
    return () => controller.abort();
  }, [user.id, attempt]);

  async function run(task: () => Promise<void>) {
    if (busy) return;
    setBusy(true); setError(""); setNotice("");
    try { await task(); }
    catch (failure) { setError(safeError(failure)); }
    finally { setBusy(false); }
  }

  return <>
    <div className="view-heading"><span className="tool-icon green"><ShieldCheck size={23}/></span><div><h1>Account security</h1><p>Manage authentication, account recovery and data requests.</p></div></div>
    <div className="identity-grid">
      <section className="panel scan-panel">
        <h2>Email verification</h2><p>{user.email}</p>
        <p role="status">{identity?.email_verified ? "Email verified" : identity ? "Email not verified" : "Verification status unavailable"}</p>
        {identity && !identity.email_verified && identity.email_verification_available && <>
          <button className="button secondary" disabled={busy} onClick={() => void run(async () => {
            await post("/auth/email/start", {}); setRequested(true); setNotice("If eligible, check your email for the verification code.");
          })}>Send verification code</button>
          {requested && <form className="form-stack" onSubmit={event => {
            const data = values(event);
            void run(async () => { await post("/auth/email/finish", data); setRequested(false); setAttempt(value => value+1); onProfile(); setNotice("Email verified."); });
          }}>
            <label>Email verification code<input name="code" type="password" autoComplete="one-time-code" minLength={43} maxLength={43} required /></label>
            <button className="button primary" disabled={busy}>Verify email</button>
          </form>}
        </>}
        {identity && !identity.email_verified && !identity.email_verification_available && <p>Email delivery is not configured.</p>}
      </section>
      <section className="panel scan-panel">
        <h2>Two-factor authentication</h2>
        <p>{identity?.mfa_enabled ? "Authenticator enabled" : identity ? "Authenticator not enabled" : "Authenticator status unavailable"}</p>
        {identity?.mfa_enabled && <p>Unused backup codes: {identity.backup_codes_remaining}</p>}
        {identity && (identity.mfa_enabled || identity.mfa_enrollment_available) && <form ref={formRef} className="form-stack" onSubmit={event => {
          const data = values(event);
          void run(async () => {
            if (identity.mfa_enabled) {
              await post<void>("/auth/mfa/disable", data); onSignOut();
            } else if (!secret) {
              const result = await post<{secret: string}>("/auth/mfa/start", data); setSecret(result.secret);
            } else {
              const result = await post<{backup_codes: string[]}>("/auth/mfa/confirm", data);
              if (!Array.isArray(result.backup_codes) || result.backup_codes.length !== 8) { onSignOut(); return; }
              onBackupCodes(result.backup_codes);
            }
          });
        }}>
          <label>Current password<input name="current_password" type="password" autoComplete="current-password" maxLength={128} required /></label>
          {secret && <><p>Enter this setup key in a trusted time-based authenticator app. Setup expires in 10 minutes.</p><pre className="identity-codes">{secret}</pre></>}
          {(identity.mfa_enabled || secret) && <label>{identity.mfa_enabled ? "Authenticator or backup code" : "Six-digit authenticator code"}<input name="code" type="password" autoComplete="one-time-code" maxLength={64} required /></label>}
          <button className="button primary" disabled={busy}>{identity.mfa_enabled ? "Disable authenticator" : secret ? "Enable authenticator" : "Set up authenticator"}</button>
          {secret && <button type="button" className="button quiet" disabled={busy} onClick={() => {setSecret(null);formRef.current?.reset();}}>Cancel setup</button>}
        </form>}
      </section>
      <section className="panel scan-panel">
        <h2>Change password</h2>
        <p>Changing your password revokes all existing sessions.</p>
        <form className="form-stack" onSubmit={event => {
          const data = values(event);
          if (data.new_password !== data.confirmation) { setError("Passwords must match."); return; }
          void run(async () => { await post<void>("/auth/password", { current_password: data.current_password, new_password: data.new_password }); onSignOut(); });
        }}>
          <label>Current password<input name="current_password" type="password" autoComplete="current-password" maxLength={128} required /></label>
          <small>{passwordHint}</small>
      <label>New password<input name="new_password" type="password" autoComplete="new-password" {...passwordRules} maxLength={128} required /></label>
          <label>Confirm new password<input name="confirmation" type="password" autoComplete="new-password" {...passwordRules} maxLength={128} required /></label>
          <button className="button primary" disabled={busy}>Change password</button>
        </form>
      </section>
      <section className="panel scan-panel">
        <h2><LockKeyhole size={18}/> Account closure</h2>
        <p>Eligible unbilled accounts can be deleted. A reviewed closure request does not cancel subscriptions or erase payment records.</p>
        {closure && <>
          <p>Request status: {closure.status.replaceAll("_"," ")}</p>
          {closure.status !== "in_review" && <form className="form-stack" onSubmit={event => {
            const data = values(event);
            void run(async () => {const result=await post<Closure>("/auth/closure-request",data);setClosure(result);setNotice("Closure request updated.");});
          }}>
            <label>Current password<input name="current_password" type="password" autoComplete="current-password" maxLength={128} required /></label>
            <label>Type {closure.status === "pending" ? "WITHDRAW" : "REQUEST"}<input name="confirmation" autoComplete="off" pattern={closure.status === "pending" ? "WITHDRAW" : "REQUEST"} required /></label>
            <button className="button secondary" disabled={busy}>{closure.status === "pending" ? "Withdraw closure request" : "Request reviewed closure"}</button>
          </form>}
        </>}
        <form className="form-stack" onSubmit={event => {
          const data=values(event);
          void run(async () => { await post<void>("/auth/delete-account", data); onSignOut(); });
        }}>
          <label>Current password for deletion<input name="current_password" type="password" autoComplete="current-password" maxLength={128} required /></label>
          <label>Type DELETE to confirm<input name="confirmation" autoComplete="off" pattern="DELETE" required /></label>
          <button className="button secondary" disabled={busy}>Delete eligible account</button>
        </form>
      </section>
    </div>
    <div className="identity-feedback" aria-live="polite">
      {busy && <p><LoaderCircle className="spin" size={16}/> Working…</p>}
      {error && <p role="alert" className="notice">{error}</p>}
      {notice && <p className="notice">{notice}</p>}
      <button className="button quiet" disabled={busy} onClick={() => setAttempt(value => value+1)}>Refresh security settings</button>
    </div>
  </>;
}
