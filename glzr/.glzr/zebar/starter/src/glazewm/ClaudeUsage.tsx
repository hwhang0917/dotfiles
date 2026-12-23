import { useState, useEffect } from "react";
import * as zebar from "zebar";

// Claude Code 5h/7d rate-limit gauges, mirroring the waybar module. Reads the
// cache dropped by ~/.claude/statusline.{sh,ps1} on every statusline render;
// both the native Windows and WSL caches are polled and the freshest "ts"
// wins. Hidden until a first Claude session writes a cache.
const POLL_MS = 60_000;
const WARN_PCT = 50;
const CRIT_PCT = 80;
const BAR_CELLS = 5;
const CACHE_READS: [string, string[]][] = [
  ["cmd", ["/c", "type", "%USERPROFILE%\\.cache\\claude-usage.json"]],
  ["wsl", ["-e", "sh", "-c", "cat ~/.cache/claude-usage.json"]],
];

type ClaudeUsage = {
  h5_pct: number;
  h5_reset: number | null;
  d7_pct: number | null;
  d7_reset: number | null;
  ts: number;
};

async function readClaudeUsage(): Promise<ClaudeUsage | null> {
  const reads = await Promise.all(
    CACHE_READS.map(async ([program, args]) => {
      try {
        const { stdout } = await zebar.shellExec(program, args);
        return JSON.parse(stdout) as ClaudeUsage;
      } catch {
        return null;
      }
    }),
  );
  return (
    reads
      .filter((r): r is ClaudeUsage => r?.h5_pct != null)
      .sort((a, b) => (b.ts ?? 0) - (a.ts ?? 0))[0] ?? null
  );
}

function usageBar(pct: number): string {
  // Round to nearest cell so a non-zero percent never renders as an empty bar.
  let filled = Math.round((pct * BAR_CELLS) / 100);
  if (filled === 0 && pct > 0) filled = 1;
  filled = Math.min(filled, BAR_CELLS);
  return "█".repeat(filled) + "░".repeat(BAR_CELLS - filled);
}

function resetCountdown(resetsAt: number | null): string {
  if (resetsAt == null) return "";
  const left = Math.floor(resetsAt - Date.now() / 1000);
  if (left <= 0) return "now";
  const d = Math.floor(left / 86400);
  const h = Math.floor((left % 86400) / 3600);
  const m = Math.floor((left % 3600) / 60);
  return d > 0 ? `${d}d${h}h` : h > 0 ? `${h}h${m}m` : `${m}m`;
}

function resetStamp(resetsAt: number | null): string {
  if (resetsAt == null) return "?";
  return new Date(resetsAt * 1000).toLocaleString([], {
    weekday: "short",
    day: "2-digit",
    month: "short",
    hour: "2-digit",
    minute: "2-digit",
  });
}

function severityClass(worstPct: number): string {
  if (worstPct >= CRIT_PCT) return "critical";
  if (worstPct >= WARN_PCT) return "warning";
  return "ok";
}

function Gauge(props: { label: string; pct: number; resetsAt: number | null }) {
  return (
    <>
      <span>
        {props.label} {usageBar(props.pct)} {props.pct}%
      </span>
      {props.resetsAt != null && (
        <span className="reset">
          <i className="nf nf-md-clock_outline" />
          {resetCountdown(props.resetsAt)}
        </span>
      )}
    </>
  );
}

export function ClaudeUsageGauges() {
  const [usage, setUsage] = useState<ClaudeUsage | null>(null);

  useEffect(() => {
    const poll = () => readClaudeUsage().then(setUsage);
    poll();
    const id = setInterval(poll, POLL_MS);
    return () => clearInterval(id);
  }, []);

  if (!usage) return null;

  const p5 = Math.round(usage.h5_pct);
  const p7 = usage.d7_pct != null ? Math.round(usage.d7_pct) : null;
  const tooltip =
    `Claude usage (from last statusline update)` +
    `\n5h: ${p5}% — resets ${resetStamp(usage.h5_reset)}` +
    (p7 != null ? `\n7d: ${p7}% — resets ${resetStamp(usage.d7_reset)}` : "");

  return (
    <div
      className={`claude-usage ${severityClass(Math.max(p5, p7 ?? 0))}`}
      title={tooltip}
    >
      <i className="nf nf-md-brain" />
      <Gauge label="5h" pct={p5} resetsAt={usage.h5_reset} />
      {p7 != null && (
        <>
          <span className="divider">│</span>
          <Gauge label="7d" pct={p7} resetsAt={usage.d7_reset} />
        </>
      )}
      {/* Force-reload the whole widget, not just the usage cache. */}
      <button
        className="refresh nf nf-md-refresh"
        title="Reload widget"
        onClick={() => window.location.reload()}
      />
    </div>
  );
}
