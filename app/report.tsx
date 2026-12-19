"use client";

import { useState, type ReactNode } from "react";
import { CircleCheck, CircleHelp, Fingerprint, ShieldAlert, ShieldCheck } from "lucide-react";
import type { Finding, Results } from "./api";

function Box({ title, children }: { title: string; children: ReactNode }) {
  return <section className="panel report-box"><h2>{title}</h2>{children}</section>;
}

function FindingList({ findings }: { findings: Finding[] }) {
  const [severity, setSeverity] = useState("");
  const [module, setModule] = useState("");
  const modules = [...new Set(findings.map((item) => item.module))].sort();
  const filtered = findings.filter((item) => (!severity || item.severity === severity) && (!module || module === item.module));
  return <Box title="Findings">
    {findings.length > 0 && <div className="filters finding-filters">
      <select aria-label="Filter findings by severity" value={severity} onChange={(event) => setSeverity(event.target.value)}><option value="">All severities</option>{["high", "medium", "low", "info"].map((value) => <option className="capitalize" key={value}>{value}</option>)}</select>
      <select aria-label="Filter findings by module" value={module} onChange={(event) => setModule(event.target.value)}><option value="">All modules</option>{modules.map((value) => <option key={value}>{value}</option>)}</select>
    </div>}
    {!filtered.length ? <p>{findings.length ? "No findings match the selected filters." : "No findings were recorded in the checks completed."}</p> :
      <div className="findings">{filtered.map((item, index) => <details key={`${item.module}-${item.location}-${index}`}>
        <summary><span className={`severity ${item.severity}`}>{item.severity}</span><span><strong>{item.title}</strong><small>{item.module}{item.location && ` · ${item.location}`}</small></span></summary>
        <p>{item.evidence}</p><p><strong>Recommendation</strong> {item.recommendation}</p>
      </details>)}</div>}
  </Box>;
}

export function Report({ result }: { result: Results }) {
  const intel = result.dependency_intelligence;
  const functionData = result.functionality;
  const verdictDanger = result.verdict === "Known phishing listing" || result.verdict === "Suspicious indicators";
  const shieldOrigin = result.engine === "Shield phishing rules v1";
  const reputationStatus = {
    matched: shieldOrigin ? "Google Web Risk lists this origin for social engineering." : "Google Web Risk lists this URL for social engineering.",
    no_match: shieldOrigin ? "Google Web Risk returned no listing for this origin." : "Google Web Risk returned no listing for this URL.",
    unconfigured: "Google Web Risk is unavailable on this deployment.",
    unavailable: "Google Web Risk could not be reached during the assessment.",
    skipped: "No reputation lookup was performed.",
  }[result.reputation?.status ?? "skipped"];
  return <div className="report-stack">
    {result.verdict && <div className={`panel verdict ${verdictDanger ? "warning-verdict" : ""}`}><span className={`tool-icon wide ${verdictDanger ? "amber" : "green"}`}>{verdictDanger ? <ShieldAlert size={27}/> : <Fingerprint size={27}/>}</span><div><h2>{result.verdict}</h2>{shieldOrigin && <p><strong>Shield AI · Origin-only assessment</strong>{result.origin && <> · {result.origin}</>}. Full URL reputation has not been assessed.</p>}<p>{reputationStatus} {result.host && <>Host inspected <strong>{result.host}</strong>.</>}</p></div></div>}
    {result.files !== undefined && <div className="panel report-metrics"><div>{result.score !== null && result.score !== undefined ? <><strong>{result.score}<small>/100</small></strong><span>Assessment score</span></> : <span>Score unavailable for this project</span>}</div><div><strong>{result.files}</strong><span>Files inspected</span></div><div><strong>{result.dependency_count}</strong><span>Dependency records</span></div><div><strong>{result.findings_total ?? result.findings.length}</strong><span>Findings</span></div></div>}
    {result.final_status !== undefined && <div className="panel verdict"><span className="tool-icon wide blue"><ShieldCheck size={27}/></span><div><h2>HTTP {result.final_status}</h2><p>Final HEAD response{result.checks?.length ? ` · Checks selected: ${result.checks.join(", ")}` : ""}</p></div></div>}
    {result.findings_total !== undefined && result.findings_total > result.findings.length && <div className="notice"><CircleHelp size={17}/> Showing {result.findings.length} of {result.findings_total} findings, ordered by severity.</div>}
    <FindingList findings={result.findings}/>
    {result.languages && <Box title="Project inventory">
      <div className="tags">{Object.entries(result.languages).map(([language, count]) => <span key={language}>{language} <strong>{count}</strong></span>)}{result.frameworks?.map((value) => <span key={value}>{value}</span>)}</div>
      <p>{result.duplicates ?? 0} repeated source blocks detected. {result.skipped_text_files ?? 0} text files skipped due to size, scan limits, or encoding.</p>
      <details className="report-details"><summary>Project structure</summary><ul>{result.tree?.map((path) => <li key={path}>{path}</li>)}</ul></details>
      <details className="report-details"><summary>Manifests and licenses</summary><ul>{result.manifests?.map((entry) => <li key={entry.path}><strong>{entry.tool}</strong> · {entry.path}</li>)}{result.licenses?.map((value) => <li key={value}>{value}</li>)}</ul></details>
    </Box>}
    {intel && <Box title="Dependency intelligence">
      <p>OSV status <strong>{intel.status.replaceAll("_", " ")}</strong> · {intel.checked} of {intel.eligible} eligible exact versions checked{intel.queried_at ? ` · ${new Date(intel.queried_at).toLocaleString()}` : ""}.</p>
      {!!result.registry_metadata?.eligible && <p>Latest release metadata received for {result.registry_metadata.checked} of {result.registry_metadata.eligible} eligible packages.</p>}
      {intel.advisories.length > 0 && <ul>{intel.advisories.map((item, index) => <li key={`${item.id}-${index}`}><a href={`https://osv.dev/vulnerability/${encodeURIComponent(item.id)}`} target="_blank" rel="noreferrer">{item.id}</a> · {item.name} {item.version}{item.modified ? ` · Updated ${item.modified.slice(0, 10)}` : ""}</li>)}</ul>}
      {!!result.dependencies?.length && <details className="report-details"><summary>Dependency inventory ({result.dependencies.length}{result.dependency_count !== result.dependencies.length && ` of ${result.dependency_count}`})</summary><div className="dependency-table"><table><thead><tr><th scope="col">Package</th><th scope="col">Version</th><th scope="col">Source</th><th scope="col">Latest registry release</th></tr></thead><tbody>{result.dependencies.map((item) => <tr key={`${item.ecosystem}-${item.name}-${item.version}-${item.kind}`}><td>{item.name}<small>{item.ecosystem}</small></td><td>{item.version}</td><td>{item.kind}<small>{item.manifest}</small></td><td>{item.registry?.latest ?? "—"}{item.registry?.comparison && <small>{item.registry.comparison}</small>}{item.registry?.latest_license && <small>{item.registry.latest_license}</small>}</td></tr>)}</tbody></table></div></details>}
    </Box>}
    {functionData && <Box title="Functional evidence">
      <p>{functionData.test_count} test files detected · {Object.keys(functionData.build_scripts).length} manifests declaring scripts · {functionData.contracts.length} API contracts inspected.</p>
      {functionData.coverage.map((item) => <p key={item.path}><strong>{item.percent}%</strong> project-reported coverage · {item.path}</p>)}
      {functionData.contracts.map((item) => <p key={item.path}>{item.path} · {item.valid_structure ? `${item.paths} paths declared` : "structure needs review"}</p>)}
      <details className="report-details"><summary>Detected tests and scripts</summary><ul>{functionData.tests.map((value) => <li key={value}>{value}</li>)}{Object.entries(functionData.build_scripts).map(([value, scripts]) => <li key={value}>{value} · {scripts.join(", ")}</li>)}</ul></details>
    </Box>}
    {result.tls?.protocol && <Box title="TLS connection"><p><strong>{result.tls.protocol}</strong> · {result.tls.cipher}</p>{result.tls.expires && <p>Certificate expires {new Date(result.tls.expires).toLocaleDateString()}.</p>}</Box>}
    {!!result.redirects?.length && <Box title="Redirect chain"><ol>{result.redirects.map((entry, index) => <li key={index}><strong>HTTP {entry.status}</strong> · {entry.url}</li>)}</ol></Box>}
    {result.headers && Object.keys(result.headers).length > 0 && <Box title="Security headers"><ul className="header-list">{Object.entries(result.headers).map(([value, available]) => <li key={value}>{available ? <CircleCheck size={17}/> : <CircleHelp size={17}/>} {value} <strong>{available ? "Observed" : "Review"}</strong></li>)}</ul></Box>}
    {result.checks?.includes("cookies") && <Box title="Cookie attributes">{result.cookies?.length ? <ul>{result.cookies.map((item, index) => <li key={`${item.name}-${index}`}>{item.name} · {item.missing.length ? `Review ${item.missing.join(", ")}` : "All selected attributes observed"}</li>)}</ul> : <p>No Set-Cookie headers were observed on the final HEAD response.</p>}</Box>}
    <Box title="Scope and limitations"><ul>{result.notes.map((note) => <li key={note}>{note}</li>)}{result.score_method && result.score != null && <li>{result.score_method}</li>}</ul></Box>
  </div>;
}
