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
export interface Configuration { billing_enabled: boolean; reputation_enabled: boolean }

export class ApiError extends Error {
  constructor(public status: number, message: string) { super(message); }
}

export async function api<T>(path: string, init?: RequestInit): Promise<T> {
  let response: Response;
  try {
    response = await fetch(`/api/v1${path}`, { cache: "no-store", ...init });
  } catch (error) {
    if (init?.signal?.aborted) throw error;
    throw new ApiError(0, "Could not connect to DevGuard. Try again.");
  }
  if (!response.ok) {
    const payload = await response.json().catch(() => null);
    const detail = payload?.detail;
    const message = typeof detail === "string" ? detail : Array.isArray(detail)
      ? detail.map((value) => `${value.loc?.at(-1) ?? "Input"}: ${value.msg}`).join(" · ")
      : `Request unsuccessful (HTTP ${response.status}).`;
    throw new ApiError(response.status, message);
  }
  return (response.status === 204 ? undefined : await response.json()) as T;
}

export function post<T>(path: string, payload: unknown) {
  return api<T>(path, {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(payload),
  });
}
