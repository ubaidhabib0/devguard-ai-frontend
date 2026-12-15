"use client";

import { useCallback, useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import {
  Activity, ArrowDownToLine, ArrowLeft, ArrowRight, ArrowUpRight, ChevronLeft, ChevronRight, CircleCheck,
  CircleHelp, Clock3, CodeXml, CreditCard, FileArchive, Fingerprint, GitFork, Globe, History, LayoutGrid,
  Link2, LoaderCircle, LockKeyhole, LogOut, Menu, ScanLine, Search, Shield, ShieldAlert, ShieldCheck, X,
} from "lucide-react";
import { api, ApiError, post, SESSION_EXPIRED_EVENT, type Assessment, type Configuration, type Kind, type Overview, type Status, type User } from "./api";
import { Report } from "./report";

type View = "overview" | "project" | "website" | "phishing" | "history" | "plans";
type Location = { view: View; id?: string };
const viewNames: Record<View, string> = {
  overview: "Overview", project: "Project assessment", website: "Website security", phishing: "Phishing check",
  history: "Assessment history", plans: "Plans & billing",
};
const sourceNames: Record<Kind, string> = { zip: "ZIP project", github: "GitHub project", website: "Website security", phishing: "Phishing check" };
const workspace = [
  { view: "overview", icon: LayoutGrid }, { view: "history", icon: History }, { view: "plans", icon: CreditCard },
] as const;
const tools = [
  { view: "project", icon: CodeXml, color: "green", label: "Project assessment", description: "Inspect a ZIP archive or GitHub repository for code quality, dependencies, and security findings." },
  { view: "website", icon: Globe, color: "blue", label: "Website security", description: "Review HTTPS, redirects, and security headers on a website you have permission to assess." },
  { view: "phishing", icon: ShieldAlert, color: "amber", label: "Phishing check", description: "Check suspicious links for impersonation signals and known phishing listings." },
] as const;
const methodIcons = { zip: FileArchive, github: GitFork, website: Globe, phishing: ShieldAlert } as const;
const statusNames = { pending: "Queued", processing: "In progress", completed: "Completed", failed: "Failed" };
const emptyOverview: Overview = { total: 0, pending: 0, processing: 0, completed: 0, failed: 0, recent: [] };
const date = (value: string) => new Intl.DateTimeFormat(undefined, { dateStyle: "medium" }).format(new Date(value));
const errorText = (error: unknown) => error instanceof Error ? error.message : "Something went wrong. Try again.";

function readLocation(): Location {
  const [view, id] = window.location.hash.slice(1).split("/");
  return Object.hasOwn(viewNames, view) ? { view: view as View, id: view === "history" ? id : undefined } : { view: "overview" };
}

export default function Home() {
  const [location, setLocation] = useState<Location>({ view: "overview" });
  const [user, setUser] = useState<User | null>(null);
  const [authReady, setAuthReady] = useState(false);
  const [authMode, setAuthMode] = useState<"login" | "register" | null>(null);
  const [configuration, setConfiguration] = useState<Configuration | null>(null);
  const [configError, setConfigError] = useState("");
  const [banner, setBanner] = useState("");
  const [mobile, setMobile] = useState(false);
  const main = useRef<HTMLElement>(null);
  const profileRequest = useRef<AbortController | null>(null);
  const clearSession = useCallback(() => {
    profileRequest.current?.abort();
    setUser(null);
    setConfiguration(null);
    setConfigError("");
    setAuthReady(true);
  }, []);
  const updateUser = useCallback(async () => {
    profileRequest.current?.abort();
    const controller = new AbortController();
    profileRequest.current = controller;
    try {
      const profile = await api<User>("/auth/me", { signal: controller.signal });
      if (!controller.signal.aborted) setUser(profile);
    }
    catch (error) {
      if (controller.signal.aborted) return;
      if (error instanceof ApiError && error.status === 401) clearSession();
      else setBanner(errorText(error));
    } finally { if (!controller.signal.aborted) setAuthReady(true); }
  }, [clearSession]);

  useEffect(() => {
    const expire = () => {
      clearSession();
      setBanner("Your session has expired. Sign in again to continue.");
    };
    window.addEventListener(SESSION_EXPIRED_EVENT, expire);
    window.addEventListener("focus", updateUser);
    return () => {
      window.removeEventListener(SESSION_EXPIRED_EVENT, expire);
      window.removeEventListener("focus", updateUser);
      profileRequest.current?.abort();
    };
  }, [clearSession, updateUser]);

  useEffect(() => {
    const sync = () => setLocation(readLocation());
    window.addEventListener("hashchange", sync);
    const billing = new URLSearchParams(window.location.search).get("billing");
    const initial = window.setTimeout(() => {
      sync();
      void updateUser();
      if (billing === "success") {
        setBanner("Checkout finished. Your plan updates after Stripe verifies the subscription.");
        window.history.replaceState(null, "", window.location.pathname + window.location.hash);
      }
    }, 0);
    const refresh = billing === "success" ? window.setTimeout(() => { void updateUser(); }, 2500) : undefined;
    return () => {
      window.clearTimeout(initial);
      window.clearTimeout(refresh);
      window.removeEventListener("hashchange", sync);
    };
  }, [updateUser]);

  useEffect(() => {
    if (!user?.id) return;
    const controller = new AbortController();
    api<Configuration>("/billing/configuration", { signal: controller.signal })
      .then((value) => { setConfiguration(value); setConfigError(""); })
      .catch((error) => { if (!controller.signal.aborted) setConfigError(errorText(error)); });
    return () => controller.abort();
  }, [user?.id]);

  const navigate = useCallback((view: View, id?: string) => {
    const hash = `#${view}${id ? `/${id}` : ""}`;
    if (window.location.hash !== hash) window.location.hash = hash;
    setLocation({ view, id });
    setMobile(false);
    window.scrollTo(0, 0);
    main.current?.focus({ preventScroll: true });
  }, []);

  async function signOut() {
    profileRequest.current?.abort();
    try {
      await post<void>("/auth/session/logout", {});
      clearSession();
      setBanner("");
      navigate("overview");
    } catch (error) { setBanner(errorText(error)); }
  }
  function submitted(id: string) {
    navigate("history", id);
    void updateUser();
  }

  const view = location.view;
  const tool = tools.find((item) => item.view === view);
  const navGroup = (items: readonly { view: View; icon: typeof Shield }[]) => items.map(({ view: tab, icon: Icon }) => (
    <a key={tab} href={`#${tab}`} aria-current={view === tab ? "page" : undefined} onClick={(event) => { event.preventDefault(); navigate(tab); }}>
      <Icon size={18} strokeWidth={1.8} />{viewNames[tab]}
    </a>
  ));

  return (
    <div className="shell">
      <a className="skip-link" href="#main">Skip to content</a>
      {mobile && <button type="button" className="mobile-overlay" aria-label="Close navigation" onClick={() => setMobile(false)} />}
      <aside className={`sidebar ${mobile ? "sidebar-open" : ""}`} aria-label="Workspace">
        <a className="brand" href="#overview" onClick={(event) => { event.preventDefault(); navigate("overview"); }}>
          <span className="logo"><ShieldCheck size={23} strokeWidth={2} /></span><span>DevGuard<span className="brand-accent"> AI</span></span>
        </a>
        <nav aria-label="Main navigation">
          <span className="nav-heading">Workspace</span>{navGroup(workspace.slice(0, 2))}
          <span className="nav-heading tools-heading">Analysis tools</span>{navGroup(tools)}
          <span className="nav-heading tools-heading">Account</span>{navGroup(workspace.slice(2))}
        </nav>
        <div className="side-bottom">
          {user && <div className="usage"><div><span>Scan allowance</span><strong>{user.scans_used} / {user.scan_limit}</strong></div><progress aria-label="Scans used" value={user.scans_used} max={user.scan_limit} /><small>{user.subscription_tier === "pro" ? "Pro" : "Free"} plan</small></div>}
          <div className="side-footer"><LockKeyhole size={15} /> Security workspace</div>
        </div>
      </aside>
      <div className="main-shell">
        <header className="topbar">
          <button className="icon-button menu-button" type="button" aria-label="Open navigation" aria-expanded={mobile} onClick={() => setMobile(!mobile)}><Menu size={23} /></button>
          <div className="breadcrumbs"><span>Workspace</span><ChevronRight size={14} /><strong>{location.id ? "Assessment report" : viewNames[view]}</strong></div>
          <div className="top-actions">
            {user ? <><span className="user-name">{user.name}</span><span className="avatar" aria-hidden="true">{user.name.slice(0, 1).toUpperCase()}</span><button type="button" className="icon-button" aria-label="Sign out" title="Sign out" onClick={() => void signOut()}><LogOut size={17} /></button></>
              : <><button className="button quiet" onClick={() => setAuthMode("login")}>Sign in</button><button className="button primary top-register" onClick={() => setAuthMode("register")}>Create account <ArrowRight size={16} /></button></>}
          </div>
        </header>
        <main className="main-content" tabIndex={-1} id="main" ref={main}>
          {banner && <div className="notice banner" role="status">{banner}<button className="icon-button" aria-label="Dismiss notice" onClick={() => setBanner("")}><X size={16} /></button></div>}
          {view === "overview" ? <OverviewView key={user?.id ?? "guest"} user={user} open={navigate} start={() => user ? navigate("project") : setAuthMode("register")} /> :
            !authReady ? <Loading text="Checking your session" /> :
            !user && view !== "plans" ? <section className="panel gate"><span className="tool-icon green"><LockKeyhole size={24} /></span><h1>{viewNames[view]}</h1><p>Sign in to run assessments and keep your reports together.</p><button className="button primary" onClick={() => setAuthMode("login")}>Sign in <ArrowRight size={16} /></button><button className="button quiet" onClick={() => setAuthMode("register")}>Create account</button></section> :
            tool && user ? <ScanForm key={`${user.id}-${tool.view}`} tool={tool} user={user} configuration={configuration} onSubmit={submitted} openPlans={() => navigate("plans")} /> :
            view === "plans" ? <Plans key={user?.id ?? "guest"} user={user} configuration={configuration} configError={configError} signUp={() => setAuthMode("register")} /> :
            location.id ? <AssessmentView key={`${user?.id}-${location.id}`} id={location.id} back={() => navigate("history")} /> :
            <HistoryView key={user?.id} open={(id) => navigate("history", id)} start={() => navigate("project")} />}
        </main>
        <footer className="page-footer"><span>DevGuard AI</span><span>Code quality · Website security · Phishing detection</span></footer>
      </div>
      {authMode && <AuthDialog mode={authMode} close={() => setAuthMode(null)} change={setAuthMode} onSuccess={(profile) => { profileRequest.current?.abort(); setUser(profile); setConfiguration(null); setConfigError(""); setAuthReady(true); setAuthMode(null); setBanner(""); }} />}
    </div>
  );
}

function AuthDialog({ mode, close, change, onSuccess }: { mode: "login" | "register"; close: () => void; change: (mode: "login" | "register") => void; onSuccess: (user: User) => void }) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const register = mode === "register";
  useEffect(() => {
    const element = dialog.current;
    element?.showModal();
    return () => element?.close();
  }, []);
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setError("");
    const values = Object.fromEntries(new FormData(event.currentTarget));
    try { onSuccess(await post<User>(register ? "/auth/register" : "/auth/session/login", values)); }
    catch (failure) { setError(errorText(failure)); }
    finally { setBusy(false); }
  }
  return <dialog ref={dialog} onCancel={(event) => { event.preventDefault(); if (!busy) close(); }} aria-labelledby="auth-title">
    <div className="dialog-heading"><span className="logo"><ShieldCheck size={23} /></span><button className="icon-button" type="button" aria-label="Close sign-in dialog" disabled={busy} onClick={close}><X size={22} /></button></div>
    <h2 id="auth-title">{register ? "Create your account" : "Sign in to DevGuard"}</h2>
    <p>{register ? "Start your free security workspace." : "Access your assessments and reports."}</p>
    <form className="form-stack" onSubmit={submit}>
      {register && <label>Full name<input name="name" autoComplete="name" minLength={2} maxLength={80} required /></label>}
      <label>Email address<input name="email" type="email" autoComplete="email" maxLength={254} required /></label>
      <label>Password<input name="password" type="password" autoComplete={register ? "new-password" : "current-password"} minLength={register ? 12 : 1} maxLength={128} required />{register && <small>Use at least 12 characters.</small>}</label>
      {error && <ErrorNote message={error} />}
      <button type="submit" className="button primary" disabled={busy}>{busy && <LoaderCircle className="spin" size={17} />}{register ? "Create account" : "Sign in"}</button>
    </form>
    <div className="dialog-switch">{register ? "Already have an account?" : "New to DevGuard?"} <button className="text-button" disabled={busy} onClick={() => { setError(""); change(register ? "login" : "register"); }}>{register ? "Sign in" : "Create an account"}</button></div>
  </dialog>;
}

function SectionHeading({ title, children, icon }: { title: string; children?: ReactNode; icon?: ReactNode }) {
  return <div className="view-heading">{icon}<div><h1>{title}</h1>{children && <p>{children}</p>}</div></div>;
}

function Radar() {
  return <div className="radar" aria-hidden="true">
    <div className="radar-field"><div className="radar-ring"/><div className="radar-ring middle"/><div className="radar-ring inner"/><div className="radar-center"><ShieldCheck size={57} strokeWidth={1.5}/></div><i className="radar-point one"/><i className="radar-point two"/><i className="radar-point three"/><i className="radar-point four"/></div>
    <div className="radar-chip chip-top"><CodeXml size={19}/></div><div className="radar-chip chip-bottom"><Globe size={19}/></div><div className="radar-chip chip-side"><Fingerprint size={18}/></div>
  </div>;
}

function OverviewView({ user, open, start }: { user: User | null; open: (view: View, id?: string) => void; start: () => void }) {
  const [data, setData] = useState<Overview | null>(null);
  const [error, setError] = useState("");
  useEffect(() => {
    if (!user?.id) return;
    const controller = new AbortController();
    let task: ReturnType<typeof setTimeout>;
    async function refresh() {
      try {
        const value = await api<Overview>("/assessments/overview", { signal: controller.signal });
        if (!controller.signal.aborted) { setData(value); setError(""); }
      } catch (failure) { if (!controller.signal.aborted) setError(errorText(failure)); }
      if (!controller.signal.aborted) task = setTimeout(refresh, 6000);
    }
    void refresh();
    return () => { controller.abort(); clearTimeout(task); };
  }, [user?.id]);
  const totals = user ? data : emptyOverview;
  const stats = [
    { title: "Total assessments", value: totals?.total, icon: Activity, color: "green" },
    { title: "Completed", value: totals?.completed, icon: CircleCheck, color: "mint" },
    { title: "In progress", value: totals ? totals.pending + totals.processing : undefined, icon: Clock3, color: "blue" },
    { title: "Failed", value: totals?.failed, icon: ShieldAlert, color: "amber" },
  ];
  return <>
    <div className="dashboard-heading"><SectionHeading title="Security overview">{user ? "Track assessments, review findings, and run your next check." : "Assess code, review website security, and investigate suspicious links."}</SectionHeading>{user && <button className="button primary desktop-new" onClick={start}><ScanLine size={17} /> New assessment</button>}</div>
    <section className="hero" aria-labelledby="hero-title">
      <div className="hero-copy"><div className="hero-label"><ShieldCheck size={15}/> DevGuard AI</div><h2 id="hero-title">Find security issues<br/>before they spread.</h2><p>Inspect source code, review website settings, and check suspicious URLs from one workspace.</p><div className="hero-actions"><button className="button hero-primary" onClick={start}>{user ? "Start an assessment" : "Get started"} <ArrowRight size={17}/></button><button className="button hero-secondary" onClick={() => open("phishing")}><Link2 size={16}/> Check a link</button></div></div>
      <Radar />
    </section>
    {user && <div className="stats-grid">{stats.map(({ title, icon: Icon, value, color }) => <div className="stat panel" key={title}><div className="stat-label"><span>{title}</span><span className={`tool-icon ${color}`}><Icon size={18}/></span></div><strong>{value ?? "—"}</strong></div>)}</div>}
    {error && <ErrorNote message={error}/>}
    <section aria-labelledby="tools-title">
      <div className="section-title"><h2 id="tools-title">Analysis tools</h2></div>
      <div className="tool-grid">{tools.map(({ view, icon: Icon, color, label, description }) => <button className="panel tool-card" key={view} onClick={() => open(view)}><span className={`tool-icon ${color}`}><Icon size={23}/></span><ArrowUpRight className="card-arrow" size={18}/><strong>{label}</strong><span className="tool-description">{description}</span></button>)}</div>
    </section>
    {user && <section aria-labelledby="recent-title" className="recent-section">
      <div className="section-title"><h2 id="recent-title">Recent assessments</h2><button className="text-button" onClick={() => open("history")}>View history <ArrowRight size={16}/></button></div>
      {data ? <AssessmentList items={data.recent} open={(id) => open("history", id)} empty="Run an assessment to see your results here."/> : <Loading text="Loading assessments"/>}
    </section>}
  </>;
}

function ScanForm({ tool, user, configuration, onSubmit, openPlans }: { tool: typeof tools[number]; user: User; configuration: Configuration | null; onSubmit: (id: string) => void; openPlans: () => void }) {
  const [mode, setMode] = useState<"zip" | "github">("zip");
  const [file, setFile] = useState<File | null>(null);
  const [url, setUrl] = useState("");
  const [authorized, setAuthorized] = useState(false);
  const [consent, setConsent] = useState(false);
  const [checks, setChecks] = useState(["transport", "redirects", "headers"]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const { view, icon: Icon, color, label, description } = tool;

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setError("");
    try {
      let next: Assessment;
      if (view === "project" && mode === "zip") {
        if (!file || !file.name.toLowerCase().endsWith(".zip") || !file.size || file.size > 15 * 1024 * 1024) throw new Error("Choose a nonempty ZIP archive of up to 15 MiB.");
        next = await api<Assessment>(`/assessments/zip?filename=${encodeURIComponent(file.name)}`, { method: "POST", body: file, headers: { "Content-Type": "application/zip" }, timeoutMs: 180_000 });
      } else if (view === "project") {
        next = await post<Assessment>("/assessments/github", { url });
      } else if (view === "website") {
        if (!checks.length) throw new Error("Select at least one website check.");
        next = await post<Assessment>("/assessments/website", { url, authorized, checks });
      } else {
        next = await post<Assessment>("/assessments/phishing", { url, reputation: consent });
      }
      onSubmit(next.id);
    } catch (failure) { setError(errorText(failure)); }
    finally { setBusy(false); }
  }
  const options = [
    ["transport", "HTTPS & TLS", "Review the connection and certificate."],
    ["redirects", "Redirects", "Inspect publicly observable redirect behavior."],
    ["headers", "Security headers", "Review CSP, HSTS, frame protection, and other headers."],
    ["cookies", "Cookie attributes", "Review Secure, HttpOnly, and SameSite flags."],
  ];
  return <>
    <SectionHeading title={label} icon={<span className={`tool-icon wide ${color}`}><Icon size={26}/></span>}>{description}</SectionHeading>
    <div className="form-layout">
      <section className="panel scan-panel">
        <h2>{view === "project" ? "Choose a project source" : view === "website" ? "Website to assess" : "Link to investigate"}</h2>
        {view === "project" && <div className="tabs" role="group" aria-label="Project source">
          <button className={mode === "zip" ? "selected" : ""} type="button" aria-pressed={mode === "zip"} onClick={() => { setMode("zip"); setError(""); }}><FileArchive size={17}/> ZIP upload</button>
          <button className={mode === "github" ? "selected" : ""} type="button" aria-pressed={mode === "github"} onClick={() => { setMode("github"); setError(""); }}><GitFork size={17}/> Public GitHub</button>
        </div>}
        <form className="form-stack" onSubmit={submit}>
          {view === "project" && mode === "zip" ? <label className="drop-zone" onDragOver={(event) => event.preventDefault()} onDrop={(event) => { event.preventDefault(); setFile(event.dataTransfer.files[0] ?? null); setError(""); }}><FileArchive size={29}/><strong>{file ? file.name : "Choose or drop a ZIP archive"}</strong><small>{file ? `${(file.size / 1024 / 1024).toFixed(2)} MiB · select to replace` : "Maximum size 15 MiB"}</small><input type="file" accept=".zip,application/zip" aria-label="ZIP archive" onChange={(event) => { setFile(event.target.files?.[0] ?? null); setError(""); }}/></label> :
            <label>{view === "project" ? "Repository URL" : "Website URL"}<input inputMode="url" value={url} onChange={(event) => setUrl(event.target.value)} name="url" autoComplete="off" placeholder={view === "project" ? "https://github.com/owner/repository" : "https://example.com"} required maxLength={2048}/></label>}
          {view === "website" && <>
            <fieldset><legend>Checks to run</legend><div className="check-list">{options.map(([key, title, detail]) => <label key={key} className="check-line"><input type="checkbox" checked={checks.includes(key)} disabled={key === "cookies" && user.subscription_tier !== "pro"} onChange={(event) => setChecks(event.target.checked ? [...checks, key] : checks.filter((value) => value !== key))}/><span><strong>{title} {key === "cookies" && <button type="button" className="text-button" onClick={openPlans}>Pro</button>}</strong><small>{detail}</small></span></label>)}</div></fieldset>
            <label className="check-line authorization"><input type="checkbox" checked={authorized} onChange={(event) => setAuthorized(event.target.checked)} required/><span>I own this website or have permission to assess it.</span></label>
          </>}
          {view === "phishing" && <label className="check-line"><input type="checkbox" checked={consent} onChange={(event) => setConsent(event.target.checked)} disabled={!configuration?.reputation_enabled}/><span><strong>Check Google Web Risk</strong><small>{configuration?.reputation_enabled ? "Sends the submitted URL to Google for a phishing reputation lookup." : "Reputation lookup is currently unavailable. URL pattern checks are available."}</small></span></label>}
          {view === "project" && <p className="form-note">Dependency lookups send package names and versions to OSV and public package registries. Your source code is not sent to those services.</p>}
          {error && <ErrorNote message={error}/>}
          <button className="button primary form-submit" disabled={busy} type="submit">{busy ? <LoaderCircle className="spin" size={18}/> : <ScanLine size={18}/>} {busy ? "Submitting…" : view === "phishing" ? "Check URL" : "Run assessment"}</button>
        </form>
      </section>
      <aside className="panel guidance">
        <span className={`tool-icon ${color}`}><CircleHelp size={20}/></span>
        <h2>{view === "project" ? "What gets inspected" : view === "website" ? "Scan scope" : "How to read the result"}</h2>
        {view === "project" ? <ul><li>Project files, manifests, and detected technologies</li><li>Static code quality and security patterns</li><li>Dependency advisory matches through OSV</li><li>Test files, contracts, and supplied coverage</li></ul> :
          view === "website" ? <ul><li>Public HTTP and HTTPS endpoints</li><li>Passive HEAD requests with bounded redirects</li><li>Recommendations based on observed configuration</li></ul> :
            <p>DevGuard looks for URL patterns associated with impersonation and can check a reputation list when configured. A low-risk result cannot confirm that a site is genuine.</p>}
        <div className="guidance-note"><LockKeyhole size={16}/>{view === "project" ? "Uploaded code stays unexecuted." : view === "website" ? "Private network destinations are blocked." : "DevGuard never opens the suspicious link."}</div>
      </aside>
    </div>
  </>;
}

function AssessmentList({ items, open, empty }: { items: Assessment[]; open: (id: string) => void; empty: string }) {
  if (!items.length) return <div className="panel empty"><History size={24}/><p>{empty}</p></div>;
  return <div className="panel assessment-list"><table><thead><tr><th scope="col">Assessment</th><th scope="col">Status</th><th scope="col">Submitted</th><th scope="col"><span className="sr-only">Open report</span></th></tr></thead><tbody>{items.map((item) => {
    const Icon = methodIcons[item.source_type];
    return <tr key={item.id}><td><a href={`#history/${item.id}`} className="table-name" onClick={(event) => { event.preventDefault(); open(item.id); }}><span className="tool-icon green"><Icon size={17}/></span><span><strong>{item.project_name}</strong><small>{sourceNames[item.source_type]}</small></span></a></td><td><StatusTag status={item.status}/></td><td className="table-date">{date(item.created_at)}</td><td><button type="button" className="icon-button" aria-label={`Open assessment ${item.project_name}`} onClick={() => open(item.id)}><ChevronRight size={19}/></button></td></tr>;
  })}</tbody></table></div>;
}

function HistoryView({ open, start }: { open: (id: string) => void; start: () => void }) {
  const [status, setStatus] = useState("");
  const [kind, setKind] = useState("");
  const [search, setSearch] = useState("");
  const [page, setPage] = useState(0);
  const [items, setItems] = useState<{ items: Assessment[]; has_more: boolean } | null>(null);
  const [error, setError] = useState("");
  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({ offset: String(page * 20), limit: "20" });
    if (status) query.set("status", status);
    if (kind) query.set("kind", kind);
    if (search.trim()) query.set("search", search.trim());
    const task = setTimeout(() => {
      api<{ items: Assessment[]; has_more: boolean }>(`/assessments?${query}`, { signal: controller.signal })
        .then((result) => { setItems(result); setError(""); })
        .catch((failure) => { if (!controller.signal.aborted) setError(errorText(failure)); });
    }, 220);
    return () => { clearTimeout(task); controller.abort(); };
  }, [page, status, kind, search]);
  function change(setter: (value: string) => void, value: string) { setter(value); setPage(0); setItems(null); }
  return <><div className="dashboard-heading"><SectionHeading title="Assessment history">Find previous assessments and open their reports.</SectionHeading><button className="button primary" onClick={start}><ScanLine size={17}/> New assessment</button></div>
    <div className="filters"><label className="search-box"><Search size={18}/><input aria-label="Search assessments" placeholder="Search by name or source" value={search} maxLength={130} onChange={(event) => change(setSearch, event.target.value)}/></label>
      <select aria-label="Filter by assessment type" value={kind} onChange={(event) => change(setKind, event.target.value)}><option value="">All types</option>{Object.entries(sourceNames).map(([value, title]) => <option key={value} value={value}>{title}</option>)}</select>
      <select aria-label="Filter by status" value={status} onChange={(event) => change(setStatus, event.target.value)}><option value="">All statuses</option>{Object.entries(statusNames).map(([value, title]) => <option key={value} value={value}>{title}</option>)}</select></div>
    {error ? <ErrorNote message={error}/> : items ? <AssessmentList items={items.items} empty={search || status || kind ? "No assessments match those filters." : "You have no assessments yet."} open={open}/> : <Loading text="Loading assessment history"/>}
    {(page > 0 || items?.has_more) && <div className="pagination"><button className="button secondary" type="button" disabled={!page} onClick={() => { setItems(null); setPage(page - 1); }}><ChevronLeft size={16}/> Previous</button><span>Page {page + 1}</span><button className="button secondary" type="button" disabled={!items?.has_more} onClick={() => { setItems(null); setPage(page + 1); }}>Next <ChevronRight size={16}/></button></div>}
  </>;
}

function AssessmentView({ id, back }: { id: string; back: () => void }) {
  const [assessment, setAssessment] = useState<Assessment | null>(null);
  const [error, setError] = useState("");
  useEffect(() => {
    const controller = new AbortController();
    let task: ReturnType<typeof setTimeout>;
    async function refresh() {
      try {
        const result = await api<Assessment>(`/assessments/${encodeURIComponent(id)}`, { signal: controller.signal });
        if (controller.signal.aborted) return;
        setAssessment(result);
        setError("");
        if (result.status === "pending" || result.status === "processing") task = setTimeout(refresh, 1200);
      } catch (failure) { if (!controller.signal.aborted) setError(errorText(failure)); }
    }
    void refresh();
    return () => { controller.abort(); clearTimeout(task); };
  }, [id]);
  return <><button className="text-button back-link" onClick={back}><ArrowLeft size={17}/> Assessment history</button>
    {error ? <ErrorNote message={error}/> : !assessment ? <Loading text="Loading assessment"/> : <>
      <div className="dashboard-heading report-heading"><SectionHeading title={assessment.project_name}>{sourceNames[assessment.source_type]} · {date(assessment.created_at)}</SectionHeading>
        {assessment.status === "completed" && <a className="button secondary" href={`/api/v1/assessments/${encodeURIComponent(id)}/pdf`}><ArrowDownToLine size={17}/> Download PDF</a>}</div>
      <div className="report-source"><span>{assessment.source_reference}</span><StatusTag status={assessment.status}/></div>
      {assessment.status === "failed" && <ErrorNote message={assessment.error_message ?? "The assessment failed."}/>}
      {(assessment.status === "pending" || assessment.status === "processing") && <div className="panel scan-progress"><LoaderCircle className="spin" size={29}/><h2>{assessment.status === "pending" ? "Assessment queued" : "Running checks"}</h2><p>You can leave this page and return from assessment history.</p><progress aria-label="Assessment progress" value={assessment.progress} max={100}/><strong>{assessment.progress}%</strong></div>}
      {assessment.results && <Report result={assessment.results}/>}
    </>}
  </>;
}

function Plans({ user, configuration, configError, signUp }: { user: User | null; configuration: Configuration | null; configError: string; signUp: () => void }) {
  const [term, setTerm] = useState<"monthly" | "yearly">("monthly");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  async function purchase(portal = false) {
    if (!user) { signUp(); return; }
    setBusy(true); setError("");
    try {
      const result = await post<{ url: string }>(portal ? "/billing/portal" : `/billing/checkout?term=${term}`, {});
      const destination = new URL(result.url);
      const expectedHost = portal ? "billing.stripe.com" : "checkout.stripe.com";
      if (destination.protocol !== "https:" || destination.hostname !== expectedHost || destination.username || destination.password || destination.port) {
        throw new Error("Stripe returned an unexpected billing address. Please try again.");
      }
      window.location.assign(destination.href);
    } catch (failure) { setError(errorText(failure)); setBusy(false); }
  }
  return <><SectionHeading title="Plans & billing">Manage your scan allowance and access to premium checks.</SectionHeading>
    <div className="tabs billing-tabs" role="group" aria-label="Billing frequency"><button type="button" aria-pressed={term === "monthly"} className={term === "monthly" ? "selected" : ""} onClick={() => setTerm("monthly")}>Monthly</button><button type="button" aria-pressed={term === "yearly"} className={term === "yearly" ? "selected" : ""} onClick={() => setTerm("yearly")}>Yearly</button></div>
    {(error || configError) && <ErrorNote message={error || configError}/>}
    {user && configuration && !configuration.billing_enabled && <div className="notice">Checkout is unavailable on this deployment. Free assessments are available.</div>}
    <div className="plans-grid">
      <section className="panel plan"><h2>Free</h2><div className="price">$0</div><ul><li><CircleCheck/> 10 assessments per 30 days</li><li><CircleCheck/> ZIP, GitHub, and website checks</li><li><CircleCheck/> Phishing URL analysis</li><li><CircleCheck/> Assessment history and PDF reports</li></ul>{user ? <p>{user.subscription_tier === "free" ? "Current plan" : "Free plan"}</p> : <button className="button secondary" onClick={signUp}>Create a free account</button>}</section>
      <section className="panel plan pro-plan"><h2>Pro</h2><div className="price">{term === "monthly" ? "$5.99" : "$13.90"}<span> / {term === "monthly" ? "month" : "year"}</span></div><ul><li><CircleCheck/> 100 assessments per 30 days</li><li><CircleCheck/> All Free plan features</li><li><CircleCheck/> Website cookie attribute checks</li><li><CircleCheck/> Subscription management through Stripe</li></ul>
        <button className="button primary" type="button" disabled={busy || (!!user && !configuration?.billing_enabled)} onClick={() => void purchase(!!user?.billing_customer && user.subscription_tier === "pro")}>{busy ? "Opening Stripe…" : user?.subscription_tier === "pro" ? "Manage billing" : "Upgrade to Pro"} <ArrowRight size={17}/></button>
        {user?.billing_customer && user.subscription_tier === "free" && <button type="button" className="text-button" disabled={busy || !configuration?.billing_enabled} onClick={() => void purchase(true)}>Manage existing billing</button>}
      </section>
    </div>
  </>;
}

function StatusTag({ status }: { status: Status }) { return <span className={`status ${status}`}><i/>{statusNames[status]}</span>; }
function ErrorNote({ message }: { message: string }) { return <div className="notice error" role="alert"><ShieldAlert size={18}/><span>{message}</span></div>; }
function Loading({ text }: { text: string }) { return <div className="panel loading" role="status"><LoaderCircle size={20} className="spin"/>{text}…</div>; }
