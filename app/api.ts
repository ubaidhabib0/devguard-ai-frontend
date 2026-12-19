export type Kind = "zip" | "github" | "website" | "phishing";
export type Status = "pending" | "processing" | "completed" | "failed";

export interface User {
  id: string;
  name: string;
  email: string;
  subscription_tier: "free" | "pro";
  scans_used: number;
  scan_limit: number;
  quota_resets_at: string;
  pro_until: string | null;
  billing_customer: boolean;
}
export interface Assessment {
  id: string;
  source_type: Kind;
  project_name: string;
  source_reference: string;
  status: Status;
  progress: number;
  error_message: string | null;
  created_at: string;
  completed_at: string | null;
  results?: Results | null;
}
export interface Finding {
  module: string;
  severity: "high" | "medium" | "low" | "info";
  title: string;
  evidence: string;
  recommendation: string;
  location: string;
}
export interface Results {
  findings: Finding[];
  notes: string[];
  engine?: string;
  origin?: string;
  verdict?: string;
  host?: string;
  reputation?: { status: string; threat_types: string[] };
  score?: number | null;
  score_method?: string;
  severity_counts?: Record<string, number>;
  findings_total?: number;
  files?: number;
  languages?: Record<string, number>;
  frameworks?: string[];
  manifests?: { path: string; tool: string }[];
  tree?: string[];
  dependencies?: { name: string; ecosystem: string; version: string; kind: string; manifest: string; exact: boolean; registry?: { status: string; latest?: string; latest_license?: string | null; comparison?: string } }[];
  dependency_count?: number;
  registry_metadata?: { checked: number; eligible: number; queried_at?: string };
  dependency_intelligence?: { status: string; checked: number; eligible: number; queried_at?: string; advisories: { name: string; version: string; id: string; modified: string | null }[] };
  functionality?: { test_count: number; tests: string[]; build_scripts: Record<string, string[]>; contracts: { path: string; paths: number; valid_structure: boolean }[]; coverage: { path: string; percent: number }[] };
  licenses?: string[];
  skipped_text_files?: number;
  duplicates?: number;
  checks?: string[];
  final_status?: number;
  tls?: { protocol?: string; cipher?: string; expires?: string };
  redirects?: { status: number; url: string }[];
  headers?: Record<string, boolean>;
  cookies?: { name: string; attributes: string[]; missing: string[] }[];
}
export type Overview = Record<Status | "total", number> & { recent: Assessment[] };
export type BillingTerm = "monthly" | "yearly";
export type BillingProvider = "stripe" | "safepay" | "unconfigured";
export interface BillingPlan {
  unit_amount: number;
  currency: string;
  interval: "month" | "year";
  enabled: boolean;
}
export interface BillingCatalog {
  provider: BillingProvider;
  provider_name: string;
  mode: "test" | "live" | "unconfigured";
  plans: Record<BillingTerm, BillingPlan>;
}
export interface Configuration extends BillingCatalog {
  billing_enabled: boolean;
  reputation_enabled: boolean;
  checkout_enabled: boolean;
  portal_enabled: boolean;
  cancel_enabled: boolean;
}
export interface BillingStatus {
  verified: boolean;
  user: User;
  reference: string | null;
  subscription_status: string;
  cancel_at_period_end: boolean;
  cancellation_pending: boolean;
  can_cancel: boolean;
  current_period_end: string | null;
  checkout_status: "open" | "complete" | "expired" | null;
  payment_status: "paid" | "unpaid" | "no_payment_required" | null;
}
export const SESSION_EXPIRED_EVENT = "devguard:session-expired";

type ApiOptions = RequestInit & { timeoutMs?: number };

export class ApiError extends Error {
  constructor(public status: number, message: string) {
    super(message);
    this.name = "ApiError";
  }
}

export async function api<T>(path: string, init?: ApiOptions): Promise<T> {
  const { timeoutMs = 90_000, signal, ...options } = init ?? {};
  const controller = new AbortController();
  let timedOut = false;
  const abort = () => controller.abort();
  if (signal?.aborted) abort();
  else signal?.addEventListener("abort", abort, { once: true });
  const timeout = setTimeout(() => { timedOut = true; controller.abort(); }, timeoutMs);
  try {
    const response = await fetch(`/api/v1${path}`, {
      ...options, cache: "no-store", credentials: "same-origin", signal: controller.signal,
    });
    if (!response.ok) {
      if (response.status === 401 && !path.startsWith("/auth/") && !signal?.aborted && typeof window !== "undefined") {
        window.dispatchEvent(new Event(SESSION_EXPIRED_EVENT));
      }
      const payload = await response.json().catch(() => null);
      const detail = payload?.detail;
      const message = typeof detail === "string" ? detail : Array.isArray(detail)
        ? detail.map((value) => `${value.loc?.at(-1) ?? "Input"}: ${value.msg}`).join(" · ")
        : `Request unsuccessful (HTTP ${response.status}).`;
      throw new ApiError(response.status, message);
    }
    if (response.status === 204) return undefined as T;
    try {
      return await response.json() as T;
    } catch (error) {
      if (controller.signal.aborted) throw error;
      throw new ApiError(502, "DevGuard returned an invalid response. Please try again.");
    }
  } catch (error) {
    if (signal?.aborted) throw error;
    if (timedOut) throw new ApiError(0, "DevGuard took too long to respond. Try again; the service may be starting up.");
    if (error instanceof ApiError) throw error;
    throw new ApiError(0, "Could not connect to DevGuard. Try again.");
  } finally {
    clearTimeout(timeout);
    signal?.removeEventListener("abort", abort);
  }
}

export function post<T>(path: string, payload: unknown) {
  return api<T>(path, {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(payload),
  });
}
