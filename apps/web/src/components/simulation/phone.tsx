"use client";

import { clsx } from "clsx/lite";
import { clock, dur, timer } from "@/lib/simulation";
import { useSimulation } from "@/lib/use-simulation";
import { Mark, PaceLabel, PaceSymbol } from "../icons";
import { PaceBar } from "../pace-bar";

/** The "Mac shared usage at …" line, which pings on every share. */
export function SyncLine() {
  const s = useSimulation();
  return (
    <p
      aria-hidden="true"
      className="flex items-center gap-2 font-mono text-[13px] text-ink-2"
    >
      <span
        key={s.syncCount}
        className="size-2 rounded-full bg-brand motion-safe:animate-sync-ping"
      />
      <span>Mac shared usage at {clock(s.syncAt)}</span>
    </p>
  );
}

/**
 * The iPhone Lock Screen and Home Screen widgets. They show the last snapshot the
 * Mac shared, so they trail the menu bar by a beat; countdowns tick on the device.
 */
export function PhoneAndWidgets() {
  const s = useSimulation();
  const { pct, weekly, pace } = s.shared;
  const remaining = s.resetAt - s.now;
  const resetsIn = `Resets in ${dur(remaining)}`;
  const limited = pace.p === "stop";

  return (
    <figure
      aria-label="Simulated iPhone Lock Screen and widgets"
      className="flex flex-wrap items-center justify-center gap-7"
    >
      <div className="relative flex h-139 w-68 flex-none flex-col items-center overflow-hidden rounded-[46px] border-9 border-[#0C0D0F] bg-[linear-gradient(165deg,#1F2740_0%,#3F5E9C_48%,#7197D4_72%,#8B5E83_100%)] px-3.5 pt-13.5 pb-4 text-white shadow-phone">
        <div
          aria-hidden="true"
          className={clsx(
            "absolute top-2.5 left-1/2 flex h-6.5 -translate-x-1/2 items-center justify-between rounded-full bg-black px-2.5 font-mono text-[11px] font-semibold text-glass-stop ease-spring motion-safe:transition-[width] motion-safe:duration-400",
            limited ? "w-37.5" : "w-21",
          )}
        >
          <span
            className={clsx(
              "motion-safe:transition-opacity",
              limited ? "opacity-100" : "opacity-0",
            )}
          >
            <Mark id="claude" className="text-xs text-white" />
          </span>
          <span
            className={clsx(
              "motion-safe:transition-opacity",
              limited ? "opacity-100" : "opacity-0",
            )}
          >
            {timer(remaining)}
          </span>
        </div>
        <div className="text-[13px] font-semibold opacity-85">Lock Screen</div>
        <div className="font-display text-[78px] leading-none font-medium tracking-[-0.04em] tabular-nums">
          {clock(s.now, false)}
        </div>

        <div className="mt-3.5 flex flex-col gap-1.5 self-stretch rounded-card bg-white/16 px-3 py-2.5 text-xs">
          <div className="flex items-center gap-1.5">
            <Mark id="claude" />
            <span className="whitespace-nowrap">Claude</span>
            <span className="min-w-0 flex-1 truncate opacity-75">
              Current session
            </span>
            <span className="ml-auto text-base font-bold tabular-nums">
              {pct}%
            </span>
          </div>
          <PaceBar pct={pct} p={pace.p} onPhoto plain />
          <div className="flex flex-wrap justify-between gap-1.5">
            <PaceLabel p={pace.p} words={pace.words} plain />
            <span>{resetsIn}</span>
          </div>
        </div>

        <div
          aria-hidden={!limited}
          className={clsx(
            "absolute inset-x-2.5 bottom-3.5 flex flex-col gap-2.5 rounded-3xl bg-[rgba(18,19,22,0.86)] p-3.5 text-xs backdrop-blur-md ease-snap motion-safe:transition-transform motion-safe:duration-500",
            limited ? "translate-y-0" : "translate-y-[130%]",
          )}
        >
          <div className="flex items-center gap-1.5 text-glass-ink">
            <Mark id="claude" />
            <span className="font-bold text-white">Claude</span>
            <span>Current session</span>
          </div>
          <div className="flex items-end justify-between gap-2">
            <div className="flex flex-col gap-0.5">
              <span className="font-display text-[34px] leading-none font-bold text-glass-stop">
                100%
              </span>
              <span className="text-glass-ink">used</span>
            </div>
            <div className="flex flex-col items-end leading-tight text-glass-ink">
              <span>Available in</span>
              <span className="font-mono text-xl font-semibold text-white tabular-nums">
                {timer(remaining)}
              </span>
              <span>at {clock(s.resetAt)}</span>
            </div>
          </div>
          <PaceBar pct={100} p="stop" onPhoto plain />
          <PaceLabel
            p="stop"
            words="Limit reached"
            className="text-glass-ink"
          />
        </div>
      </div>

      <div className="flex min-w-0 flex-col gap-4.5 max-xs:w-full max-xs:items-center">
        <Widget className="size-41">
          <WidgetHead />
          <div className="mt-auto flex items-center gap-1.5">
            <Percent value={pct} />
            <PaceSymbol p={pace.p} className="size-3.5" />
          </div>
          <PaceBar pct={pct} p={pace.p} frac={pace.frac} />
          <span className="text-xs font-semibold">Current session</span>
          <span className="text-[11px] text-ink-2">{resetsIn}</span>
        </Widget>
        <Widget className="min-h-41 w-full max-w-85">
          <WidgetHead />
          <div className="grid flex-1 grid-cols-2 gap-4.5">
            <div className="flex flex-col gap-1.5">
              <span className="text-xs font-semibold">Current session</span>
              <div className="mt-auto flex items-center gap-1.5">
                <Percent value={pct} />
                <PaceSymbol p={pace.p} className="size-3.5" />
              </div>
              <PaceBar pct={pct} p={pace.p} frac={pace.frac} />
              <span className="text-[11px] text-ink-2">{resetsIn}</span>
            </div>
            <div className="flex flex-col gap-1.5">
              <span className="text-xs font-semibold">All models</span>
              <div className="mt-auto flex items-center gap-1.5">
                <Percent value={weekly} />
                <PaceSymbol p="ok" className="size-3.5" />
              </div>
              <PaceBar pct={weekly} p="ok" frac={0.57} />
              <span className="text-[11px] text-ink-2">Resets in 3d 2h</span>
            </div>
          </div>
        </Widget>
      </div>
    </figure>
  );
}

function Widget({
  className,
  children,
}: {
  className: string;
  children: React.ReactNode;
}) {
  return (
    <div
      className={clsx(
        "flex flex-col gap-1.5 rounded-3xl border border-line bg-surface p-4 shadow-widget",
        className,
      )}
    >
      {children}
    </div>
  );
}

function WidgetHead() {
  return (
    <div className="flex items-center gap-1.5 text-[13px] font-semibold">
      <Mark id="claude" />
      <span>Claude</span>
    </div>
  );
}

function Percent({ value }: { value: number }) {
  return (
    <span className="font-display text-[34px] leading-none font-bold tracking-[-0.03em] tabular-nums">
      {value}%
    </span>
  );
}
