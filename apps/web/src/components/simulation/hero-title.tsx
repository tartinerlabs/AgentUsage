"use client";

import type { CSSProperties } from "react";
import { paceOf } from "@/lib/simulation";
import { useSimulation } from "@/lib/use-simulation";

/** The headline fills with the session's usage, in its pace colour. */
export function HeroTitle() {
  const s = useSimulation();
  const pct = Math.min(100, Math.floor(s.used));
  const { p } = paceOf(s.used, s.now, s.resetAt);
  return (
    <h1
      data-p={p}
      style={{ "--p": pct } as CSSProperties}
      className="fill-title bg-clip-text pb-[0.08em] font-display text-[clamp(3.2rem,9.4vw,8rem)] leading-[0.9] font-extrabold tracking-[-0.045em] text-balance text-transparent [--fill:var(--ok)] data-[p=early]:[--fill:var(--early)] data-[p=stop]:[--fill:var(--stop)]"
    >
      See the wall coming.
    </h1>
  );
}
