"use client";

import { type ReactNode, useState } from "react";
import {
  clock,
  countdown,
  type Pace,
  paceOf,
  setPopoverOpen,
} from "@/lib/simulation";
import { useSimulation } from "@/lib/use-simulation";
import {
  Mark,
  PaceLabel,
  PaceSymbol,
  type ProviderId,
  SpriteIcon,
} from "../icons";
import { PaceBar } from "../pace-bar";

/** The menu bar popover, as MenuBarView lays it out. */
export function Popover() {
  const s = useSimulation();
  const pct = Math.min(100, Math.floor(s.used));
  const weekly = Math.floor(s.weekly);
  const pc = paceOf(s.used, s.now, s.resetAt);
  const resets = `Resets ${clock(s.resetAt)}`;

  // Verdict: a reached limit first, then the earliest run-out, else all clear.
  let title = "No limit runs out early";
  let detail = "At the current pace.";
  if (pc.p === "stop") {
    title = "Claude limit reached";
    detail = `Session. ${resets}.`;
  } else if (pc.p === "early" && pc.runOut !== undefined) {
    title = `Claude runs out about ${clock(pc.runOut)}`;
    detail = `Session, at this pace. ${resets}.`;
  }

  // Collapsed summary: the tightest window (worst pace, then highest use); the reset time at the limit.
  const summary =
    pc.p === "stop"
      ? resets
      : pc.p === "early"
        ? `${pct}%`
        : `${Math.max(pct, weekly)}%`;

  return (
    <section
      id="popover"
      onKeyDown={(e) => {
        // Escape closes it while focus is inside, like a real popover.
        if (e.key === "Escape") setPopoverOpen(false);
      }}
      aria-label="Agent Usage popover, simulated"
      hidden={!s.popoverOpen}
      className="mt-1.5 flex flex-col gap-3.5 rounded-card border border-line bg-surface p-4 text-[13px] shadow-popover max-split:mt-0 max-split:max-w-110"
    >
      <div className="grid grid-cols-[auto_1fr] items-baseline gap-x-2 gap-y-0.5 border-b border-line pb-3">
        <PaceSymbol p={pc.p} className="mt-0.5 size-5 self-start" />
        <p className="text-lg leading-tight font-bold text-balance">{title}</p>
        <p className="col-start-2 text-ink-2">{detail}</p>
      </div>

      <div className="flex flex-col">
        <Group id="claude" name="Claude" p={pc.p} value={summary} defaultOpen>
          <Row
            title="Session"
            value={`${pct}%`}
            pct={pct}
            p={pc.p}
            frac={pc.frac}
            words={pc.words}
            reset={`${resets}, in ${countdown(s.resetAt - s.now)}`}
          />
          <Row
            title="Week, all models"
            value={`${weekly}%`}
            pct={weekly}
            p="ok"
            frac={0.57}
            words="Lasts to reset"
            reset="Resets Fri 9:00 am"
          />
          <Plan
            line={`Max 5x plan · $${s.cost.toFixed(2)} today · $${Math.round(199.78 + s.cost)} in 30 days`}
            name="Claude"
          />
        </Group>
        <Group id="codex" name="Codex" p="ok" value="31%">
          <Row
            title="5 hours"
            value="12%"
            pct={12}
            p="ok"
            frac={0.4}
            words="Lasts to reset"
            reset="Resets 1:22 pm, in 3 hr, 1 min"
          />
          <Row
            title="Week"
            value="31%"
            pct={31}
            p="ok"
            frac={0.74}
            words="Lasts to reset"
            reset="Resets Sun 6:00 pm"
          />
          <Plan line="Plus plan · $3.10 today · $41 in 30 days" name="Codex" />
        </Group>
        <Group id="grok" name="Grok" p="ok" value="38%">
          <Row
            title="Week"
            value="38%"
            pct={38}
            p="ok"
            frac={0.69}
            words="Lasts to reset"
            reset="Resets Mon 8:00 am"
          />
          <Plan
            line="SuperGrok plan · $1.92 today · $28 in 30 days"
            name="Grok"
          />
        </Group>
        <Group id="antigravity" name="Antigravity" p="ok" value="22%">
          <Row
            title="Gemini Models weekly limit"
            value="22%"
            pct={22}
            p="ok"
            frac={0.35}
            words="Lasts to reset"
            reset="Resets 6:40 pm, in 8 hr, 19 min"
          />
          <Plan line="Quota only · no token cost" name="Antigravity" />
        </Group>
      </div>

      <footer className="flex flex-col gap-2.5 border-t border-line pt-3 text-[11.5px] text-ink-2">
        <span>Updated just now. Next update in 4m.</span>
        <div aria-hidden="true" className="flex gap-2 text-xs text-ink">
          <FakeButton>Refresh</FakeButton>
          <FakeButton>Open Window</FakeButton>
          <FakeButton>Settings…</FakeButton>
          <FakeButton className="ml-auto">Quit</FakeButton>
        </div>
      </footer>
    </section>
  );
}

function Group({
  id,
  name,
  p,
  value,
  defaultOpen = false,
  children,
}: {
  id: ProviderId;
  name: string;
  p: Pace;
  value: string;
  defaultOpen?: boolean;
  children: ReactNode;
}) {
  const [open, setOpen] = useState(defaultOpen);
  return (
    <div className="border-b border-line last:border-b-0">
      <button
        type="button"
        aria-expanded={open}
        aria-controls={`group-${id}`}
        onClick={() => setOpen(!open)}
        className="group grid w-full cursor-pointer grid-cols-[12px_20px_1fr_auto_auto] items-center gap-2 py-2.25 text-left text-[13.5px]"
      >
        <SpriteIcon
          id="chev"
          className="size-3 fill-none stroke-ink-2 stroke-2 motion-safe:transition-transform motion-safe:duration-200 group-aria-expanded:rotate-90"
        />
        <Mark id={id} className="text-lg" />
        <span>{name}</span>
        <PaceSymbol p={p} className="size-3.5" />
        <span className="text-ink-2 tabular-nums">{value}</span>
      </button>
      <div
        id={`group-${id}`}
        hidden={!open}
        className="flex flex-col gap-3.5 pt-1 pb-3.5 pl-5"
      >
        {children}
      </div>
    </div>
  );
}

function Row({
  title,
  value,
  pct,
  p,
  frac,
  words,
  reset,
}: {
  title: string;
  value: string;
  pct: number;
  p: Pace;
  frac: number;
  words: string;
  reset: string;
}) {
  return (
    <div className="flex flex-col gap-1.5">
      <div className="flex items-baseline justify-between gap-2.5">
        <span>{title}</span>
        <span className="text-[15px] font-bold tabular-nums">{value}</span>
      </div>
      <PaceBar pct={pct} p={p} frac={frac} />
      <div className="flex flex-wrap justify-between gap-2 text-xs text-ink-2 tabular-nums">
        <PaceLabel p={p} words={words} />
        <span>{reset}</span>
      </div>
    </div>
  );
}

function Plan({ line, name }: { line: string; name: string }) {
  return (
    <>
      <p className="text-xs text-ink-2">{line}</p>
      <span className="self-end text-xs text-brand">Show {name} Details</span>
    </>
  );
}

function FakeButton({
  children,
  className,
}: {
  children: ReactNode;
  className?: string;
}) {
  return (
    <span
      className={`rounded-md border border-line px-2.25 py-0.75 ${className ?? ""}`}
    >
      {children}
    </span>
  );
}
