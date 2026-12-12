"use client";

import { clsx } from "clsx/lite";
import { useState } from "react";
import { Mark, type ProviderId } from "./icons";

// Example figures only. Grok shows "Estimated"; the others show a token count
// (millions of tokens per dollar, made up).
const PROVIDERS: [ProviderId, string, number, number | null][] = [
  ["claude", "Claude", 0.81, 0.11],
  ["codex", "Codex", 0.14, 0.12],
  ["grok", "Grok", 0.05, null],
];

// Daily bars up to 30 days, weekly for 90 and 180, monthly for 12 months.
const PERIODS = [
  { days: 1, name: "Today", total: 12.4, bars: 1 },
  { days: 7, name: "7 Days", total: 74.9, bars: 7 },
  { days: 30, name: "30 Days", total: 281.4, bars: 30 },
  { days: 90, name: "90 Days", total: 702.15, bars: 13 },
  { days: 180, name: "180 Days", total: 1290.6, bars: 26 },
  { days: 365, name: "12 Months", total: 2405.3, bars: 12 },
];

const SIDEBAR = [
  ["Usage", "Spend", "History"],
  ["Providers", "Claude", "Codex", "Grok", "Antigravity"],
  [
    "Settings",
    "General",
    "Menu Bar",
    "Tracking",
    "Notifications",
    "Sync",
    "Data Access",
  ],
];

const usd = new Intl.NumberFormat("en-US", {
  style: "currency",
  currency: "USD",
});

/** The Mac window's Spend pane, as SpendView lays it out, with a working period picker. */
export function SpendWindow() {
  const [days, setDays] = useState(30);
  const period = PERIODS.find((p) => p.days === days) ?? PERIODS[2];
  // Other Macs share only their last 30 days, and only Claude's logs go back further.
  const claudeOnly = days > 30;
  const source = claudeOnly ? "This Mac" : "All Macs";
  const rows = PROVIDERS.filter(([id]) => !claudeOnly || id === "claude");

  return (
    <figure
      aria-label="Agent Usage window, Spend, example figures"
      className="grid grid-cols-[170px_minmax(0,1fr)] overflow-hidden rounded-card border border-line bg-surface text-[13px] shadow-card max-sm:grid-cols-1"
    >
      <nav
        aria-hidden="true"
        className="flex flex-col gap-0.5 border-r border-line bg-ink/4 px-2.5 py-3.5 max-sm:hidden"
      >
        <div className="mx-1 mb-3.5 flex gap-1.75">
          <span className="size-2.75 rounded-full bg-track" />
          <span className="size-2.75 rounded-full bg-track" />
          <span className="size-2.75 rounded-full bg-track" />
        </div>
        {SIDEBAR.map((section, i) =>
          section.map((item, j) => (
            <span
              key={item}
              className={clsx(
                "rounded-md px-2 py-1.25",
                i > 0 &&
                  j === 0 &&
                  "mt-2.5 font-mono text-[11px] font-medium tracking-[0.06em] text-ink-2 uppercase",
                item === "Spend" && "bg-track font-semibold",
              )}
            >
              {item}
            </span>
          )),
        )}
      </nav>
      <div className="flex min-w-0 flex-col gap-3.5 px-5 py-4.5">
        <h3 className="text-[22px] font-bold">Spend</h3>
        <div className="flex items-center justify-between gap-3">
          <span className="text-ink-2">Usage from</span>
          <span className="rounded-md border border-line px-2.5 py-0.75 font-medium">
            {source}
          </span>
        </div>
        <fieldset className="flex min-w-0 flex-wrap gap-0.5 rounded-lg bg-track p-0.5">
          <legend className="sr-only">Period</legend>
          {PERIODS.map((p) => (
            <label
              key={p.days}
              className="flex min-h-7.5 flex-[1_0_auto] cursor-pointer items-center justify-center rounded-md px-2 py-1.25 text-[12.5px] has-checked:bg-surface has-checked:font-semibold has-checked:shadow-sm has-focus-visible:outline-2 has-focus-visible:outline-brand"
            >
              <input
                type="radio"
                name="period"
                value={p.days}
                checked={p.days === days}
                onChange={() => setDays(p.days)}
                className="sr-only"
              />
              {p.name}
            </label>
          ))}
        </fieldset>
        <div>
          <span className="block font-display text-[34px] font-bold tracking-[-0.02em] tabular-nums">
            {usd.format(period.total)}
          </span>
          <p className="text-xs text-ink-2">
            What this would cost on the API. {source}.
          </p>
        </div>
        <div aria-hidden="true" className="flex h-17.5 items-end gap-0.75">
          {Array.from({ length: period.bars }, (_, i) => (
            <span
              // biome-ignore lint/suspicious/noArrayIndexKey: bars have no identity beyond their position
              key={i}
              className={clsx(
                "min-h-0.5 flex-1 rounded-t-sm bg-brand",
                i === period.bars - 1 && "opacity-40",
              )}
              style={{
                height: `${Math.round(18 + 70 * Math.abs(Math.sin(i * 1.7 + days)))}%`,
              }}
            />
          ))}
        </div>
        <p className="text-xs text-ink-2">
          Not what you paid. Your subscription is a flat fee; this prices the
          same tokens at each provider's API list rates.
        </p>
        <p className="-mb-2 text-xs font-semibold text-ink-2">By provider</p>
        <div className="flex flex-col">
          {rows.map(([id, label, share, perDollar]) => {
            const cost = claudeOnly ? period.total : period.total * share;
            return (
              <div
                key={id}
                className="grid grid-cols-[20px_1fr_auto] items-center gap-2 border-t border-line py-1.75"
              >
                <Mark id={id} className="text-base" />
                <span>{label}</span>
                <span className="text-right font-bold tabular-nums">
                  {usd.format(cost)}
                  <small className="block text-[11px] font-normal text-ink-2">
                    {perDollar === null
                      ? "Estimated"
                      : `${(cost * perDollar).toFixed(1)}M tokens`}
                  </small>
                </span>
              </div>
            );
          })}
        </div>
        <p className="text-xs text-ink-2">
          {claudeOnly
            ? `Only Claude's logs are kept beyond 30 days, so ${period.name} shows Claude on this Mac.`
            : "Grok's cost is estimated from its session logs."}
        </p>
        <p className="-mb-2 text-xs font-semibold text-ink-2">Year in review</p>
        <div className="flex items-center justify-between border-t border-line pt-2.5">
          <span>
            <span className="font-bold">2026 Wrapped</span>
            <small className="block text-[11.5px] text-ink-2">
              Your Claude year
            </small>
          </span>
          <span aria-hidden="true">›</span>
        </div>
      </div>
    </figure>
  );
}
