"use client";

import { clsx } from "clsx/lite";
import posthog from "posthog-js";
import { useEffect, useRef } from "react";
import {
  jumpToLimit,
  sendPrompt,
  start,
  timer,
  togglePause,
} from "@/lib/simulation";
import { useSimulation } from "@/lib/use-simulation";

const lineColour = {
  "": "text-[#B8BCC5]",
  u: "text-white",
  ok: "text-[#6FDB8B]",
  err: "text-[#FF8A84]",
};

/** The coding session that drives the replay, with its controls. Starts the replay on mount. */
export function Terminal() {
  const s = useSimulation();
  const prompted = useRef(false);

  useEffect(() => start(), []);

  const remaining = s.resetAt - s.now;
  const blocked = s.limited && !s.paused;
  const label = !s.limited
    ? "Send a prompt"
    : s.paused
      ? "Limit reached. Skip to the reset"
      : `Limit reached. Resets in ${timer(remaining)}`;

  function onPrompt() {
    // aria-disabled keeps the button focusable so its countdown stays readable; enforce it here.
    if (blocked) return;
    if (!prompted.current) {
      prompted.current = true;
      posthog.capture("demo:prompt_send");
    }
    sendPrompt();
  }

  function onSkip() {
    if (s.limited) return;
    posthog.capture("demo:skip_to_limit_click");
    jumpToLimit();
  }

  return (
    <>
      <figure
        aria-label="Simulated coding session"
        className="max-w-160 overflow-hidden rounded-xl bg-term font-mono text-[13.5px] leading-[1.6] text-[#E7E9ED] shadow-float"
      >
        <div
          aria-hidden="true"
          className="flex items-center gap-1.75 bg-term-bar px-3 py-2.5 text-xs text-term-muted"
        >
          <span className="size-2.75 rounded-full bg-term-dot" />
          <span className="size-2.75 rounded-full bg-term-dot" />
          <span className="size-2.75 rounded-full bg-term-dot" />
          <span className="ml-2 truncate">~/work/checkout-service</span>
        </div>
        <ol
          aria-hidden="true"
          className="flex h-[calc(6*1.6em+16px)] flex-col justify-end overflow-hidden px-3.5 pt-3 pb-1"
        >
          {s.log.map((l) => (
            <li key={l.id} className={clsx("truncate", lineColour[l.kind])}>
              {l.text}
            </li>
          ))}
        </ol>
        <div className="flex items-center gap-2.5 px-3.5 pt-2.5 pb-3.5">
          <span aria-hidden="true" className="font-bold text-brand">
            &gt;
          </span>
          <button
            type="button"
            onClick={onPrompt}
            aria-disabled={blocked}
            className="flex min-h-11 flex-1 cursor-pointer items-center justify-between gap-3 rounded-lg bg-brand px-3.5 py-2.75 text-left font-mono text-sm font-semibold text-on-brand not-aria-disabled:hover:bg-brand-hover not-aria-disabled:active:translate-y-px aria-disabled:cursor-default aria-disabled:bg-disabled aria-disabled:text-glass-ink"
          >
            <span>{label}</span>
            <span aria-hidden="true" className="opacity-70">
              ⏎
            </span>
          </button>
        </div>
      </figure>
      <div className="flex flex-wrap items-center gap-x-4.5 gap-y-2 text-sm">
        <button
          type="button"
          onClick={togglePause}
          className="cursor-pointer py-2 underline underline-offset-3"
        >
          {s.paused ? "Play" : "Pause"}
        </button>
        <button
          type="button"
          onClick={onSkip}
          className="cursor-pointer py-2 underline underline-offset-3"
        >
          Skip to the limit
        </button>
        <span className="text-ink-2">
          Simulated numbers. Nothing here reads your accounts.
        </span>
      </div>
      <output className="sr-only">{s.announcement}</output>
    </>
  );
}
